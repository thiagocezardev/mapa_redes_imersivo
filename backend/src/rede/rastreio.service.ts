import { Injectable, NotFoundException } from '@nestjs/common';
import { DbService } from '../db/db.service';
import { calcularOrcamento, Meio, SegmentoEntrada } from './perdas';

export interface PortaResumo {
  id: string;
  numero: number;
  lado: string;
  rotulo: string | null;
  meio: Meio;
  conector: string | null;
  elemento: { id: string; codigo: string; nome: string; tipo: string; local_id: string };
}

interface LigacaoLinha {
  id: string;
  tipo: SegmentoEntrada['tipo'];
  porta_a_id: string;
  porta_b_id: string;
  comprimento_m: string | null;
  perda_medida_db: string | null;
  situacao: string;
  cabo_id: string | null;
  cabo_codigo: string | null;
  uso_cabo: 'horizontal' | 'backbone' | 'externo' | null;
  fibra_numero: number | null;
}

const MAX_SALTOS = 200;
const temExterna = (segs: { tipo: string }[]) => segs.some((s) => s.tipo === 'cabo' || s.tipo === 'patch_cord');

@Injectable()
export class RastreioService {
  constructor(private readonly db: DbService) {}

  async porta(id: string): Promise<PortaResumo> {
    const r = await this.db.um(
      `select p.id, p.numero, p.lado, p.rotulo, p.meio, p.conector,
              json_build_object('id', e.id, 'codigo', e.codigo, 'nome', e.nome, 'tipo', e.tipo, 'local_id', e.local_id) as elemento
         from public.mapa_rede_portas p
         join public.mapa_rede_elementos e on e.id = p.elemento_id
        where p.id = $1`,
      [id],
    );
    if (!r) throw new NotFoundException({ mensagem: 'Porta não encontrada.' });
    return r;
  }

  private async ligacoes(portaId: string): Promise<LigacaoLinha[]> {
    return this.db.query(
      `select l.id, l.tipo, l.porta_a_id, l.porta_b_id, l.comprimento_m, l.perda_medida_db, l.situacao,
              l.cabo_id, c.codigo as cabo_codigo, c.uso as uso_cabo, l.fibra_numero
         from public.mapa_rede_ligacoes l
         left join public.mapa_rede_cabos c on c.id = l.cabo_id
        where (l.porta_a_id = $1 or l.porta_b_id = $1) and l.situacao <> 'desativado'
        order by case when l.tipo in ('patch_cord', 'cabo') then 0 else 1 end`,
      [portaId],
    );
  }

  // Segue o caminho físico a partir de uma porta, nos dois sentidos.
  async rastrear(portaId: string, onda?: number) {
    const inicio = await this.porta(portaId);
    const visitadas = new Set<string>([inicio.id]);

    const seguir = async (lig: LigacaoLinha) => {
      const passos: { ligacao: LigacaoLinha; porta: PortaResumo }[] = [];
      let atual = inicio.id;
      let l: LigacaoLinha | undefined = lig;
      const usadas = new Set<string>();
      while (l && passos.length < MAX_SALTOS) {
        usadas.add(l.id);
        const outra = l.porta_a_id === atual ? l.porta_b_id : l.porta_a_id;
        if (visitadas.has(outra)) break; // laço físico: não deveria acontecer, mas não trava
        visitadas.add(outra);
        passos.push({ ligacao: l, porta: await this.porta(outra) });
        atual = outra;
        l = (await this.ligacoes(atual)).find((x) => !usadas.has(x.id));
      }
      return passos;
    };

    const ligsInicio = await this.ligacoes(inicio.id);
    const ladoA = ligsInicio[0] ? await seguir(ligsInicio[0]) : [];
    const ladoB = ligsInicio[1] ? await seguir(ligsInicio[1]) : [];

    // Monta a sequência: ponta do lado A ... início ... ponta do lado B
    const portas: PortaResumo[] = [...ladoA.map((p) => p.porta).reverse(), inicio, ...ladoB.map((p) => p.porta)];
    const ligs: LigacaoLinha[] = [...ladoA.map((p) => p.ligacao).reverse(), ...ladoB.map((p) => p.ligacao)];

    const entradas: SegmentoEntrada[] = ligs.map((l, i) => ({
      tipo: l.tipo,
      comprimentoM: l.comprimento_m == null ? null : Number(l.comprimento_m),
      perdaMedidaDb: l.perda_medida_db == null ? null : Number(l.perda_medida_db),
      usoCabo: l.uso_cabo,
      portaA: { id: portas[i].id, conector: portas[i].conector },
      portaB: { id: portas[i + 1].id, conector: portas[i + 1].conector },
    }));
    const orcamento = calcularOrcamento(inicio.meio, entradas, onda);
    if (ligs.some((l) => l.situacao !== 'ativo')) {
      orcamento.avisos.unshift('O caminho tem trechos planejados ou pendentes de validação.');
    }

    return {
      porta_inicial_id: inicio.id,
      portas,
      segmentos: ligs.map((l, i) => ({
        ligacao_id: l.id,
        tipo: l.tipo,
        situacao: l.situacao,
        comprimento_m: l.comprimento_m == null ? null : Number(l.comprimento_m),
        cabo: l.cabo_id ? { id: l.cabo_id, codigo: l.cabo_codigo, fibra: l.fibra_numero } : null,
        ...orcamento.segmentos[i],
      })),
      extremidades: [portas[0], portas[portas.length - 1]],
      orcamento: { ...orcamento, segmentos: undefined },
    };
  }

  // O que é afetado se mexer nesta porta ou elemento: as pontas dos caminhos que passam por ali.
  async impactoElemento(elementoId: string) {
    const portas = await this.db.query<{ id: string }>(
      `select p.id from public.mapa_rede_portas p
        where p.elemento_id = $1
          and exists (select 1 from public.mapa_rede_ligacao_pontas lp where lp.porta_id = p.id)
        order by p.lado, p.numero`,
      [elementoId],
    );
    const vistos = new Set<string>();
    const caminhos = [];
    for (const p of portas) {
      if (vistos.has(p.id)) continue;
      const r = await this.rastrear(p.id);
      r.portas.forEach((x) => vistos.add(x.id));
      if (!temExterna(r.segmentos)) continue; // só a passagem interna do painel: nada a afetar
      caminhos.push({
        de: r.extremidades[0],
        para: r.extremidades[1],
        saltos: r.segmentos.length,
        meio: r.orcamento.meio,
      });
    }
    return { elemento_id: elementoId, total: caminhos.length, caminhos };
  }

  async impactoPorta(portaId: string) {
    const r = await this.rastrear(portaId);
    const afeta = temExterna(r.segmentos);
    return {
      porta_id: portaId,
      total: afeta ? 1 : 0,
      caminhos: afeta
        ? [{ de: r.extremidades[0], para: r.extremidades[1], saltos: r.segmentos.length, meio: r.orcamento.meio }]
        : [],
    };
  }
}
