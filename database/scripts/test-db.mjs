#!/usr/bin/env node
// Testes do banco num Postgres LOCAL e descartável.
// TEST_DATABASE_URL aponta para um servidor local (o banco de teste é recriado).
//
// 1. Cria um "shim" do Supabase (papéis anon/authenticated/service_role, schema auth)
//    e um sistema vizinho falso, para provar que nada de fora é alterado.
// 2. Retrato antes/depois das migrations.
// 3. Regras de segurança (prefixo, RLS, privilégios, nada em auth.*).
// 4. Reaplicar as migrations não muda nada.
// 5. Regras de negócio como mapa_rede_api.

import pg from 'pg';
import { retrato, separar, diferencas } from './catalogo.mjs';
import { aplicar, listarMigrations } from './migrate.mjs';

const base = process.env.TEST_DATABASE_URL || 'postgresql://postgres@localhost:5432/postgres';
const u = new URL(base);
const hostSocket = u.searchParams.get('host') || '';
if (!['localhost', '127.0.0.1', ''].includes(u.hostname) && !hostSocket.startsWith('/')) {
  console.error('Os testes só rodam contra um Postgres local.');
  process.exit(2);
}

const NOME_DB = 'mapa_rede_teste';
let falhas = 0;
let total = 0;
function ok(cond, msg) {
  total++;
  if (cond) console.log(`  ✓ ${msg}`);
  else {
    falhas++;
    console.log(`  ✗ ${msg}`);
  }
}
async function falha(client, sql, params, trecho, msg) {
  total++;
  await client.query('savepoint t');
  try {
    await client.query(sql, params);
    falhas++;
    console.log(`  ✗ ${msg} (não falhou)`);
  } catch (e) {
    const bate = !trecho || e.message.includes(trecho);
    if (bate) console.log(`  ✓ ${msg}`);
    else {
      falhas++;
      console.log(`  ✗ ${msg} (erro inesperado: ${e.message})`);
    }
  }
  await client.query('rollback to savepoint t');
}

async function main() {
  const admin = new pg.Client({ connectionString: base });
  await admin.connect();
  await admin.query(`drop database if exists ${NOME_DB}`);
  await admin.query(`create database ${NOME_DB}`);
  await admin.end();

  const url = new URL(base);
  url.pathname = `/${NOME_DB}`;
  const db = new pg.Client({ connectionString: url.toString() });
  await db.connect();

  console.log('Shim do Supabase e sistema vizinho');
  await db.query(`
    do $$ begin
      if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
      if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
      if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
    end $$;
    create schema auth;
    create table auth.users (id uuid primary key default gen_random_uuid(), email text);
    grant usage on schema public to anon, authenticated, service_role;
    -- Sistema vizinho com privilégios abertos (como vários do banco real)
    create table public.vizinho_rede_registros (id uuid primary key default gen_random_uuid(), nome text,
      user_id uuid references auth.users(id));
    grant all on public.vizinho_rede_registros to anon, authenticated, service_role;
    create function public.update_updated_at_column() returns trigger language plpgsql as $f$
      begin new.updated_at = now(); return new; end $f$;
    alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
  `);

  const antes = separar(await retrato(db)).outros;
  await aplicar(db, { log: (m) => console.log(`  ${m}`) });
  const depoisSep = separar(await retrato(db));
  const nosso1 = depoisSep.nosso;

  console.log('\nNada de outros sistemas mudou');
  const dif = diferencas(antes, depoisSep.outros);
  ok(dif.length === 0, 'retrato dos objetos de outros sistemas é idêntico');
  if (dif.length) console.log(dif.map((d) => `      ${d}`).join('\n'));

  console.log('\nSegurança');
  const { rows: tabelas } = await db.query(`
    select c.relname, c.relrowsecurity from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relkind = 'r' and c.relname like 'mapa\\_rede\\_rede\\_%'`);
  ok(tabelas.length >= 10, `${tabelas.length} tabelas com o prefixo`);
  ok(tabelas.every((t) => t.relrowsecurity), 'todas as tabelas com RLS ligado');

  const { rows: semPrefixo } = await db.query(`
    select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relkind in ('r','v','m','S')
       and c.relname not like 'mapa\\_rede\\_rede\\_%' and c.relname <> 'vizinho_rede_registros'
       and c.relname not like 'vizinho\\_rede\\_%'`);
  ok(semPrefixo.length === 0, 'nenhum objeto novo sem prefixo em public');

  const { rows: privs } = await db.query(`
    select c.relname, r.papel
      from pg_class c join pg_namespace n on n.oid = c.relnamespace
      cross join (values ('anon'), ('authenticated'), ('service_role')) r(papel)
     where n.nspname = 'public' and c.relname like 'mapa\\_rede\\_rede\\_%'
       and ((c.relkind = 'r' and (has_table_privilege(r.papel, c.oid, 'select')
              or has_table_privilege(r.papel, c.oid, 'insert')
              or has_table_privilege(r.papel, c.oid, 'update')
              or has_table_privilege(r.papel, c.oid, 'delete')))
         or (c.relkind = 'S' and (has_sequence_privilege(r.papel, c.oid, 'usage')
              or has_sequence_privilege(r.papel, c.oid, 'select'))))`);
  ok(privs.length === 0, 'anon, authenticated e service_role sem privilégio em tabelas e sequências');
  if (privs.length) console.log(privs.map((p) => `      ${p.papel} em ${p.relname}`).join('\n'));

  const { rows: polAbertas } = await db.query(`
    select tablename, policyname, roles::text from pg_policies
     where tablename like 'mapa\\_rede\\_rede\\_%' and roles::text <> '{mapa_rede_api}'`);
  ok(polAbertas.length === 0, 'políticas só para mapa_rede_api');

  const { rows: emAuth } = await db.query(`
    select 1 from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'auth' and not t.tgisinternal
    union all
    select 1 from pg_constraint c where c.contype = 'f' and c.confrelid = 'auth.users'::regclass
       and c.conrelid::regclass::text like '%mapa_rede%'`);
  ok(emAuth.length === 0, 'nenhum trigger em auth.* nem FK para auth.users');

  const { rows: papel } = await db.query(`select rolsuper, rolbypassrls, rolcanlogin from pg_roles where rolname = 'mapa_rede_api'`);
  ok(papel.length === 1 && !papel[0].rolsuper && !papel[0].rolbypassrls, 'papel mapa_rede_api sem superuser e sem BYPASSRLS');
  ok(papel.length === 1 && !papel[0].rolcanlogin, 'papel criado sem login (senha definida à mão pelo administrador)');

  const { rows: funcs } = await db.query(`
    select p.proname, p.proconfig::text as cfg, has_function_privilege('anon', p.oid, 'execute') as anon_exec
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'mapa_rede'`);
  ok(funcs.every((f) => f.cfg && f.cfg.includes('search_path=\\"\\"')), 'funções com search_path vazio');
  ok(funcs.every((f) => !f.anon_exec), 'anon não executa funções do schema mapa_rede');

  console.log('\nIdempotência');
  for (const m of listarMigrations()) await db.query(m.sql);
  const nosso2 = separar(await retrato(db)).nosso;
  const difRe = diferencas(nosso1, nosso2);
  ok(difRe.length === 0, 'reaplicar os arquivos de migration não muda a estrutura');
  if (difRe.length) console.log(difRe.map((d) => `      ${d}`).join('\n'));
  const pend = await aplicar(db, { log: () => {} });
  ok(pend.length === 0, 'executor não encontra pendências na segunda execução');

  console.log('\nRegras de negócio (como mapa_rede_api)');
  await db.query('begin');
  await db.query('set local role mapa_rede_api');

  const { rows: [usr] } = await db.query(`insert into public.mapa_rede_authorized_users (email, nome, papel)
    values ('ti@example.test', 'Equipe técnica', 'admin') returning id`);
  await falha(db, `insert into public.mapa_rede_authorized_users (email, nome) values ('Ti@example.test ', 'x')`, [], 'email_chk', 'e-mail não normalizado é recusado');
  await falha(db, `update public.mapa_rede_authorized_users set is_active = false where id = $1`, [usr.id], 'último administrador', 'não desativa o último admin');

  const local = async (parent, tipo, codigo) => (await db.query(
    `insert into public.mapa_rede_locais (parent_id, tipo, nome, codigo) values ($1, $2, $3, $3) returning id`,
    [parent, tipo, codigo])).rows[0].id;
  const predio = await local(null, 'predio', 'BL1');
  const andar = await local(predio, 'andar', '3');
  const sala = await local(andar, 'sala', 'TI');
  await falha(db, `update public.mapa_rede_locais set parent_id = $1 where id = $2`, [sala, predio], 'circular', 'ciclo de locais é recusado');
  await falha(db, `insert into public.mapa_rede_locais (parent_id, tipo, nome, codigo) values ($1, 'sala', 'x', 'TI')`, [andar], 'codigo_key', 'código de local repetido no mesmo pai é recusado');
  await falha(db, `insert into public.mapa_rede_locais (parent_id, tipo, nome, codigo) values (null, 'predio', 'x', 'BL1')`, [], 'codigo_key', 'código repetido na raiz é recusado (nulls not distinct)');

  const elem = async (tipo, codigo, parent = null) => (await db.query(
    `insert into public.mapa_rede_elementos (local_id, parent_id, tipo, codigo, nome) values ($1, $2, $3, $4, $4) returning id, qr_token`,
    [sala, parent, tipo, codigo])).rows[0];
  const rack = await elem('rack', 'BL1-3-TI-RK01');
  const painel = await elem('patch_panel', 'BL1-3-TI-RK01-PP01', rack.id);
  const sw = await elem('switch', 'BL1-3-TI-RK01-SW01', rack.id);
  const tomada = await elem('tomada', 'BL1-3-A12');
  ok(/^[a-f0-9]{32}$/.test(rack.qr_token), 'qr_token gerado automaticamente');

  const porta = async (elemento, lado, numero, meio, conector = 'RJ45') => (await db.query(
    `insert into public.mapa_rede_portas (elemento_id, lado, numero, meio, conector) values ($1, $2, $3, $4, $5) returning id`,
    [elemento, lado, numero, meio, conector])).rows[0].id;
  const ppF1 = await porta(painel.id, 'frente', 1, 'cobre');
  const ppT1 = await porta(painel.id, 'traseira', 1, 'cobre', null);
  const sw1 = await porta(sw.id, 'unico', 1, 'cobre');
  const sw2 = await porta(sw.id, 'unico', 2, 'cobre');
  const tm1 = await porta(tomada.id, 'unico', 1, 'cobre');
  const swSfp = await porta(sw.id, 'unico', 49, 'fibra_sm', 'LC');

  const lig = async (tipo, a, b) => (await db.query(
    `insert into public.mapa_rede_ligacoes (tipo, porta_a_id, porta_b_id) values ($1, $2, $3) returning id`,
    [tipo, a, b])).rows[0].id;
  await lig('passagem_interna', ppF1, ppT1);
  const cabo = await lig('cabo', ppT1, tm1);
  const patch = await lig('patch_cord', sw1, ppF1);
  ok(Boolean(patch), 'caminho switch → painel → tomada montado');

  await falha(db, `insert into public.mapa_rede_ligacoes (tipo, porta_a_id, porta_b_id) values ('patch_cord', $1, $2)`, [sw2, ppF1], 'já tem uma ligação', 'porta com patch em uso não recebe outro');
  await falha(db, `insert into public.mapa_rede_ligacoes (tipo, porta_a_id, porta_b_id) values ('patch_cord', $1, $2)`, [swSfp, tm1], 'cobre com fibra', 'cobre com fibra é recusado');
  await falha(db, `insert into public.mapa_rede_ligacoes (tipo, porta_a_id, porta_b_id) values ('fusao', $1, $2)`, [sw2, tm1], 'mesmo elemento', 'fusão entre elementos diferentes é recusada');
  await falha(db, `delete from public.mapa_rede_portas where id = $1`, [tm1], 'foreign key', 'porta com ligação não pode ser apagada');
  await falha(db, `delete from public.mapa_rede_elementos where id = $1`, [painel.id], 'foreign key', 'elemento com ligações não pode ser apagado');

  await db.query(`update public.mapa_rede_ligacoes set situacao = 'desativado' where id = $1`, [patch]);
  const { rows: [{ n }] } = await db.query(`select count(*)::int n from public.mapa_rede_ligacao_pontas where porta_id = $1 and categoria = 'externa'`, [ppF1]);
  ok(n === 0, 'desativar a ligação libera a porta');
  await lig('patch_cord', sw2, ppF1);
  ok(true, 'porta liberada aceita novo patch');

  const { rows: [v] } = await db.query(`update public.mapa_rede_ligacoes set observacoes = 'x' where id = $1 returning version`, [cabo]);
  ok(v.version === 2, 'version incrementa no update');

  const { rows: [log] } = await db.query(`insert into public.mapa_rede_audit_logs (actor_id, acao, entidade) values ($1, 'teste', 'x') returning id`, [usr.id]);
  await falha(db, `update public.mapa_rede_audit_logs set acao = 'y' where id = $1`, [log.id], '', 'auditoria não aceita UPDATE');
  await falha(db, `delete from public.mapa_rede_audit_logs where id = $1`, [log.id], '', 'auditoria não aceita DELETE');

  const { rows: [os] } = await db.query(`insert into public.mapa_rede_ordens_servico (titulo, criado_por) values ('Ampliação 3º andar', $1) returning numero`, [usr.id]);
  ok(Number(os.numero) >= 1, 'ordem de serviço numerada automaticamente');
  await db.query('rollback');

  console.log('\nAcesso negado aos papéis do Supabase');
  for (const r of ['anon', 'authenticated', 'service_role']) {
    await db.query('begin');
    await db.query(`set local role ${r}`);
    try {
      await db.query('select * from public.mapa_rede_elementos');
      ok(false, `${r} não lê mapa_rede_elementos`);
    } catch (e) {
      ok(e.code === '42501', `${r} não lê mapa_rede_elementos (42501)`);
    }
    await db.query('rollback');
  }

  await db.end();
  console.log(`\n${total - falhas}/${total} verificações passaram.`);
  process.exit(falhas ? 1 : 0);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
