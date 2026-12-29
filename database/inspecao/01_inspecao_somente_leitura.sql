-- Mapa de Rede Rede · inspeção SOMENTE LEITURA antes da implantação no Supabase local.
-- Rode no SQL Editor. Nada é alterado. Todas as contagens de colisão devem dar zero.

select 'objetos com o prefixo mapa_rede em public' as verificacao, count(*) as encontrados
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relname like 'mapa\\_rede%'
union all
select 'tipos (enums) com o prefixo', count(*)
  from pg_type t join pg_namespace n on n.oid = t.typnamespace
 where n.nspname = 'public' and t.typname like 'mapa\\_rede%'
union all
select 'schema mapa_rede já existe', count(*) from pg_namespace where nspname = 'mapa_rede'
union all
select 'papel mapa_rede_api já existe', count(*) from pg_roles where rolname = 'mapa_rede_api'
union all
select 'funções com o prefixo em qualquer schema', count(*)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where p.proname like 'mapa\\_rede%' or n.nspname = 'mapa_rede'
union all
select 'policies com o prefixo', count(*) from pg_policies where policyname like 'mapa\\_rede%';

-- O usuário que vai rodar as migrations consegue criar papéis?
select current_user, r.rolcreaterole, r.rolsuper
  from pg_roles r where r.rolname = current_user;

-- Default privileges em public (as migrations fazem revoke explícito em cada tabela nova,
-- então o resultado aqui é só informativo).
select coalesce(n.nspname, '*') as schema, d.defaclobjtype::text as tipo, d.defaclacl::text as acl
  from pg_default_acl d left join pg_namespace n on n.oid = d.defaclnamespace;
