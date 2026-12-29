-- Mapa de Rede Rede · 0002 · Rede física
-- Ordens de serviço, locais, elementos (rack, painel, DIO, switch, tomada...),
-- portas, cabos, ligações (patch, cabo, fusão, passagem interna) e medições.

begin;

-- ---------------------------------------------------------------- enums
do $$
begin
  if not exists (select 1 from pg_type where typname = 'mapa_rede_tipo_local') then
    create type public.mapa_rede_tipo_local as enum ('predio', 'andar', 'sala', 'area_externa');
  end if;
  if not exists (select 1 from pg_type where typname = 'mapa_rede_tipo_elemento') then
    create type public.mapa_rede_tipo_elemento as enum (
      'rack', 'patch_panel', 'dio', 'caixa_emenda', 'switch', 'roteador',
      'conversor', 'access_point', 'tomada', 'outro');
  end if;
  if not exists (select 1 from pg_type where typname = 'mapa_rede_meio') then
    create type public.mapa_rede_meio as enum ('cobre', 'fibra_sm', 'fibra_mm');
  end if;
  if not exists (select 1 from pg_type where typname = 'mapa_rede_situacao') then
    create type public.mapa_rede_situacao as enum ('planejado', 'pendente_validacao', 'ativo', 'desativado');
  end if;
  if not exists (select 1 from pg_type where typname = 'mapa_rede_tipo_ligacao') then
    -- patch_cord e cabo: ligação externa (entre elementos)
    -- fusao e passagem_interna: ligação interna (dentro do mesmo elemento)
    create type public.mapa_rede_tipo_ligacao as enum ('patch_cord', 'cabo', 'fusao', 'passagem_interna');
  end if;
  if not exists (select 1 from pg_type where typname = 'mapa_rede_status_os') then
    create type public.mapa_rede_status_os as enum (
      'aberta', 'em_execucao', 'aguardando_validacao', 'concluida', 'cancelada');
  end if;
end $$;

-- ------------------------------------------------------------- funções
-- Impede ciclos em hierarquias (local dentro de local, elemento dentro de elemento).
create or replace function mapa_rede.forbid_hierarchy_cycle()
returns trigger language plpgsql set search_path = '' as $$
declare
  v_atual uuid := new.parent_id;
  v_passos integer := 0;
begin
  while v_atual is not null loop
    if v_atual = new.id then
      raise exception 'Hierarquia circular em %', tg_table_name using errcode = '23514';
    end if;
    v_passos := v_passos + 1;
    if v_passos > 64 then
      raise exception 'Hierarquia muito profunda em %', tg_table_name using errcode = '23514';
    end if;
    execute format('select parent_id from public.%I where id = $1', tg_table_name)
      into v_atual using v_atual;
  end loop;
  return new;
end $$;

create or replace function mapa_rede.meio_classe(p public.mapa_rede_meio)
returns text language sql immutable set search_path = '' as $$
  select case when p = 'cobre' then 'cobre' else 'fibra' end
$$;

-- Valida uma ligação e mantém a tabela de pontas, que garante por índice único
-- que cada porta tem no máximo uma ligação externa e uma interna em uso.
create or replace function mapa_rede.sync_ligacao_pontas()
returns trigger language plpgsql set search_path = '' as $$
declare
  a record;
  b record;
  v_categoria text;
begin
  if tg_op = 'DELETE' then
    delete from public.mapa_rede_ligacao_pontas where ligacao_id = old.id;
    return old;
  end if;

  select p.id, p.elemento_id, p.meio into a from public.mapa_rede_portas p where p.id = new.porta_a_id;
  select p.id, p.elemento_id, p.meio into b from public.mapa_rede_portas p where p.id = new.porta_b_id;

  v_categoria := case when new.tipo in ('fusao', 'passagem_interna') then 'interna' else 'externa' end;

  if v_categoria = 'interna' and a.elemento_id <> b.elemento_id then
    raise exception 'Fusão e passagem interna ligam portas do mesmo elemento' using errcode = '23514';
  end if;
  if mapa_rede.meio_classe(a.meio) <> mapa_rede.meio_classe(b.meio) then
    raise exception 'Não é possível ligar cobre com fibra' using errcode = '23514';
  end if;
  if a.meio <> b.meio then
    raise exception 'Fibra monomodo e multimodo não podem ser ligadas' using errcode = '23514';
  end if;

  delete from public.mapa_rede_ligacao_pontas where ligacao_id = new.id;
  if new.situacao <> 'desativado' then
    insert into public.mapa_rede_ligacao_pontas (ligacao_id, porta_id, categoria)
    values (new.id, new.porta_a_id, v_categoria), (new.id, new.porta_b_id, v_categoria);
  end if;
  return new;
exception
  when unique_violation then
    raise exception 'Uma das portas já tem uma ligação % em uso', v_categoria using errcode = '23505';
end $$;

revoke all on function mapa_rede.forbid_hierarchy_cycle() from public;
revoke all on function mapa_rede.meio_classe(public.mapa_rede_meio) from public;
revoke all on function mapa_rede.sync_ligacao_pontas() from public;
grant execute on function mapa_rede.forbid_hierarchy_cycle() to mapa_rede_api;
grant execute on function mapa_rede.meio_classe(public.mapa_rede_meio) to mapa_rede_api;
grant execute on function mapa_rede.sync_ligacao_pontas() to mapa_rede_api;

-- ---------------------------------------------------- ordens de serviço
create table if not exists public.mapa_rede_ordens_servico (
  id                uuid primary key default gen_random_uuid(),
  numero            bigint generated always as identity,
  titulo            text not null,
  descricao         text,
  status            public.mapa_rede_status_os not null default 'aberta',
  empresa_executora text,
  responsavel_id    uuid,
  criado_por        uuid,
  validado_por      uuid,
  validado_em       timestamptz,
  version           integer not null default 1,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint mapa_rede_ordens_servico_numero_key unique (numero),
  constraint mapa_rede_ordens_servico_titulo_chk check (length(btrim(titulo)) between 1 and 200),
  constraint mapa_rede_ordens_servico_responsavel_fkey
    foreign key (responsavel_id) references public.mapa_rede_authorized_users (id) on delete set null,
  constraint mapa_rede_ordens_servico_criado_por_fkey
    foreign key (criado_por) references public.mapa_rede_authorized_users (id) on delete set null,
  constraint mapa_rede_ordens_servico_validado_por_fkey
    foreign key (validado_por) references public.mapa_rede_authorized_users (id) on delete set null
);
create index if not exists mapa_rede_ordens_servico_responsavel_idx on public.mapa_rede_ordens_servico (responsavel_id);
create index if not exists mapa_rede_ordens_servico_criado_por_idx on public.mapa_rede_ordens_servico (criado_por);
create index if not exists mapa_rede_ordens_servico_validado_por_idx on public.mapa_rede_ordens_servico (validado_por);
create index if not exists mapa_rede_ordens_servico_status_idx on public.mapa_rede_ordens_servico (status, created_at desc);

-- --------------------------------------------------------------- locais
create table if not exists public.mapa_rede_locais (
  id          uuid primary key default gen_random_uuid(),
  parent_id   uuid,
  tipo        public.mapa_rede_tipo_local not null,
  nome        text not null,
  codigo      text not null,                -- ex.: BL1, 3A, SALA-TI (TIA-606)
  observacoes text,
  created_by  uuid,
  version     integer not null default 1,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint mapa_rede_locais_parent_fkey
    foreign key (parent_id) references public.mapa_rede_locais (id) on delete restrict,
  constraint mapa_rede_locais_created_by_fkey
    foreign key (created_by) references public.mapa_rede_authorized_users (id) on delete set null,
  constraint mapa_rede_locais_codigo_key unique nulls not distinct (parent_id, codigo),
  constraint mapa_rede_locais_nome_chk check (length(btrim(nome)) between 1 and 160),
  constraint mapa_rede_locais_codigo_chk check (codigo ~ '^[A-Z0-9][A-Z0-9._-]{0,31}$')
);
create index if not exists mapa_rede_locais_parent_idx on public.mapa_rede_locais (parent_id);
create index if not exists mapa_rede_locais_created_by_idx on public.mapa_rede_locais (created_by);

-- ------------------------------------------------------------ elementos
create table if not exists public.mapa_rede_elementos (
  id                uuid primary key default gen_random_uuid(),
  local_id          uuid not null,
  parent_id         uuid,                    -- ex.: painel dentro de um rack
  tipo              public.mapa_rede_tipo_elemento not null,
  codigo            text not null,           -- identificador único da etiqueta
  nome              text not null,
  fabricante        text,
  modelo            text,
  posicao_u         smallint,
  qr_token          text not null default replace(gen_random_uuid()::text, '-', ''),
  situacao          public.mapa_rede_situacao not null default 'ativo',
  ordem_servico_id  uuid,
  observacoes       text,
  created_by        uuid,
  updated_by        uuid,
  version           integer not null default 1,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint mapa_rede_elementos_local_fkey
    foreign key (local_id) references public.mapa_rede_locais (id) on delete restrict,
  constraint mapa_rede_elementos_parent_fkey
    foreign key (parent_id) references public.mapa_rede_elementos (id) on delete restrict,
  constraint mapa_rede_elementos_os_fkey
    foreign key (ordem_servico_id) references public.mapa_rede_ordens_servico (id) on delete set null,
  constraint mapa_rede_elementos_created_by_fkey
    foreign key (created_by) references public.mapa_rede_authorized_users (id) on delete set null,
  constraint mapa_rede_elementos_updated_by_fkey
    foreign key (updated_by) references public.mapa_rede_authorized_users (id) on delete set null,
  constraint mapa_rede_elementos_codigo_key unique (codigo),
  constraint mapa_rede_elementos_qr_token_key unique (qr_token),
  constraint mapa_rede_elementos_codigo_chk check (codigo ~ '^[A-Z0-9][A-Z0-9._/-]{0,63}$'),
  constraint mapa_rede_elementos_nome_chk check (length(btrim(nome)) between 1 and 160),
  constraint mapa_rede_elementos_qr_chk check (qr_token ~ '^[a-f0-9]{32}$'),
  constraint mapa_rede_elementos_posicao_chk check (posicao_u is null or posicao_u between 1 and 60)
);
create index if not exists mapa_rede_elementos_local_idx on public.mapa_rede_elementos (local_id);
create index if not exists mapa_rede_elementos_parent_idx on public.mapa_rede_elementos (parent_id);
create index if not exists mapa_rede_elementos_os_idx on public.mapa_rede_elementos (ordem_servico_id);
create index if not exists mapa_rede_elementos_created_by_idx on public.mapa_rede_elementos (created_by);
create index if not exists mapa_rede_elementos_updated_by_idx on public.mapa_rede_elementos (updated_by);

-- --------------------------------------------------------------- portas
create table if not exists public.mapa_rede_portas (
  id           uuid primary key default gen_random_uuid(),
  elemento_id  uuid not null,
  lado         text not null default 'unico',  -- frente, traseira ou unico
  numero       smallint not null,
  rotulo       text,
  meio         public.mapa_rede_meio not null,
  conector     text,                            -- RJ45, LC, SC, MPO... nulo = fusão/pigtail
  observacoes  text,
  version      integer not null default 1,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint mapa_rede_portas_elemento_fkey
    foreign key (elemento_id) references public.mapa_rede_elementos (id) on delete cascade,
  constraint mapa_rede_portas_numero_key unique (elemento_id, lado, numero),
  constraint mapa_rede_portas_lado_chk check (lado in ('frente', 'traseira', 'unico')),
  constraint mapa_rede_portas_numero_chk check (numero between 1 and 1024)
);
create index if not exists mapa_rede_portas_elemento_idx on public.mapa_rede_portas (elemento_id);

-- ---------------------------------------------------------------- cabos
-- Agrupa as fibras (ou o cabo de cobre) que formam um mesmo cabo físico.
create table if not exists public.mapa_rede_cabos (
  id                uuid primary key default gen_random_uuid(),
  codigo            text not null,
  meio              public.mapa_rede_meio not null,
  uso               text not null default 'horizontal',   -- horizontal, backbone, externo
  num_fibras        smallint,
  comprimento_m     numeric(9, 2),
  fabricante        text,
  situacao          public.mapa_rede_situacao not null default 'ativo',
  ordem_servico_id  uuid,
  observacoes       text,
  created_by        uuid,
  version           integer not null default 1,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint mapa_rede_cabos_codigo_key unique (codigo),
  constraint mapa_rede_cabos_codigo_chk check (codigo ~ '^[A-Z0-9][A-Z0-9._/-]{0,63}$'),
  constraint mapa_rede_cabos_uso_chk check (uso in ('horizontal', 'backbone', 'externo')),
  constraint mapa_rede_cabos_fibras_chk check (num_fibras is null or num_fibras between 1 and 864),
  constraint mapa_rede_cabos_comprimento_chk check (comprimento_m is null or comprimento_m >= 0),
  constraint mapa_rede_cabos_os_fkey
    foreign key (ordem_servico_id) references public.mapa_rede_ordens_servico (id) on delete set null,
  constraint mapa_rede_cabos_created_by_fkey
    foreign key (created_by) references public.mapa_rede_authorized_users (id) on delete set null
);
create index if not exists mapa_rede_cabos_os_idx on public.mapa_rede_cabos (ordem_servico_id);
create index if not exists mapa_rede_cabos_created_by_idx on public.mapa_rede_cabos (created_by);

-- ------------------------------------------------------------- ligações
create table if not exists public.mapa_rede_ligacoes (
  id                    uuid primary key default gen_random_uuid(),
  tipo                  public.mapa_rede_tipo_ligacao not null,
  porta_a_id            uuid not null,
  porta_b_id            uuid not null,
  cabo_id               uuid,
  fibra_numero          smallint,
  comprimento_m         numeric(9, 2),
  perda_medida_db       numeric(6, 2),
  situacao              public.mapa_rede_situacao not null default 'ativo',
  ordem_servico_id      uuid,
  observacoes           text,
  created_by            uuid,
  updated_by            uuid,
  version               integer not null default 1,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  constraint mapa_rede_ligacoes_porta_a_fkey
    foreign key (porta_a_id) references public.mapa_rede_portas (id) on delete restrict,
  constraint mapa_rede_ligacoes_porta_b_fkey
    foreign key (porta_b_id) references public.mapa_rede_portas (id) on delete restrict,
  constraint mapa_rede_ligacoes_cabo_fkey
    foreign key (cabo_id) references public.mapa_rede_cabos (id) on delete restrict,
  constraint mapa_rede_ligacoes_os_fkey
    foreign key (ordem_servico_id) references public.mapa_rede_ordens_servico (id) on delete set null,
  constraint mapa_rede_ligacoes_created_by_fkey
    foreign key (created_by) references public.mapa_rede_authorized_users (id) on delete set null,
  constraint mapa_rede_ligacoes_updated_by_fkey
    foreign key (updated_by) references public.mapa_rede_authorized_users (id) on delete set null,
  constraint mapa_rede_ligacoes_portas_chk check (porta_a_id <> porta_b_id),
  constraint mapa_rede_ligacoes_comprimento_chk check (comprimento_m is null or comprimento_m >= 0),
  constraint mapa_rede_ligacoes_perda_chk check (perda_medida_db is null or perda_medida_db between 0 and 99),
  constraint mapa_rede_ligacoes_cabo_chk check (cabo_id is null or tipo = 'cabo')
);
create index if not exists mapa_rede_ligacoes_porta_a_idx on public.mapa_rede_ligacoes (porta_a_id);
create index if not exists mapa_rede_ligacoes_porta_b_idx on public.mapa_rede_ligacoes (porta_b_id);
create index if not exists mapa_rede_ligacoes_cabo_idx on public.mapa_rede_ligacoes (cabo_id);
create index if not exists mapa_rede_ligacoes_os_idx on public.mapa_rede_ligacoes (ordem_servico_id);
create index if not exists mapa_rede_ligacoes_created_by_idx on public.mapa_rede_ligacoes (created_by);
create index if not exists mapa_rede_ligacoes_updated_by_idx on public.mapa_rede_ligacoes (updated_by);

-- Pontas em uso: no máximo uma ligação externa e uma interna por porta.
create table if not exists public.mapa_rede_ligacao_pontas (
  ligacao_id  uuid not null,
  porta_id    uuid not null,
  categoria   text not null,
  constraint mapa_rede_ligacao_pontas_pkey primary key (ligacao_id, porta_id),
  constraint mapa_rede_ligacao_pontas_porta_key unique (porta_id, categoria),
  constraint mapa_rede_ligacao_pontas_categoria_chk check (categoria in ('externa', 'interna')),
  constraint mapa_rede_ligacao_pontas_ligacao_fkey
    foreign key (ligacao_id) references public.mapa_rede_ligacoes (id) on delete cascade,
  constraint mapa_rede_ligacao_pontas_porta_fkey
    foreign key (porta_id) references public.mapa_rede_portas (id) on delete restrict
);

-- ------------------------------------------------------------- medições
create table if not exists public.mapa_rede_medicoes (
  id                    uuid primary key default gen_random_uuid(),
  porta_origem_id       uuid not null,
  porta_destino_id      uuid not null,
  comprimento_onda_nm   smallint,
  perda_db              numeric(6, 2),
  comprimento_m         numeric(9, 2),
  resultado             text not null default 'informativo',
  equipamento           text,
  medido_em             timestamptz not null default now(),
  medido_por            uuid,
  ordem_servico_id      uuid,
  observacoes           text,
  created_at            timestamptz not null default now(),
  constraint mapa_rede_medicoes_origem_fkey
    foreign key (porta_origem_id) references public.mapa_rede_portas (id) on delete restrict,
  constraint mapa_rede_medicoes_destino_fkey
    foreign key (porta_destino_id) references public.mapa_rede_portas (id) on delete restrict,
  constraint mapa_rede_medicoes_medido_por_fkey
    foreign key (medido_por) references public.mapa_rede_authorized_users (id) on delete set null,
  constraint mapa_rede_medicoes_os_fkey
    foreign key (ordem_servico_id) references public.mapa_rede_ordens_servico (id) on delete set null,
  constraint mapa_rede_medicoes_resultado_chk check (resultado in ('aprovado', 'reprovado', 'informativo')),
  constraint mapa_rede_medicoes_onda_chk check (comprimento_onda_nm is null or comprimento_onda_nm in (850, 1300, 1310, 1490, 1550, 1625)),
  constraint mapa_rede_medicoes_perda_chk check (perda_db is null or perda_db between -10 and 99)
);
create index if not exists mapa_rede_medicoes_origem_idx on public.mapa_rede_medicoes (porta_origem_id);
create index if not exists mapa_rede_medicoes_destino_idx on public.mapa_rede_medicoes (porta_destino_id);
create index if not exists mapa_rede_medicoes_medido_por_idx on public.mapa_rede_medicoes (medido_por);
create index if not exists mapa_rede_medicoes_os_idx on public.mapa_rede_medicoes (ordem_servico_id);

-- ------------------------------------------------------------ triggers
do $$
declare
  t text;
begin
  foreach t in array array['ordens_servico', 'locais', 'elementos', 'portas', 'cabos', 'ligacoes'] loop
    execute format('drop trigger if exists mapa_rede_%1$s_version on public.mapa_rede_%1$s', t);
    execute format('create trigger mapa_rede_%1$s_version before update on public.mapa_rede_%1$s
                    for each row execute function mapa_rede.bump_version()', t);
  end loop;
end $$;

drop trigger if exists mapa_rede_locais_ciclo on public.mapa_rede_locais;
create trigger mapa_rede_locais_ciclo
  before insert or update of parent_id on public.mapa_rede_locais
  for each row execute function mapa_rede.forbid_hierarchy_cycle();

drop trigger if exists mapa_rede_elementos_ciclo on public.mapa_rede_elementos;
create trigger mapa_rede_elementos_ciclo
  before insert or update of parent_id on public.mapa_rede_elementos
  for each row execute function mapa_rede.forbid_hierarchy_cycle();

drop trigger if exists mapa_rede_ligacoes_pontas on public.mapa_rede_ligacoes;
create trigger mapa_rede_ligacoes_pontas
  after insert or update of tipo, porta_a_id, porta_b_id, situacao or delete on public.mapa_rede_ligacoes
  for each row execute function mapa_rede.sync_ligacao_pontas();

-- ------------------------------------------------------ privilégios e RLS
do $$
declare
  t text;
  g text;
begin
  for t, g in
    select * from (values
      ('ordens_servico', 'select, insert, update'),
      ('locais',         'select, insert, update, delete'),
      ('elementos',      'select, insert, update, delete'),
      ('portas',         'select, insert, update, delete'),
      ('cabos',          'select, insert, update, delete'),
      ('ligacoes',       'select, insert, update, delete'),
      ('ligacao_pontas', 'select, insert, delete'),
      ('medicoes',       'select, insert')
    ) as v(t, g)
  loop
    execute format('revoke all on table public.mapa_rede_%s from public, anon, authenticated, service_role', t);
    execute format('grant %s on table public.mapa_rede_%s to mapa_rede_api', g, t);
    execute format('alter table public.mapa_rede_%s enable row level security', t);
    execute format('drop policy if exists mapa_rede_%1$s_api on public.mapa_rede_%1$s', t);
    execute format('create policy mapa_rede_%1$s_api on public.mapa_rede_%1$s
                    for all to mapa_rede_api using (true) with check (true)', t);
  end loop;
end $$;

revoke all on sequence public.mapa_rede_ordens_servico_numero_seq from public, anon, authenticated, service_role;
grant usage on sequence public.mapa_rede_ordens_servico_numero_seq to mapa_rede_api;

commit;
