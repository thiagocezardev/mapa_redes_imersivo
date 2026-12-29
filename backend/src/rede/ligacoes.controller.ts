import { Body, Controller, Get, NotFoundException, Param, Patch, Post, Query } from '@nestjs/common';
import { z } from 'zod';
import { Papeis, Usuario, UsuarioAtual } from '../auth/auth';
import { auditar } from '../common/auditoria';
import { validar } from '../common/erros';
import { DbService } from '../db/db.service';
import { checarAlteracao, situacaoParaNovo } from './permissoes';
import { atualizarComVersao, buscarOu404, codigo, parametroUuid, textoOpc, uuid, versao } from './sql';

const comprimento = z.number().min(0).max(100_000).nullish();

const novaLigacao = z.object({
  tipo: z.enum(['patch_cord', 'cabo', 'fusao', 'passagem_interna']),
  porta_a_id: uuid,
  porta_b_id: uuid,
  comprimento_m: comprimento,
  cabo_id: uuid.nullish(),
  fibra_numero: z.number().int().min(1).max(864).nullish(),
  observacoes: textoOpc(),
  ordem_servico_id: uuid.nullish(),
  situacao: z.enum(['planejado', 'ativo']).optional(),
});
const editarLigacao = z.object({
  version: versao,
  comprimento_m: comprimento,
  perda_medida_db: z.number().min(0).max(99).nullish(),
  fibra_numero: z.number().int().min(1).max(864).nullish(),
  observacoes: textoOpc(),
});
const desativar = z.object({ version: versao, motivo: z.string().trim().min(3, 'informe o motivo').max(500) });

const novoCabo = z.object({
  codigo: codigo(64),
  meio: z.enum(['cobre', 'fibra_sm', 'fibra_mm']),
  uso: z.enum(['horizontal', 'backbone', 'externo']).default('horizontal'),
  num_fibras: z.number().int().min(1).max(864).nullish(),
  comprimento_m: comprimento,
  fabricante: textoOpc(120),
  observacoes: textoOpc(),
  ordem_servico_id: uuid.nullish(),
  situacao: z.enum(['planejado', 'ativo']).optional(),
});
const editarCabo = z.object({
  version: versao,
  codigo: codigo(64).optional(),
  uso: z.enum(['horizontal', 'backbone', 'externo']).optional(),
  num_fibras: z.number().int().min(1).max(864).nullish(),
  comprimento_m: comprimento,
  fabricante: textoOpc(120),
  observacoes: textoOpc(),
});

const novaMedicao = z.object({
  porta_origem_id: uuid,
  porta_destino_id: uuid,
  comprimento_onda_nm: z.union([z.literal(850), z.literal(1300), z.literal(1310), z.literal(1490), z.literal(1550), z.literal(1625)]).nullish(),
  perda_db: z.number().min(-10).max(99).nullish(),
  comprimento_m: comprimento,
  resultado: z.enum(['aprovado', 'reprovado', 'informativo']).default('informativo'),
  equipamento: textoOpc(120),
  medido_em: z.string().datetime({ offset: true }).optional(),
  ordem_servico_id: uuid.nullish(),
  observacoes: textoOpc(),
});

@Controller()
export class LigacoesController {
  constructor(private readonly db: DbService) {}

  // ----------------------------------------------------------- ligações
  @Get('ligacoes/:id')
  async ligacao(@Param('id') id: string) {
    const l = await this.db.um(`select * from public.mapa_rede_ligacoes where id = $1`, [parametroUuid(id)]);
    if (!l) throw new NotFoundException({ mensagem: 'Ligação não encontrada.' });
    return l;
  }

  @Post('ligacoes')
  @Papeis('admin', 'interno', 'instalador')
  async criarLigacao(@Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(novaLigacao, body);
    return this.db.tx(async (c) => {
      const situacao = await situacaoParaNovo(c, u, d.ordem_servico_id, d.situacao);
      // O comprimento do cabo vale para a ligação quando ela não informa o seu.
      let comp = d.comprimento_m ?? null;
      if (d.cabo_id && comp == null) {
        const cabo = await buscarOu404(c, 'cabos', d.cabo_id);
        comp = cabo.comprimento_m == null ? null : Number(cabo.comprimento_m);
      }
      const { rows } = await c.query(
        `insert into public.mapa_rede_ligacoes
           (tipo, porta_a_id, porta_b_id, comprimento_m, cabo_id, fibra_numero, observacoes,
            ordem_servico_id, situacao, created_by, updated_by)
         values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $10) returning *`,
        [d.tipo, d.porta_a_id, d.porta_b_id, comp, d.cabo_id ?? null, d.fibra_numero ?? null, d.observacoes,
         d.ordem_servico_id ?? null, situacao, u.id],
      );
      await auditar(c, u.id, 'conectar', 'ligacao', rows[0].id, { ...d, situacao });
      await this.auditarPortas(c, u.id, 'conectar', rows[0]);
      return rows[0];
    });
  }

  @Patch('ligacoes/:id')
  @Papeis('admin', 'interno', 'instalador')
  async editarLigacao(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const { version, ...d } = validar(editarLigacao, body);
    return this.db.tx(async (c) => {
      const l = await buscarOu404(c, 'ligacoes', parametroUuid(id), true);
      await checarAlteracao(c, u, l);
      const r = await atualizarComVersao(c, 'ligacoes', l.id, version, { ...d, updated_by: u.id });
      await auditar(c, u.id, 'editar', 'ligacao', l.id, d);
      return r;
    });
  }

  @Post('ligacoes/:id/desativar')
  @Papeis('admin', 'interno', 'instalador')
  async desativarLigacao(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(desativar, body);
    return this.db.tx(async (c) => {
      const l = await buscarOu404(c, 'ligacoes', parametroUuid(id), true);
      await checarAlteracao(c, u, l);
      const r = await atualizarComVersao(c, 'ligacoes', l.id, d.version, { situacao: 'desativado', updated_by: u.id });
      await auditar(c, u.id, 'desconectar', 'ligacao', l.id, { motivo: d.motivo });
      await this.auditarPortas(c, u.id, 'desconectar', l, d.motivo);
      return r;
    });
  }

  // Registra o evento também no histórico dos dois elementos, para quem abre o item pelo QR.
  private async auditarPortas(c: any, userId: string, acao: string, l: any, motivo?: string) {
    const { rows } = await c.query(
      `select p.id, p.numero, p.lado, e.id as elemento_id, e.codigo
         from public.mapa_rede_portas p join public.mapa_rede_elementos e on e.id = p.elemento_id
        where p.id in ($1, $2)`,
      [l.porta_a_id, l.porta_b_id],
    );
    for (const p of rows) {
      const outra = rows.find((x: any) => x.id !== p.id);
      await auditar(c, userId, acao, 'elemento', p.elemento_id, {
        ligacao_id: l.id,
        tipo: l.tipo,
        porta: `${p.lado === 'unico' ? '' : p.lado + ' '}${p.numero}`,
        com: outra ? `${outra.codigo} ${outra.lado === 'unico' ? '' : outra.lado + ' '}${outra.numero}` : null,
        motivo,
      });
    }
  }

  // -------------------------------------------------------------- cabos
  @Get('cabos')
  cabos(@Query('q') q?: string) {
    return this.db.query(
      `select c.*, (select count(*)::int from public.mapa_rede_ligacoes l
                     where l.cabo_id = c.id and l.situacao <> 'desativado') as fibras_em_uso
         from public.mapa_rede_cabos c
        where ($1::text is null or c.codigo ilike '%' || $1 || '%')
        order by c.codigo limit 300`,
      [q?.trim() || null],
    );
  }

  @Get('cabos/:id')
  async cabo(@Param('id') id: string) {
    const cid = parametroUuid(id);
    const cabo = await this.db.um(`select * from public.mapa_rede_cabos where id = $1`, [cid]);
    if (!cabo) throw new NotFoundException({ mensagem: 'Cabo não encontrado.' });
    const fibras = await this.db.query(
      `select l.id, l.fibra_numero, l.situacao, l.comprimento_m, l.perda_medida_db, l.version,
              json_build_object('id', pa.id, 'numero', pa.numero, 'lado', pa.lado, 'elemento_codigo', ea.codigo) as ponta_a,
              json_build_object('id', pb.id, 'numero', pb.numero, 'lado', pb.lado, 'elemento_codigo', eb.codigo) as ponta_b
         from public.mapa_rede_ligacoes l
         join public.mapa_rede_portas pa on pa.id = l.porta_a_id
         join public.mapa_rede_elementos ea on ea.id = pa.elemento_id
         join public.mapa_rede_portas pb on pb.id = l.porta_b_id
         join public.mapa_rede_elementos eb on eb.id = pb.elemento_id
        where l.cabo_id = $1
        order by l.fibra_numero nulls last`,
      [cid],
    );
    return { ...cabo, fibras };
  }

  @Post('cabos')
  @Papeis('admin', 'interno', 'instalador')
  async criarCabo(@Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(novoCabo, body);
    return this.db.tx(async (c) => {
      const situacao = await situacaoParaNovo(c, u, d.ordem_servico_id, d.situacao);
      const { rows } = await c.query(
        `insert into public.mapa_rede_cabos
           (codigo, meio, uso, num_fibras, comprimento_m, fabricante, observacoes, ordem_servico_id, situacao, created_by)
         values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10) returning *`,
        [d.codigo, d.meio, d.uso, d.num_fibras ?? null, d.comprimento_m ?? null, d.fabricante, d.observacoes,
         d.ordem_servico_id ?? null, situacao, u.id],
      );
      await auditar(c, u.id, 'criar', 'cabo', rows[0].id, { ...d, situacao });
      return rows[0];
    });
  }

  @Patch('cabos/:id')
  @Papeis('admin', 'interno', 'instalador')
  async editarCabo(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const { version, ...d } = validar(editarCabo, body);
    return this.db.tx(async (c) => {
      const cabo = await buscarOu404(c, 'cabos', parametroUuid(id), true);
      await checarAlteracao(c, u, cabo);
      const r = await atualizarComVersao(c, 'cabos', cabo.id, version, d);
      await auditar(c, u.id, 'editar', 'cabo', cabo.id, d);
      return r;
    });
  }

  // ----------------------------------------------------------- medições
  @Post('medicoes')
  @Papeis('admin', 'interno', 'instalador')
  async criarMedicao(@Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(novaMedicao, body);
    return this.db.tx(async (c) => {
      const { rows } = await c.query(
        `insert into public.mapa_rede_medicoes
           (porta_origem_id, porta_destino_id, comprimento_onda_nm, perda_db, comprimento_m, resultado,
            equipamento, medido_em, medido_por, ordem_servico_id, observacoes)
         values ($1, $2, $3, $4, $5, $6, $7, coalesce($8::timestamptz, now()), $9, $10, $11) returning *`,
        [d.porta_origem_id, d.porta_destino_id, d.comprimento_onda_nm ?? null, d.perda_db ?? null,
         d.comprimento_m ?? null, d.resultado, d.equipamento, d.medido_em ?? null, u.id, d.ordem_servico_id ?? null,
         d.observacoes],
      );
      await auditar(c, u.id, 'medir', 'medicao', rows[0].id, d);
      return rows[0];
    });
  }

  @Get('portas/:id/medicoes')
  medicoes(@Param('id') id: string) {
    return this.db.query(
      `select m.*, u.nome as medido_por_nome
         from public.mapa_rede_medicoes m
         left join public.mapa_rede_authorized_users u on u.id = m.medido_por
        where m.porta_origem_id = $1 or m.porta_destino_id = $1
        order by m.medido_em desc limit 50`,
      [parametroUuid(id)],
    );
  }
}
