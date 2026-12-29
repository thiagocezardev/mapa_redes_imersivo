-- Mapa de Rede Rede · 0001 · Fundação
-- Papel próprio, schema de funções, usuários autorizados e auditoria.
-- Segue a skill "isolamento-por-schema": nada em auth.*,
-- nada "on all tables", nada de default privileges.

begin;

create schema if not exists mapa_rede;
revoke all on schema mapa_rede from public;

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'mapa_rede_api') then
    create role mapa_rede_api nologin noinherit nocreatedb nocreaterole nobypassrls;
  end if;
end $$;

grant usage on schema public to mapa_rede_api;
grant usage on schema mapa_rede to mapa_rede_api;

-- ---------------------------------------------------------------- enums
do $$
begin
  if not exists (select 1 from pg_type where typname = 'mapa_rede_papel') then
    create type public.mapa_rede_papel as enum ('admin', 'interno', 'instalador', 'leitor');
  end if;
end $$;

-- ------------------------------------------------------------- funções
create or replace function mapa_rede.touch_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- Incrementa a versão (controle de concorrência otimista) e o updated_at.
create or replace function mapa_rede.bump_version()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.version := old.version + 1;
  new.updated_at := now();
  return new;
end $$;

create or replace function mapa_rede.is_normalized_email(p text)
returns boolean language sql immutable set search_path = '' as $$
  select p = lower(btrim(p)) and p ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
$$;

create or replace function mapa_rede.forbid_audit_change()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'mapa_rede_audit_logs é somente inserção' using errcode = '42501';
end $$;

-- Impede remover ou rebaixar o último admin ativo.
create or replace function mapa_rede.guard_last_admin()
returns trigger language plpgsql set search_path = '' as $$
declare
  v_restantes integer;
begin
  if tg_op = 'UPDATE'
     and new.papel = 'admin' and new.is_active then
    return new;
  end if;
  if old.papel <> 'admin' or not old.is_active then
    return coalesce(new, old);
  end if;
  select count(*) into v_restantes
    from public.mapa_rede_authorized_users
   where papel = 'admin' and is_active and id <> old.id;
  if v_restantes = 0 then
    raise exception 'Não é possível remover o último administrador ativo' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end $$;

revoke all on function mapa_rede.touch_updated_at() from public;
revoke all on function mapa_rede.bump_version() from public;
revoke all on function mapa_rede.is_normalized_email(text) from public;
revoke all on function mapa_rede.forbid_audit_change() from public;
revoke all on function mapa_rede.guard_last_admin() from public;
grant execute on function mapa_rede.touch_updated_at() to mapa_rede_api;
grant execute on function mapa_rede.bump_version() to mapa_rede_api;
grant execute on function mapa_rede.is_normalized_email(text) to mapa_rede_api;
grant execute on function mapa_rede.forbid_audit_change() to mapa_rede_api;
grant execute on function mapa_rede.guard_last_admin() to mapa_rede_api;

-- ------------------------------------------------- usuários autorizados
create table if not exists public.mapa_rede_authorized_users (
  id            uuid primary key default gen_random_uuid(),
  email         text not null,
  auth_user_id  uuid,                      -- auth.users.id, sem FK (regra do banco de desenvolvimento)
  nome          text not null,
  papel         public.mapa_rede_papel not null default 'leitor',
  empresa       text,                      -- empresa instaladora, quando externo
  is_active     boolean not null default true,
  version       integer not null default 1,
  created_by    uuid,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  constraint mapa_rede_authorized_users_email_key unique (email),
  constraint mapa_rede_authorized_users_auth_key unique (auth_user_id),
  constraint mapa_rede_authorized_users_email_chk check (mapa_rede.is_normalized_email(email)),
  constraint mapa_rede_authorized_users_nome_chk check (length(btrim(nome)) between 1 and 160),
  constraint mapa_rede_authorized_users_created_by_fkey
    foreign key (created_by) references public.mapa_rede_authorized_users (id) on delete set null
);
create index if not exists mapa_rede_authorized_users_created_by_idx
  on public.mapa_rede_authorized_users (created_by);

drop trigger if exists mapa_rede_authorized_users_version on public.mapa_rede_authorized_users;
create trigger mapa_rede_authorized_users_version
  before update on public.mapa_rede_authorized_users
  for each row execute function mapa_rede.bump_version();

drop trigger if exists mapa_rede_authorized_users_last_admin on public.mapa_rede_authorized_users;
create trigger mapa_rede_authorized_users_last_admin
  before update or delete on public.mapa_rede_authorized_users
  for each row execute function mapa_rede.guard_last_admin();

revoke all on table public.mapa_rede_authorized_users from public, anon, authenticated, service_role;
grant select, insert, update on table public.mapa_rede_authorized_users to mapa_rede_api;
alter table public.mapa_rede_authorized_users enable row level security;
drop policy if exists mapa_rede_authorized_users_api on public.mapa_rede_authorized_users;
create policy mapa_rede_authorized_users_api on public.mapa_rede_authorized_users
  for all to mapa_rede_api using (true) with check (true);

-- ------------------------------------------------------------ auditoria
create table if not exists public.mapa_rede_audit_logs (
  id           bigint generated always as identity primary key,
  actor_id     uuid,
  acao         text not null,
  entidade     text not null,
  entidade_id  uuid,
  dados        jsonb not null default '{}'::jsonb,
  created_at   timestamptz not null default now(),
  constraint mapa_rede_audit_logs_actor_fkey
    foreign key (actor_id) references public.mapa_rede_authorized_users (id) on delete set null
);
create index if not exists mapa_rede_audit_logs_actor_idx on public.mapa_rede_audit_logs (actor_id);
create index if not exists mapa_rede_audit_logs_entidade_idx
  on public.mapa_rede_audit_logs (entidade, entidade_id, created_at desc);

drop trigger if exists mapa_rede_audit_logs_imutavel on public.mapa_rede_audit_logs;
create trigger mapa_rede_audit_logs_imutavel
  before update or delete on public.mapa_rede_audit_logs
  for each row execute function mapa_rede.forbid_audit_change();

revoke all on table public.mapa_rede_audit_logs from public, anon, authenticated, service_role;
revoke all on sequence public.mapa_rede_audit_logs_id_seq from public, anon, authenticated, service_role;
grant select, insert on table public.mapa_rede_audit_logs to mapa_rede_api;
grant usage on sequence public.mapa_rede_audit_logs_id_seq to mapa_rede_api;
alter table public.mapa_rede_audit_logs enable row level security;
drop policy if exists mapa_rede_audit_logs_api on public.mapa_rede_audit_logs;
create policy mapa_rede_audit_logs_api on public.mapa_rede_audit_logs
  for all to mapa_rede_api using (true) with check (true);

commit;
