import { Body, Controller, ForbiddenException, Get, NotFoundException, Param, Patch, Post, Query, UnprocessableEntityException } from '@nestjs/common';
import { z } from 'zod';
import { Papeis, Usuario, UsuarioAtual, podeEditarRede } from '../auth/auth';
import { auditar } from '../common/auditoria';
import { validar } from '../common/erros';
import { DbService } from '../db/db.service';
import { atualizarComVersao, buscarOu404, parametroUuid, textoOpc, uuid, versao } from '../rede/sql';

const novaOs = z.object({
  titulo: z.string().trim().min(1, 'obrigatório').max(200),
  descricao: textoOpc(4000),
  empresa_executora: textoOpc(160),
  responsavel_id: uuid.nullish(),
});
const editarOs = z.object({
  version: versao,
  titulo: z.string().trim().min(1).max(200).optional(),
  descricao: textoOpc(4000),
  empresa_executora: textoOpc(160),
  responsavel_id: uuid.nullish(),
});
const mudarStatus = z.object({
  version: versao,
  status: z.enum(['aberta', 'em_execucao', 'aguardando_validacao', 'cancelada']),
  motivo: textoOpc(500),
});
const comVersao = z.object({ version: versao, motivo: textoOpc(500) });

// Transições que o instalador responsável pode fazer.
const DO_INSTALADOR: Record<string, string[]> = {
  aberta: ['em_execucao'],
  em_execucao: ['aguardando_validacao'],
};

const TABELAS_ITENS = ['elementos', 'cabos', 'ligacoes'] as const;

@Controller('ordens')
export class OrdensController {
  constructor(private readonly db: DbService) {}

  @Get()
  listar(@UsuarioAtual() u: Usuario, @Query('status') status?: string, @Query('minhas') minhas?: string) {
    const params: unknown[] = [];
    const f: string[] = [];
    if (status) {
      params.push(status.split(','));
      f.push(`o.status::text = any($${params.length})`);
    }
    // Instalador só vê as OS atribuídas a ele.
    if (u.papel === 'instalador' || minhas === 'true') {
      params.push(u.id);
      f.push(`o.responsavel_id = $${params.length}`);
    }
    return this.db.query(
      `select o.id, o.numero, o.titulo, o.status, o.empresa_executora, o.created_at, o.updated_at, o.version,
              r.nome as responsavel_nome,
              (select count(*)::int from public.mapa_rede_elementos e where e.ordem_servico_id = o.id and e.situacao = 'pendente_validacao')
            + (select count(*)::int from public.mapa_rede_cabos c where c.ordem_servico_id = o.id and c.situacao = 'pendente_validacao')
            + (select count(*)::int from public.mapa_rede_ligacoes l where l.ordem_servico_id = o.id and l.situacao = 'pendente_validacao'
                 and l.tipo in ('patch_cord', 'cabo', 'fusao')) as pendentes
         from public.mapa_rede_ordens_servico o
         left join public.mapa_rede_authorized_users r on r.id = o.responsavel_id
        ${f.length ? 'where ' + f.join(' and ') : ''}
        order by case o.status when 'aguardando_validacao' then 0 when 'em_execucao' then 1 when 'aberta' then 2 else 3 end,
                 o.numero desc
        limit 200`,
      params,
    );
  }

  @Get(':id')
  async detalhe(@Param('id') id: string, @UsuarioAtual() u: Usuario) {
    const oid = parametroUuid(id);
    const os = await this.db.um(
      `select o.*, r.nome as responsavel_nome, r.empresa as responsavel_empresa,
              c.nome as criado_por_nome, v.nome as validado_por_nome
         from public.mapa_rede_ordens_servico o
         left join public.mapa_rede_authorized_users r on r.id = o.responsavel_id
         left join public.mapa_rede_authorized_users c on c.id = o.criado_por
         left join public.mapa_rede_authorized_users v on v.id = o.validado_por
        where o.id = $1`,
      [oid],
    );
    if (!os) throw new NotFoundException({ mensagem: 'Ordem de serviço não encontrada.' });
    if (u.papel === 'instalador' && os.responsavel_id !== u.id) {
      throw new ForbiddenException({ mensagem: 'Esta ordem de serviço não está atribuída a você.' });
    }
    const [elementos, cabos, ligacoes, historico] = await Promise.all([
      this.db.query(
        `select id, tipo, codigo, nome, situacao, version from public.mapa_rede_elementos
          where ordem_servico_id = $1 order by codigo`, [oid]),
      this.db.query(
        `select id, codigo, meio, uso, situacao, version from public.mapa_rede_cabos
          where ordem_servico_id = $1 order by codigo`, [oid]),
      this.db.query(
        `select l.id, l.tipo, l.situacao, l.comprimento_m, l.version,
                ea.codigo || ' ' || pa.lado || ' ' || pa.numero as ponta_a,
                eb.codigo || ' ' || pb.lado || ' ' || pb.numero as ponta_b,
                pa.id as porta_a_id
           from public.mapa_rede_ligacoes l
           join public.mapa_rede_portas pa on pa.id = l.porta_a_id
           join public.mapa_rede_elementos ea on ea.id = pa.elemento_id
           join public.mapa_rede_portas pb on pb.id = l.porta_b_id
           join public.mapa_rede_elementos eb on eb.id = pb.elemento_id
          where l.ordem_servico_id = $1 and l.tipo <> 'passagem_interna'
          order by l.created_at`, [oid]),
      this.db.query(
        `select a.acao, a.dados, a.created_at, u.nome as autor_nome
           from public.mapa_rede_audit_logs a
           left join public.mapa_rede_authorized_users u on u.id = a.actor_id
          where a.entidade = 'ordem_servico' and a.entidade_id = $1
          order by a.created_at desc limit 50`, [oid]),
    ]);
    return { ...os, itens: { elementos, cabos, ligacoes }, historico };
  }

  @Post()
  @Papeis('admin', 'interno')
  async criar(@Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(novaOs, body);
    return this.db.tx(async (c) => {
      if (d.responsavel_id) await this.checarResponsavel(c, d.responsavel_id);
      const { rows } = await c.query(
        `insert into public.mapa_rede_ordens_servico (titulo, descricao, empresa_executora, responsavel_id, criado_por)
         values ($1, $2, $3, $4, $5) returning *`,
        [d.titulo, d.descricao, d.empresa_executora, d.responsavel_id ?? null, u.id],
      );
      await auditar(c, u.id, 'criar', 'ordem_servico', rows[0].id, d);
      return rows[0];
    });
  }

  @Patch(':id')
  @Papeis('admin', 'interno')
  async editar(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const { version, ...d } = validar(editarOs, body);
    return this.db.tx(async (c) => {
      if (d.responsavel_id) await this.checarResponsavel(c, d.responsavel_id);
      const r = await atualizarComVersao(c, 'ordens_servico', parametroUuid(id), version, d);
      await auditar(c, u.id, 'editar', 'ordem_servico', r.id, d);
      return r;
    });
  }

  @Post(':id/status')
  @Papeis('admin', 'interno', 'instalador')
  async status(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(mudarStatus, body);
    return this.db.tx(async (c) => {
      const os = await buscarOu404(c, 'ordens_servico', parametroUuid(id), true);
      if (['concluida', 'cancelada'].includes(os.status)) {
        throw new UnprocessableEntityException({ mensagem: 'Esta ordem de serviço já foi encerrada.' });
      }
      if (!podeEditarRede(u)) {
        const permitidas = DO_INSTALADOR[os.status] || [];
        if (os.responsavel_id !== u.id || !permitidas.includes(d.status)) {
          throw new ForbiddenException({ mensagem: 'Você não pode mudar a ordem de serviço para este status.' });
        }
      }
      const r = await atualizarComVersao(c, 'ordens_servico', os.id, d.version, { status: d.status });
      if (d.status === 'cancelada') {
        // Itens que nunca foram validados saem de uso e liberam as portas.
        for (const t of TABELAS_ITENS) {
          await c.query(
            `update public.mapa_rede_${t} set situacao = 'desativado'
              where ordem_servico_id = $1 and situacao in ('pendente_validacao', 'planejado')`,
            [os.id],
          );
        }
      }
      await auditar(c, u.id, 'status', 'ordem_servico', os.id, { de: os.status, para: d.status, motivo: d.motivo });
      return r;
    });
  }

  // A equipe interna confere o "como construído" e aceita: tudo que estava pendente vira ativo.
  @Post(':id/validar')
  @Papeis('admin', 'interno')
  async validarOs(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(comVersao, body);
    return this.db.tx(async (c) => {
      const os = await buscarOu404(c, 'ordens_servico', parametroUuid(id), true);
      if (!['em_execucao', 'aguardando_validacao'].includes(os.status)) {
        throw new UnprocessableEntityException({ mensagem: 'Só é possível validar uma OS em execução ou aguardando validação.' });
      }
      const ativados: Record<string, number> = {};
      for (const t of TABELAS_ITENS) {
        const r = await c.query(
          `update public.mapa_rede_${t} set situacao = 'ativo'
            where ordem_servico_id = $1 and situacao = 'pendente_validacao'`,
          [os.id],
        );
        ativados[t] = r.rowCount ?? 0;
      }
      const r = await atualizarComVersao(c, 'ordens_servico', os.id, d.version, {
        status: 'concluida',
        validado_por: u.id,
        validado_em: new Date().toISOString(),
      });
      await auditar(c, u.id, 'validar', 'ordem_servico', os.id, { ativados, observacao: d.motivo });
      return { ...r, ativados };
    });
  }

  @Post(':id/devolver')
  @Papeis('admin', 'interno')
  async devolver(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(comVersao, body);
    if (!d.motivo) throw new UnprocessableEntityException({ mensagem: 'Explique o que precisa ser corrigido.' });
    return this.db.tx(async (c) => {
      const os = await buscarOu404(c, 'ordens_servico', parametroUuid(id), true);
      if (os.status !== 'aguardando_validacao') {
        throw new UnprocessableEntityException({ mensagem: 'Só é possível devolver uma OS aguardando validação.' });
      }
      const r = await atualizarComVersao(c, 'ordens_servico', os.id, d.version, { status: 'em_execucao' });
      await auditar(c, u.id, 'devolver', 'ordem_servico', os.id, { motivo: d.motivo });
      return r;
    });
  }

  private async checarResponsavel(c: any, id: string) {
    const { rows } = await c.query(
      `select papel, is_active from public.mapa_rede_authorized_users where id = $1`,
      [id],
    );
    if (!rows[0] || !rows[0].is_active || rows[0].papel === 'leitor') {
      throw new UnprocessableEntityException({ mensagem: 'O responsável precisa ser um usuário ativo que possa editar a rede.' });
    }
  }
}
