// Retrato estrutural do banco, usado pelo verify e pelos testes.
// Somente leitura.

export const PREFIXO = 'mapa_rede';

const consultas = {
  tabelas: `
    select c.relname as nome, c.relrowsecurity as rls, c.relacl::text as acl
      from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relkind in ('r', 'p', 'v', 'm', 'S')
     order by 1`,
  colunas: `
    select table_name || '.' || column_name as nome, data_type as tipo, is_nullable as nulo,
           coalesce(column_default, '') as padrao
      from information_schema.columns where table_schema = 'public' order by 1`,
  policies: `
    select tablename || '.' || policyname as nome, cmd, roles::text as papeis, coalesce(qual, '') as usando,
           coalesce(with_check, '') as checa
      from pg_policies where schemaname in ('public', 'auth', 'storage') order by 1`,
  triggers: `
    select n.nspname || '.' || c.relname || '.' || t.tgname as nome, pg_get_triggerdef(t.oid) as def
      from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
     where not t.tgisinternal order by 1`,
  funcoes: `
    select n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as nome,
           md5(p.prosrc) as corpo, p.prosecdef as definer, p.proacl::text as acl
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname not in ('pg_catalog', 'information_schema') order by 1`,
  constraints: `
    select n.nspname || '.' || c.conname as nome, pg_get_constraintdef(c.oid) as def
      from pg_constraint c join pg_namespace n on n.oid = c.connamespace
     where n.nspname in ('public', 'auth') order by 1`,
  indices: `
    select schemaname || '.' || indexname as nome, indexdef as def
      from pg_indexes where schemaname in ('public', 'auth') order by 1`,
  tipos: `
    select t.typname as nome, coalesce(string_agg(e.enumlabel, ',' order by e.enumsortorder), '') as valores
      from pg_type t join pg_namespace n on n.oid = t.typnamespace
      left join pg_enum e on e.enumtypid = t.oid
     where n.nspname = 'public' and t.typtype = 'e' group by 1 order by 1`,
  papeis: `
    select rolname as nome, rolsuper as super, rolbypassrls as bypass, rolcanlogin as login, rolinherit as herda
      from pg_roles where rolname not like 'pg\\_%' order by 1`,
  default_privileges: `
    select coalesce(n.nspname, '*') || ':' || d.defaclobjtype::text as nome, d.defaclacl::text as acl
      from pg_default_acl d left join pg_namespace n on n.oid = d.defaclnamespace order by 1`,
  schemas: `
    select nspname as nome, nspacl::text as acl from pg_namespace
     where nspname not like 'pg\\_%' and nspname <> 'information_schema' order by 1`,
};

export async function retrato(client) {
  const r = {};
  for (const [k, sql] of Object.entries(consultas)) {
    const { rows } = await client.query(sql);
    r[k] = rows;
  }
  return r;
}

const ehNosso = (nome) => String(nome).toLowerCase().includes(PREFIXO);

// Separa o retrato em "nosso" (objetos do Mapa de Rede) e "outros".
export function separar(r) {
  const nosso = {};
  const outros = {};
  for (const [k, linhas] of Object.entries(r)) {
    nosso[k] = linhas.filter((l) => ehNosso(l.nome));
    outros[k] = linhas
      .filter((l) => !ehNosso(l.nome))
      .map((l) => {
        // Grants concedidos ao nosso papel no schema public são esperados; não contam como mudança.
        if (k === 'schemas' && l.acl) {
          return { ...l, acl: l.acl.replace(/,?mapa_rede_api=U\/\w+/g, '') };
        }
        return l;
      })
      // O papel próprio aparece em "papeis" com o prefixo, então já está em "nosso".
      ;
  }
  return { nosso, outros };
}

export function diferencas(antes, depois) {
  const saida = [];
  const chaves = new Set([...Object.keys(antes), ...Object.keys(depois)]);
  for (const k of chaves) {
    const a = new Map((antes[k] || []).map((l) => [l.nome, JSON.stringify(l)]));
    const d = new Map((depois[k] || []).map((l) => [l.nome, JSON.stringify(l)]));
    for (const [nome, v] of a) {
      if (!d.has(nome)) saida.push(`${k}: removido ${nome}`);
      else if (d.get(nome) !== v) saida.push(`${k}: alterado ${nome}\n    antes:  ${v}\n    depois: ${d.get(nome)}`);
    }
    for (const nome of d.keys()) if (!a.has(nome)) saida.push(`${k}: criado ${nome}`);
  }
  return saida;
}
