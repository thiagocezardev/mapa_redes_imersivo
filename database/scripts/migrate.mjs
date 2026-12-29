#!/usr/bin/env node
// Executor de migrations do Mapa de Rede Rede.
//
//   node scripts/migrate.mjs                 aplica as pendentes
//   node scripts/migrate.mjs --dry-run       só lista o que seria aplicado
//   node scripts/migrate.mjs verify          compara o banco com expected/<última>.json
//   node scripts/migrate.mjs verify --baseline   idem, para bancos em que as migrations
//                                                foram aplicadas pelo SQL Editor
//   node scripts/migrate.mjs expected        grava expected/<última>.json (use só em banco local)
//
// Conexão: DATABASE_MIGRATION_URL (papel postgres; conexão direta ou pooler em modo sessão).
// Não usa "supabase db push", que registraria migrations numa tabela compartilhada.

import { readFileSync, readdirSync, writeFileSync, mkdirSync, existsSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';
import { retrato, separar, diferencas } from './catalogo.mjs';

const raiz = join(dirname(fileURLToPath(import.meta.url)), '..');
const pastaMigrations = join(raiz, 'migrations');
const pastaExpected = join(raiz, 'expected');
const CONTROLE = 'public.mapa_rede_schema_migrations';

export function listarMigrations() {
  return readdirSync(pastaMigrations)
    .filter((f) => /^\d{4}_[a-z0-9_]+\.sql$/.test(f))
    .sort()
    .map((arquivo) => {
      const sql = readFileSync(join(pastaMigrations, arquivo), 'utf8');
      return {
        versao: arquivo.replace(/\.sql$/, ''),
        sql,
        checksum: createHash('sha256').update(sql).digest('hex'),
      };
    });
}

// Remove o begin/commit externo do arquivo: o executor abre a própria transação
// para registrar a migration junto com a mudança.
export function corpoSemTransacao(sql) {
  return sql.replace(/^\s*begin\s*;\s*$/im, '').replace(/^\s*commit\s*;\s*(?![\s\S]*^\s*commit\s*;)/im, '');
}

async function garantirControle(client) {
  await client.query(`
    create table if not exists ${CONTROLE} (
      versao      text primary key,
      checksum    text not null,
      aplicada_em timestamptz not null default now()
    );
    revoke all on table ${CONTROLE} from public;
    do $$ begin
      if exists (select 1 from pg_roles where rolname = 'anon') then
        revoke all on table ${CONTROLE} from anon, authenticated, service_role;
      end if;
    end $$;
    alter table ${CONTROLE} enable row level security;`);
}

export async function aplicar(client, { dryRun = false, log = console.log } = {}) {
  await garantirControle(client);
  const { rows } = await client.query(`select versao, checksum from ${CONTROLE}`);
  const aplicadas = new Map(rows.map((r) => [r.versao, r.checksum]));
  const pendentes = [];
  for (const m of listarMigrations()) {
    if (aplicadas.has(m.versao)) {
      if (aplicadas.get(m.versao) !== m.checksum) {
        throw new Error(`A migration ${m.versao} foi editada depois de aplicada. Crie uma nova.`);
      }
      continue;
    }
    pendentes.push(m);
  }
  if (pendentes.length === 0) {
    log('Nenhuma migration pendente.');
    return [];
  }
  for (const m of pendentes) {
    if (dryRun) {
      log(`[dry-run] aplicaria ${m.versao}`);
      continue;
    }
    await client.query('begin');
    try {
      await client.query(corpoSemTransacao(m.sql));
      await client.query(`insert into ${CONTROLE} (versao, checksum) values ($1, $2)`, [m.versao, m.checksum]);
      await client.query('commit');
      log(`Aplicada ${m.versao}`);
    } catch (e) {
      await client.query('rollback');
      throw new Error(`Falha em ${m.versao}: ${e.message}`);
    }
  }
  return pendentes.map((m) => m.versao);
}

function ultimaVersao() {
  const todas = listarMigrations();
  return todas[todas.length - 1].versao;
}

export async function estruturaNossa(client) {
  const { nosso } = separar(await retrato(client));
  // A tabela de controle não existe quando as migrations foram aplicadas pelo SQL Editor.
  for (const k of Object.keys(nosso)) {
    nosso[k] = nosso[k].filter((l) => !String(l.nome).includes('schema_migrations'));
  }
  return nosso;
}

async function main() {
  const args = process.argv.slice(2);
  const url = process.env.DATABASE_MIGRATION_URL;
  if (!url) {
    console.error('Defina DATABASE_MIGRATION_URL.');
    process.exit(2);
  }
  const client = new pg.Client({ connectionString: url });
  await client.connect();
  try {
    if (args[0] === 'verify') {
      const arquivo = join(pastaExpected, `${ultimaVersao()}.json`);
      if (!existsSync(arquivo)) throw new Error(`Não encontrei ${arquivo}. Rode "expected" num banco local.`);
      const esperado = JSON.parse(readFileSync(arquivo, 'utf8'));
      const atual = await estruturaNossa(client);
      const dif = diferencas(esperado, atual);
      if (dif.length) {
        console.error(`Estrutura diferente de ${ultimaVersao()}:\n` + dif.join('\n'));
        process.exit(1);
      }
      if (!args.includes('--baseline')) {
        const { rows } = await client.query(`select count(*)::int as n from ${CONTROLE}`).catch(() => ({ rows: [{ n: 0 }] }));
        console.log(`Tabela de controle com ${rows[0].n} registro(s).`);
      }
      console.log(`OK: estrutura confere com ${ultimaVersao()}.`);
    } else if (args[0] === 'expected') {
      const host = new URL(url).hostname;
      if (!['localhost', '127.0.0.1', ''].includes(host)) throw new Error('Gere o expected só num banco local.');
      mkdirSync(pastaExpected, { recursive: true });
      const arquivo = join(pastaExpected, `${ultimaVersao()}.json`);
      writeFileSync(arquivo, JSON.stringify(await estruturaNossa(client), null, 2) + '\n');
      console.log(`Gravado ${arquivo}`);
    } else {
      await aplicar(client, { dryRun: args.includes('--dry-run') });
    }
  } finally {
    await client.end();
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  main().catch((e) => {
    console.error(e.message);
    process.exit(1);
  });
}
