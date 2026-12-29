// Teste de integração: API real conectada como mapa_rede_api num Postgres LOCAL descartável.
// TEST_DATABASE_URL = servidor local com usuário postgres (ex.: postgresql://postgres@localhost/postgres?host=/tmp/pg&port=5433)
import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { join } from 'node:path';
import { Client } from 'pg';
import type { INestApplication } from '@nestjs/common';
import { carregarEnv } from './config/env';
import { criarApp } from './main';

const BASE = process.env.TEST_DATABASE_URL;
const DB = 'mapa_rede_api_teste';
const importar = new Function('p', 'return import(p)') as (p: string) => Promise<any>;

let app: INestApplication;
let url = '';

async function api(email: string | null, metodo: string, caminho: string, corpo?: unknown) {
  const r = await fetch(`${url}/api/v1${caminho}`, {
    method: metodo,
    headers: { 'content-type': 'application/json', ...(email ? { authorization: `Bearer teste:${email}` } : {}) },
    body: corpo === undefined ? undefined : JSON.stringify(corpo),
  });
  const texto = await r.text();
  return { status: r.status, corpo: texto ? JSON.parse(texto) : null };
}
const ADMIN = 'admin@example.test';
const INTERNO = 'redes@example.test';
const INSTALADOR = 'tecnico@example.test';
const LEITOR = 'leitura@example.test';

before(async () => {
  if (!BASE) throw new Error('Defina TEST_DATABASE_URL (Postgres local).');
  const u = new URL(BASE);
  const socket = u.searchParams.get('host') || '';
  if (!['localhost', '127.0.0.1'].includes(u.hostname) && !socket.startsWith('/')) throw new Error('Só roda em Postgres local.');

  const adm = new Client({ connectionString: BASE });
  await adm.connect();
  await adm.query(`drop database if exists ${DB}`);
  await adm.query(`create database ${DB}`);
  await adm.end();

  const dbUrl = new URL(BASE);
  dbUrl.pathname = `/${DB}`;
  const db = new Client({ connectionString: dbUrl.toString() });
  await db.connect();
  await db.query(`
    do $$ begin
      if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
      if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
      if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
    end $$;
    create schema if not exists auth;`);
  const { aplicar } = await importar(join(__dirname, '..', '..', 'database', 'scripts', 'migrate.mjs'));
  await aplicar(db, { log: () => {} });
  // Só no teste local: o papel ganha login (na implantação isso é feito à mão pelo administrador).
  await db.query(`alter role mapa_rede_api login password 'teste-local'`);
  await db.query(`insert into public.mapa_rede_authorized_users (email, nome, papel) values ($1, 'Admin', 'admin')`, [ADMIN]);
  await db.end();

  const apiUrl = new URL(dbUrl.toString());
  apiUrl.username = 'mapa_rede_api';
  apiUrl.password = 'teste-local';
  const env = carregarEnv({ NODE_ENV: 'test', AUTH_MODE: 'teste', DATABASE_URL: apiUrl.toString(), PORT: '0' });
  app = await criarApp(env);
  await app.listen(0);
  url = await app.getUrl();
  url = url.replace('[::1]', '127.0.0.1');
});

after(async () => {
  await app?.close();
  // O papel é do cluster: devolve ao estado das migrations (sem login) para não afetar outros testes.
  const adm = new Client({ connectionString: BASE });
  await adm.connect();
  await adm.query(`alter role mapa_rede_api nologin password null`);
  await adm.end();
});

test('configuração recusa papel errado e modo teste fora de teste', () => {
  assert.throws(() => carregarEnv({ DATABASE_URL: 'postgresql://postgres:x@localhost/db', AUTH_MODE: 'teste', NODE_ENV: 'test' }), /mapa_rede_api/);
  assert.throws(() => carregarEnv({ DATABASE_URL: 'postgresql://mapa_rede_api:user@db.example.test/db', SUPABASE_URL: 'https://x.supabase.co', SUPABASE_ANON_KEY: 'a' }), /DATABASE_SSL_CA_FILE/);
  assert.throws(() => carregarEnv({ DATABASE_URL: 'postgresql://mapa_rede_api:x@localhost/db?sslmode=require', AUTH_MODE: 'teste', NODE_ENV: 'test' }), /sslmode/);
  assert.throws(() => carregarEnv({ DATABASE_URL: 'postgresql://mapa_rede_api:x@localhost/db', AUTH_MODE: 'teste', NODE_ENV: 'production' }), /AUTH_MODE/);
});

test('fluxo completo', async () => {
  // ----- autenticação e autorização
  assert.equal((await api(null, 'GET', '/saude')).status, 200);
  assert.equal((await api(null, 'GET', '/me')).status, 401);
  assert.equal((await api('estranho@example.test', 'GET', '/me')).status, 403, 'sem cadastro prévio não entra');
  const me = await api(ADMIN, 'GET', '/me');
  assert.equal(me.corpo.papel, 'admin');

  const criarU = (email: string, papel: string, empresa?: string) =>
    api(ADMIN, 'POST', '/usuarios', { email, nome: email.split('@')[0], papel, empresa });
  assert.equal((await criarU(INTERNO, 'interno')).status, 201);
  const inst = await criarU(INSTALADOR, 'instalador', 'Instaladora Exemplo');
  assert.equal(inst.status, 201);
  const leitor = await criarU(LEITOR, 'leitor');
  assert.equal((await criarU(INTERNO, 'interno')).status, 409, 'e-mail duplicado');
  assert.equal((await api(INTERNO, 'POST', '/usuarios', { email: 'x@example.test', nome: 'x', papel: 'admin' })).status, 403);

  // ----- locais e elementos (equipe interna)
  const loc = async (parent_id: string | null, tipo: string, codigo: string, nome: string) =>
    (await api(INTERNO, 'POST', '/locais', { parent_id, tipo, codigo, nome })).corpo;
  const predio = await loc(null, 'predio', 'bl1', 'Bloco 1');
  assert.equal(predio.codigo, 'BL1', 'código normalizado em maiúsculas');
  const andar = await loc(predio.id, 'andar', '3', '3º andar');
  const sala = await loc(andar.id, 'sala', 'ti', 'Sala de TI');
  const sala2 = await loc(andar.id, 'sala', 'cpd', 'CPD');

  const el = async (quem: string, corpo: Record<string, unknown>) => api(quem, 'POST', '/elementos', corpo);
  const rack = (await el(INTERNO, { local_id: sala.id, tipo: 'rack', codigo: 'BL1-3-TI-RK01', nome: 'Rack 01' })).corpo;
  const painelR = await el(INTERNO, {
    local_id: sala.id, parent_id: rack.id, tipo: 'patch_panel', codigo: 'BL1-3-TI-RK01-PP01', nome: 'Patch panel 01', posicao_u: 40,
    portas: { quantidade: 24, meio: 'cobre', conector: 'RJ45', com_traseira: true },
  });
  assert.equal(painelR.status, 201);
  const painel = painelR.corpo;
  assert.equal(painel.portas.length, 48, 'frente + traseira');
  assert.equal(painel.portas.filter((p: any) => p.ligacoes.length === 1).length, 48, 'passagens internas criadas');
  assert.equal(painel.local_caminho, 'Bloco 1 / 3º andar / Sala de TI');
  const sw = (await el(INTERNO, {
    local_id: sala.id, parent_id: rack.id, tipo: 'switch', codigo: 'BL1-3-TI-RK01-SW01', nome: 'Switch acesso 01',
    portas: { quantidade: 24, meio: 'cobre', conector: 'RJ45' },
  })).corpo;
  const tomada = (await el(INTERNO, {
    local_id: andar.id, tipo: 'tomada', codigo: 'BL1-3-A12', nome: 'Tomada A12 (RH)',
    portas: { quantidade: 2, meio: 'cobre', conector: 'RJ45' },
  })).corpo;

  const porta = (e: any, lado: string, n: number) => e.portas.find((p: any) => p.lado === lado && p.numero === n);
  const lig = (quem: string, corpo: Record<string, unknown>) => api(quem, 'POST', '/ligacoes', corpo);
  assert.equal((await lig(INTERNO, { tipo: 'cabo', porta_a_id: porta(painel, 'traseira', 1).id, porta_b_id: porta(tomada, 'unico', 1).id, comprimento_m: 42 })).status, 201);
  const patch = (await lig(INTERNO, { tipo: 'patch_cord', porta_a_id: porta(sw, 'unico', 1).id, porta_b_id: porta(painel, 'frente', 1).id, comprimento_m: 2 })).corpo;
  assert.equal(patch.situacao, 'ativo');

  // ----- rastreio a partir da tomada
  const ras = (await api(LEITOR, 'GET', `/portas/${porta(tomada, 'unico', 1).id}/rastreio`)).corpo;
  assert.equal(ras.segmentos.length, 3);
  assert.deepEqual(ras.extremidades.map((p: any) => p.elemento.codigo).sort(), ['BL1-3-A12', 'BL1-3-TI-RK01-SW01']);
  assert.equal(ras.orcamento.comprimentoTotalM, 44);
  assert.equal(ras.orcamento.perdaTotalDb, null, 'cobre não tem orçamento em dB');

  // ----- QR e impacto
  const qr = await api(LEITOR, 'GET', `/qr/${painel.qr_token}`);
  assert.equal(qr.status, 200);
  assert.equal(qr.corpo.codigo, 'BL1-3-TI-RK01-PP01');
  assert.equal((await api(LEITOR, 'GET', `/qr/${'0'.repeat(32)}`)).status, 404);
  const imp = (await api(LEITOR, 'GET', `/elementos/${painel.id}/impacto`)).corpo;
  assert.equal(imp.total, 1, 'um caminho passa pelo painel');

  // ----- permissões
  assert.equal((await el(LEITOR, { local_id: sala.id, tipo: 'outro', codigo: 'X1', nome: 'x' })).status, 403);
  assert.equal((await el(INSTALADOR, { local_id: sala.id, tipo: 'outro', codigo: 'X1', nome: 'x' })).status, 403, 'instalador sem OS');

  // ----- concorrência
  const v1 = await api(INTERNO, 'PATCH', `/elementos/${rack.id}`, { version: rack.version, nome: 'Rack principal' });
  assert.equal(v1.status, 200);
  assert.equal((await api(INTERNO, 'PATCH', `/elementos/${rack.id}`, { version: rack.version, nome: 'Outro' })).status, 409);

  // ----- remover com ligação ativa
  const rem = await api(INTERNO, 'DELETE', `/elementos/${tomada.id}`);
  assert.equal(rem.status, 409);
  assert.match(rem.corpo.mensagem, /em uso/);

  // ----- ordem de serviço com instalador externo
  const os = (await api(INTERNO, 'POST', '/ordens', { titulo: 'Novo ponto RH', empresa_executora: 'Instaladora Exemplo', responsavel_id: inst.corpo.id })).corpo;
  assert.equal(Number(os.numero) >= 1, true);
  const tomada2R = await el(INSTALADOR, {
    local_id: andar.id, tipo: 'tomada', codigo: 'BL1-3-A13', nome: 'Tomada A13', ordem_servico_id: os.id,
    portas: { quantidade: 1, meio: 'cobre', conector: 'RJ45' },
  });
  assert.equal(tomada2R.status, 201);
  assert.equal(tomada2R.corpo.situacao, 'pendente_validacao');
  const tomada2 = tomada2R.corpo;
  const ocupada = await lig(INSTALADOR, { tipo: 'cabo', porta_a_id: porta(painel, 'traseira', 1).id, porta_b_id: porta(tomada2, 'unico', 1).id, ordem_servico_id: os.id });
  assert.equal(ocupada.status, 409, 'porta já usada');
  assert.match(ocupada.corpo.mensagem, /já tem uma ligação/);
  const nova = await lig(INSTALADOR, { tipo: 'cabo', porta_a_id: porta(painel, 'traseira', 2).id, porta_b_id: porta(tomada2, 'unico', 1).id, comprimento_m: 38, ordem_servico_id: os.id });
  assert.equal(nova.status, 201);
  assert.equal(nova.corpo.situacao, 'pendente_validacao');
  assert.equal((await api(INSTALADOR, 'POST', `/ligacoes/${patch.id}/desativar`, { version: patch.version, motivo: 'troca' })).status, 403, 'instalador não mexe no que já foi validado');
  assert.equal((await api(INSTALADOR, 'GET', '/ordens')).corpo.length, 1);

  let osAtual = (await api(INSTALADOR, 'GET', `/ordens/${os.id}`)).corpo;
  assert.equal(osAtual.itens.elementos.length, 1);
  assert.equal(osAtual.itens.ligacoes.length, 1);
  assert.equal((await api(INSTALADOR, 'POST', `/ordens/${os.id}/status`, { version: osAtual.version, status: 'aguardando_validacao' })).status, 403, 'precisa passar por em execução');
  osAtual = (await api(INSTALADOR, 'POST', `/ordens/${os.id}/status`, { version: osAtual.version, status: 'em_execucao' })).corpo;
  osAtual = (await api(INSTALADOR, 'POST', `/ordens/${os.id}/status`, { version: osAtual.version, status: 'aguardando_validacao' })).corpo;
  assert.equal(osAtual.status, 'aguardando_validacao');
  assert.equal((await api(INSTALADOR, 'POST', `/ordens/${os.id}/validar`, { version: osAtual.version })).status, 403);
  const validada = (await api(INTERNO, 'POST', `/ordens/${os.id}/validar`, { version: osAtual.version })).corpo;
  assert.equal(validada.status, 'concluida');
  assert.equal(validada.ativados.elementos, 1);
  assert.equal(validada.ativados.ligacoes, 1);
  assert.equal((await api(LEITOR, 'GET', `/elementos/${tomada2.id}`)).corpo.situacao, 'ativo');
  assert.equal((await el(INSTALADOR, { local_id: sala.id, tipo: 'outro', codigo: 'X2', nome: 'x', ordem_servico_id: os.id })).status, 403, 'OS encerrada');

  // ----- histórico do painel registra conexões
  const hist = (await api(LEITOR, 'GET', `/historico?entidade=elemento&id=${painel.id}`)).corpo;
  assert.ok(hist.some((h: any) => h.acao === 'conectar' && h.autor_nome === 'tecnico'), 'conexão do instalador no histórico do painel');

  // ----- fibra monomodo: switch SFP → DIO → backbone 250 m → DIO → switch
  const dio = async (codigo: string, local: string) => (await el(INTERNO, {
    local_id: local, tipo: 'dio', codigo, nome: codigo,
    portas: { quantidade: 12, meio: 'fibra_sm', conector: 'LC', com_traseira: true, conector_traseira: null },
  })).corpo;
  const dioA = await dio('BL1-3-TI-DIO01', sala.id);
  const dioB = await dio('BL1-3-CPD-DIO01', sala2.id);
  const swCore = (await el(INTERNO, { local_id: sala2.id, tipo: 'switch', codigo: 'BL1-3-CPD-CORE', nome: 'Core', portas: { quantidade: 4, meio: 'fibra_sm', conector: 'LC' } })).corpo;
  const swSfp = (await api(INTERNO, 'POST', `/elementos/${sw.id}/portas`, { quantidade: 2, inicio: 25, meio: 'fibra_sm', conector: 'LC' })).corpo;
  const cabo = (await api(INTERNO, 'POST', '/cabos', { codigo: 'BB-TI-CPD-01', meio: 'fibra_sm', uso: 'backbone', num_fibras: 12, comprimento_m: 250 })).corpo;
  const f1 = await lig(INTERNO, { tipo: 'cabo', cabo_id: cabo.id, fibra_numero: 1, porta_a_id: porta(dioA, 'traseira', 1).id, porta_b_id: porta(dioB, 'traseira', 1).id });
  assert.equal(Number(f1.corpo.comprimento_m), 250, 'herda o comprimento do cabo');
  await lig(INTERNO, { tipo: 'patch_cord', porta_a_id: porta(swSfp, 'unico', 25).id, porta_b_id: porta(dioA, 'frente', 1).id, comprimento_m: 3 });
  await lig(INTERNO, { tipo: 'patch_cord', porta_a_id: porta(dioB, 'frente', 1).id, porta_b_id: porta(swCore, 'unico', 1).id, comprimento_m: 3 });
  assert.equal((await lig(INTERNO, { tipo: 'patch_cord', porta_a_id: porta(swSfp, 'unico', 26).id, porta_b_id: porta(sw, 'unico', 5).id })).status, 422, 'fibra com cobre');

  const rf = (await api(LEITOR, 'GET', `/portas/${porta(dioA, 'frente', 1).id}/rastreio?onda=1310`)).corpo;
  assert.equal(rf.segmentos.length, 5);
  assert.equal(rf.orcamento.comprimentoTotalM, 256);
  assert.equal(rf.orcamento.conectores, 2, 'só as frentes têm conector; traseiras com pigtail');
  // 0,256 km × 1,0 + 2 × 0,75 = 1,756
  assert.equal(rf.orcamento.perdaTotalDb, 1.76);
  const cab = (await api(LEITOR, 'GET', `/cabos/${cabo.id}`)).corpo;
  assert.equal(cab.fibras.length, 1);

  // ----- medição real substitui a estimativa
  const segCabo = rf.segmentos.find((s: any) => s.tipo === 'cabo');
  const l1 = (await api(LEITOR, 'GET', `/ligacoes/${segCabo.ligacao_id}`)).corpo;
  assert.equal((await api(INTERNO, 'PATCH', `/ligacoes/${l1.id}`, { version: l1.version, perda_medida_db: 0.4 })).status, 200);
  const rf2 = (await api(LEITOR, 'GET', `/portas/${porta(dioA, 'frente', 1).id}/rastreio?onda=1310`)).corpo;
  assert.equal(rf2.orcamento.perdaTotalDb, 1.91); // 0,006 dos patches + 1,5 dos conectores + 0,4 medido
  assert.equal((await api(INSTALADOR, 'POST', '/medicoes', { porta_origem_id: porta(dioA, 'frente', 1).id, porta_destino_id: porta(dioB, 'frente', 1).id, comprimento_onda_nm: 1310, perda_db: 1.2, resultado: 'aprovado' })).status, 201);

  // ----- desconectar libera a porta e registra o motivo
  const patchAtual = (await api(LEITOR, 'GET', `/ligacoes/${patch.id}`)).corpo;
  assert.equal((await api(INTERNO, 'POST', `/ligacoes/${patch.id}/desativar`, { version: patchAtual.version, motivo: 'Mudança de VLAN' })).status, 201);
  assert.equal((await lig(INTERNO, { tipo: 'patch_cord', porta_a_id: porta(sw, 'unico', 2).id, porta_b_id: porta(painel, 'frente', 1).id })).status, 201);

  // ----- busca
  const busca = (await api(LEITOR, 'GET', '/busca?q=A13')).corpo;
  assert.equal(busca.elementos[0].codigo, 'BL1-3-A13');

  // ----- revogação vale na hora
  const lista = (await api(ADMIN, 'GET', '/usuarios')).corpo;
  const l = lista.find((x: any) => x.email === LEITOR);
  assert.equal((await api(ADMIN, 'PATCH', `/usuarios/${leitor.corpo.id}`, { version: l.version, is_active: false })).status, 200);
  assert.equal((await api(LEITOR, 'GET', '/me')).status, 403);
});
