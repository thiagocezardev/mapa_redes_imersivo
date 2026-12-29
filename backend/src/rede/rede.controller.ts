import { Body, ConflictException, Controller, Delete, Get, NotFoundException, Param, Patch, Post, Query } from '@nestjs/common';
import { z } from 'zod';
import { Papeis, Usuario, UsuarioAtual } from '../auth/auth';
import { auditar } from '../common/auditoria';
import { validar } from '../common/erros';
import { DbService } from '../db/db.service';
import { checarAlteracao, situacaoParaNovo } from './permissoes';
import { RastreioService } from './rastreio.service';
import { atualizarComVersao, buscarOu404, codigo, nome, parametroUuid, textoOpc, uuid, versao } from './sql';

const TIPOS_LOCAL = ['predio', 'andar', 'sala', 'area_externa'] as const;
const TIPOS_ELEMENTO = [
  'rack', 'patch_panel', 'dio', 'caixa_emenda', 'switch', 'roteador', 'conversor', 'access_point', 'tomada', 'outro',
] as const;
const MEIOS = ['cobre', 'fibra_sm', 'fibra_mm'] as const;

const novoLocal = z.object({
  parent_id: uuid.nullish(),
  tipo: z.enum(TIPOS_LOCAL),
  nome,
  codigo: codigo(32),
  observacoes: textoOpc(),
});
const editarLocal = z.object({
  version: versao,
  parent_id: uuid.nullish(),
  nome: nome.optional(),
  codigo: codigo(32).optional(),
  observacoes: textoOpc(),
});

const portasLote = z.object({
  quantidade: z.number().int().min(1).max(288),
  meio: z.enum(MEIOS),
  conector: z.string().trim().max(20).nullish(),
  inicio: z.number().int().min(1).max(1024).default(1),
  // Painéis e DIOs: cria frente + traseira e a passagem interna entre elas.
  com_traseira: z.boolean().default(false),
  conector_traseira: z.string().trim().max(20).nullish(),
});

const novoElemento = z.object({
  local_id: uuid,
  parent_id: uuid.nullish(),
  tipo: z.enum(TIPOS_ELEMENTO),
  codigo: codigo(64),
  nome,
  fabricante: textoOpc(120),
  modelo: textoOpc(120),
  posicao_u: z.number().int().min(1).max(60).nullish(),
  observacoes: textoOpc(),
  ordem_servico_id: uuid.nullish(),
  situacao: z.enum(['planejado', 'ativo']).optional(),
  portas: portasLote.optional(),
});
const editarElemento = z.object({
  version: versao,
  local_id: uuid.optional(),
  parent_id: uuid.nullish(),
  codigo: codigo(64).optional(),
  nome: nome.optional(),
  fabricante: textoOpc(120),
  modelo: textoOpc(120),
  posicao_u: z.number().int().min(1).max(60).nullish(),
  observacoes: textoOpc(),
});
const editarPorta = z.object({
  version: versao,
  rotulo: textoOpc(60),
  conector: z.string().trim().max(20).nullish(),
  observacoes: textoOpc(),
});

const SQL_ELEMENTO = `
  select e.*,
         l.nome as local_nome,
         (with recursive cadeia as (
             select id, parent_id, codigo, nome, 0 as nivel from public.mapa_rede_locais where id = e.local_id
             union all
             select p.id, p.parent_id, p.codigo, p.nome, c.nivel + 1
               from public.mapa_rede_locais p join cadeia c on c.parent_id = p.id)
          select string_agg(nome, ' / ' order by nivel desc) from cadeia) as local_caminho,
         (select json_build_object('id', pe.id, 'codigo', pe.codigo, 'nome', pe.nome, 'tipo', pe.tipo)
            from public.mapa_rede_elementos pe where pe.id = e.parent_id) as pai,
         (select os.numero from public.mapa_rede_ordens_servico os where os.id = e.ordem_servico_id) as ordem_servico_numero
    from public.mapa_rede_elementos e
    join public.mapa_rede_locais l on l.id = e.local_id`;

const SQL_PORTAS = `
  select p.id, p.lado, p.numero, p.rotulo, p.meio, p.conector, p.observacoes, p.version,
         coalesce((
           select json_agg(json_build_object(
                    'ligacao_id', lg.id, 'tipo', lg.tipo, 'situacao', lg.situacao, 'categoria', lp.categoria,
                    'comprimento_m', lg.comprimento_m, 'version', lg.version,
                    'outra_porta', json_build_object(
                       'id', op.id, 'numero', op.numero, 'lado', op.lado, 'rotulo', op.rotulo,
                       'elemento_id', oe.id, 'elemento_codigo', oe.codigo, 'elemento_nome', oe.nome, 'elemento_tipo', oe.tipo))
                  order by lp.categoria)
             from public.mapa_rede_ligacao_pontas lp
             join public.mapa_rede_ligacoes lg on lg.id = lp.ligacao_id
             join public.mapa_rede_portas op on op.id = case when lg.porta_a_id = p.id then lg.porta_b_id else lg.porta_a_id end
             join public.mapa_rede_elementos oe on oe.id = op.elemento_id
            where lp.porta_id = p.id), '[]'::json) as ligacoes
    from public.mapa_rede_portas p
   where p.elemento_id = $1
   order by case p.lado when 'frente' then 0 when 'unico' then 1 else 2 end, p.numero`;

@Controller()
export class RedeController {
  constructor(
    private readonly db: DbService,
    private readonly rastreio: RastreioService,
  ) {}

  // ------------------------------------------------------------- locais
  @Get('locais')
  locais() {
    return this.db.query(
      `select l.id, l.parent_id, l.tipo, l.nome, l.codigo, l.observacoes, l.version,
              (select count(*)::int from public.mapa_rede_elementos e
                where e.local_id = l.id and e.situacao <> 'desativado') as elementos
         from public.mapa_rede_locais l order by l.nome`,
    );
  }

  @Post('locais')
  @Papeis('admin', 'interno')
  async criarLocal(@Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(novoLocal, body);
    return this.db.tx(async (c) => {
      const { rows } = await c.query(
        `insert into public.mapa_rede_locais (parent_id, tipo, nome, codigo, observacoes, created_by)
         values ($1, $2, $3, $4, $5, $6) returning *`,
        [d.parent_id ?? null, d.tipo, d.nome, d.codigo, d.observacoes, u.id],
      );
      await auditar(c, u.id, 'criar', 'local', rows[0].id, d);
      return rows[0];
    });
  }

  @Patch('locais/:id')
  @Papeis('admin', 'interno')
  async editarLocal(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const { version, ...d } = validar(editarLocal, body);
    return this.db.tx(async (c) => {
      const r = await atualizarComVersao(c, 'locais', parametroUuid(id), version, d);
      await auditar(c, u.id, 'editar', 'local', r.id, d);
      return r;
    });
  }

  @Delete('locais/:id')
  @Papeis('admin', 'interno')
  async removerLocal(@Param('id') id: string, @UsuarioAtual() u: Usuario) {
    return this.db.tx(async (c) => {
      const l = await buscarOu404(c, 'locais', parametroUuid(id), true);
      await c.query(`delete from public.mapa_rede_locais where id = $1`, [l.id]);
      await auditar(c, u.id, 'remover', 'local', l.id, { codigo: l.codigo, nome: l.nome });
      return { ok: true };
    });
  }

  // ---------------------------------------------------------- elementos
  @Get('elementos')
  elementos(
    @Query('local_id') localId?: string,
    @Query('parent_id') parentId?: string,
    @Query('tipo') tipo?: string,
    @Query('q') q?: string,
    @Query('situacao') situacao?: string,
  ) {
    const filtros: string[] = [];
    const params: unknown[] = [];
    const add = (sql: string, v: unknown) => {
      params.push(v);
      filtros.push(sql.replace('?', `$${params.length}`));
    };
    if (localId) add('e.local_id = ?', parametroUuid(localId));
    if (parentId === 'raiz') filtros.push('e.parent_id is null');
    else if (parentId) add('e.parent_id = ?', parametroUuid(parentId));
    if (tipo && (TIPOS_ELEMENTO as readonly string[]).includes(tipo)) add('e.tipo = ?', tipo);
    if (situacao) add('e.situacao::text = ?', situacao);
    else filtros.push(`e.situacao <> 'desativado'`);
    if (q) {
      params.push(`%${q.trim()}%`);
      filtros.push(`(e.codigo ilike $${params.length} or e.nome ilike $${params.length})`);
    }
    return this.db.query(
      `select e.id, e.local_id, e.parent_id, e.tipo, e.codigo, e.nome, e.situacao, e.posicao_u, e.version,
              (select count(*)::int from public.mapa_rede_portas p where p.elemento_id = e.id) as portas,
              (select count(*)::int from public.mapa_rede_portas p
                where p.elemento_id = e.id
                  and exists (select 1 from public.mapa_rede_ligacao_pontas lp
                               where lp.porta_id = p.id and lp.categoria = 'externa')) as portas_em_uso
         from public.mapa_rede_elementos e
        ${filtros.length ? 'where ' + filtros.join(' and ') : ''}
        order by e.posicao_u desc nulls last, e.codigo
        limit 500`,
      params,
    );
  }

  @Get('elementos/:id')
  async elemento(@Param('id') id: string) {
    return this.detalhe(parametroUuid(id));
  }

  @Get('qr/:token')
  async porQr(@Param('token') token: string) {
    const t = token.trim().toLowerCase();
    if (!/^[a-f0-9]{32}$/.test(t)) throw new NotFoundException({ mensagem: 'Este QR não pertence ao Mapa de Rede.' });
    const r = await this.db.um(`select id from public.mapa_rede_elementos where qr_token = $1`, [t]);
    if (!r) throw new NotFoundException({ mensagem: 'Etiqueta não cadastrada. Verifique se o item foi removido.' });
    return this.detalhe(r.id);
  }

  private async detalhe(id: string) {
    const e = await this.db.um(`${SQL_ELEMENTO} where e.id = $1`, [id]);
    if (!e) throw new NotFoundException({ mensagem: 'Elemento não encontrado.' });
    const [portas, filhos] = await Promise.all([
      this.db.query(SQL_PORTAS, [id]),
      this.db.query(
        `select id, tipo, codigo, nome, situacao, posicao_u from public.mapa_rede_elementos
          where parent_id = $1 and situacao <> 'desativado' order by posicao_u desc nulls last, codigo`,
        [id],
      ),
    ]);
    return { ...e, portas, filhos };
  }

  @Post('elementos')
  @Papeis('admin', 'interno', 'instalador')
  async criarElemento(@Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(novoElemento, body);
    const id = await this.db.tx(async (c) => {
      const situacao = await situacaoParaNovo(c, u, d.ordem_servico_id, d.situacao);
      const { rows } = await c.query(
        `insert into public.mapa_rede_elementos
           (local_id, parent_id, tipo, codigo, nome, fabricante, modelo, posicao_u, observacoes,
            ordem_servico_id, situacao, created_by, updated_by)
         values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $12) returning id`,
        [d.local_id, d.parent_id ?? null, d.tipo, d.codigo, d.nome, d.fabricante, d.modelo, d.posicao_u ?? null,
         d.observacoes, d.ordem_servico_id ?? null, situacao, u.id],
      );
      const novo = rows[0].id as string;
      if (d.portas) await this.criarPortas(c, novo, d.portas, situacao, d.ordem_servico_id ?? null, u.id);
      await auditar(c, u.id, 'criar', 'elemento', novo, { ...d, situacao });
      return novo;
    });
    return this.detalhe(id);
  }

  private async criarPortas(
    c: any,
    elementoId: string,
    p: z.infer<typeof portasLote>,
    situacao: string,
    osId: string | null,
    userId: string,
  ) {
    const lados = p.com_traseira ? ['frente', 'traseira'] : ['unico'];
    await c.query(
      `insert into public.mapa_rede_portas (elemento_id, lado, numero, meio, conector)
       select $1, lado, n, $3::public.mapa_rede_meio, case when lado = 'traseira' then $5 else $4 end
         from generate_series($6::int, $6::int + $2::int - 1) n cross join unnest($7::text[]) lado`,
      [elementoId, p.quantidade, p.meio, p.conector ?? null, p.conector_traseira ?? null, p.inicio, lados],
    );
    if (p.com_traseira) {
      await c.query(
        `insert into public.mapa_rede_ligacoes (tipo, porta_a_id, porta_b_id, situacao, ordem_servico_id, created_by, updated_by)
         select 'passagem_interna', f.id, t.id, $2::public.mapa_rede_situacao, $3, $4, $4
           from public.mapa_rede_portas f
           join public.mapa_rede_portas t on t.elemento_id = f.elemento_id and t.numero = f.numero and t.lado = 'traseira'
          where f.elemento_id = $1 and f.lado = 'frente'
            and not exists (select 1 from public.mapa_rede_ligacao_pontas lp where lp.porta_id = f.id and lp.categoria = 'interna')`,
        [elementoId, situacao, osId, userId],
      );
    }
  }

  @Post('elementos/:id/portas')
  @Papeis('admin', 'interno', 'instalador')
  async adicionarPortas(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(portasLote, body);
    await this.db.tx(async (c) => {
      const e = await buscarOu404(c, 'elementos', parametroUuid(id), true);
      await checarAlteracao(c, u, e);
      await this.criarPortas(c, e.id, d, e.situacao, e.ordem_servico_id, u.id);
      await auditar(c, u.id, 'adicionar_portas', 'elemento', e.id, d);
    });
    return this.detalhe(parametroUuid(id));
  }

  @Patch('elementos/:id')
  @Papeis('admin', 'interno', 'instalador')
  async editarElemento(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const { version, ...d } = validar(editarElemento, body);
    await this.db.tx(async (c) => {
      const e = await buscarOu404(c, 'elementos', parametroUuid(id), true);
      await checarAlteracao(c, u, e);
      await atualizarComVersao(c, 'elementos', e.id, version, { ...d, updated_by: u.id });
      await auditar(c, u.id, 'editar', 'elemento', e.id, d);
    });
    return this.detalhe(parametroUuid(id));
  }

  @Delete('elementos/:id')
  @Papeis('admin', 'interno', 'instalador')
  async removerElemento(@Param('id') id: string, @UsuarioAtual() u: Usuario) {
    return this.db.tx(async (c) => {
      const e = await buscarOu404(c, 'elementos', parametroUuid(id), true);
      await checarAlteracao(c, u, e);
      const { rows: [uso] } = await c.query(
        `select count(*) filter (where l.situacao <> 'desativado')::int as ativas,
                count(*)::int as todas
           from public.mapa_rede_ligacoes l
           join public.mapa_rede_portas p on p.id in (l.porta_a_id, l.porta_b_id)
          where p.elemento_id = $1 and l.tipo in ('patch_cord', 'cabo')`,
        [e.id],
      );
      if (uso.ativas > 0) {
        throw new ConflictException({
          mensagem: `Este elemento ainda tem ${uso.ativas} ligação(ões) em uso. Desconecte antes de remover.`,
          codigo: 'em_uso',
        });
      }
      const { rows: [filho] } = await c.query(
        `select count(*)::int as n from public.mapa_rede_elementos where parent_id = $1 and situacao <> 'desativado'`,
        [e.id],
      );
      if (filho.n > 0) {
        throw new ConflictException({ mensagem: 'Remova antes os itens instalados dentro deste elemento.', codigo: 'em_uso' });
      }
      if (uso.todas > 0) {
        // Há histórico de ligações desativadas: preserva o registro e só desativa o elemento.
        await c.query(`update public.mapa_rede_elementos set situacao = 'desativado', updated_by = $2 where id = $1`, [e.id, u.id]);
        await auditar(c, u.id, 'desativar', 'elemento', e.id, { codigo: e.codigo, nome: e.nome, tipo: e.tipo });
        return { ok: true, desativado: true };
      }
      // Passagens internas do próprio elemento saem junto.
      await c.query(
        `delete from public.mapa_rede_ligacoes l using public.mapa_rede_portas p
          where p.elemento_id = $1 and l.porta_a_id = p.id and l.tipo in ('passagem_interna', 'fusao')`,
        [e.id],
      );
      await c.query(`delete from public.mapa_rede_elementos where id = $1`, [e.id]);
      await auditar(c, u.id, 'remover', 'elemento', e.id, { codigo: e.codigo, nome: e.nome, tipo: e.tipo });
      return { ok: true };
    });
  }

  // ------------------------------------------------------------- portas
  @Get('portas/:id')
  async porta(@Param('id') id: string) {
    const pid = parametroUuid(id);
    const p = await this.rastreio.porta(pid);
    const extra = await this.db.um(`select version, observacoes from public.mapa_rede_portas where id = $1`, [pid]);
    return { ...p, ...extra };
  }

  @Patch('portas/:id')
  @Papeis('admin', 'interno', 'instalador')
  async editarPorta(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const { version, ...d } = validar(editarPorta, body);
    return this.db.tx(async (c) => {
      const p = await buscarOu404(c, 'portas', parametroUuid(id), true);
      const e = await buscarOu404(c, 'elementos', p.elemento_id);
      await checarAlteracao(c, u, e);
      const r = await atualizarComVersao(c, 'portas', p.id, version, d);
      await auditar(c, u.id, 'editar', 'porta', p.id, d);
      return r;
    });
  }

  @Get('portas/:id/rastreio')
  rastrear(@Param('id') id: string, @Query('onda') onda?: string) {
    return this.rastreio.rastrear(parametroUuid(id), onda ? Number(onda) : undefined);
  }

  @Get('portas/:id/impacto')
  impactoPorta(@Param('id') id: string) {
    return this.rastreio.impactoPorta(parametroUuid(id));
  }

  @Get('elementos/:id/impacto')
  impactoElemento(@Param('id') id: string) {
    return this.rastreio.impactoElemento(parametroUuid(id));
  }

  // -------------------------------------------------- busca e histórico
  @Get('busca')
  async busca(@Query('q') q = '') {
    const termo = q.trim();
    if (termo.length < 2) return { elementos: [], locais: [], cabos: [] };
    const like = `%${termo}%`;
    const [elementos, locais, cabos] = await Promise.all([
      this.db.query(
        `select id, tipo, codigo, nome, situacao from public.mapa_rede_elementos
          where codigo ilike $1 or nome ilike $1 order by codigo limit 30`, [like]),
      this.db.query(
        `select id, tipo, codigo, nome from public.mapa_rede_locais
          where codigo ilike $1 or nome ilike $1 order by nome limit 15`, [like]),
      this.db.query(
        `select id, codigo, meio, uso, situacao from public.mapa_rede_cabos
          where codigo ilike $1 order by codigo limit 15`, [like]),
    ]);
    return { elementos, locais, cabos };
  }

  @Get('historico')
  historico(@Query('entidade') entidade: string, @Query('id') id: string) {
    return this.db.query(
      `select a.id, a.acao, a.entidade, a.entidade_id, a.dados, a.created_at,
              u.nome as autor_nome, u.empresa as autor_empresa
         from public.mapa_rede_audit_logs a
         left join public.mapa_rede_authorized_users u on u.id = a.actor_id
        where a.entidade = $1 and a.entidade_id = $2
        order by a.created_at desc limit 100`,
      [String(entidade || ''), parametroUuid(id)],
    );
  }
}
