// Orçamento de perda de um caminho óptico.
// Valores máximos de referência da ANSI/TIA-568 (os mesmos usados por certificadores
// quando não há dado do fabricante). Ajuste em PARAMETROS se a obra tiver especificação própria.

export type Meio = 'cobre' | 'fibra_sm' | 'fibra_mm';
export type TipoLigacao = 'patch_cord' | 'cabo' | 'fusao' | 'passagem_interna';

export const PARAMETROS = {
  atenuacaoDbKm: {
    fibra_mm: { 850: 3.5, 1300: 1.5 } as Record<number, number>,
    fibra_sm_interna: { 1310: 1.0, 1550: 1.0 } as Record<number, number>,
    fibra_sm_externa: { 1310: 0.5, 1550: 0.5 } as Record<number, number>,
  },
  conectorParDb: 0.75,
  fusaoDb: 0.3,
  cobreMaxCanalM: 100,
  cobreMaxEnlacePermanenteM: 90,
};

export const ONDAS: Record<Exclude<Meio, 'cobre'>, number[]> = {
  fibra_mm: [850, 1300],
  fibra_sm: [1310, 1550],
};

export interface PortaCaminho {
  id: string;
  conector: string | null;
}

export interface SegmentoEntrada {
  tipo: TipoLigacao;
  comprimentoM: number | null;
  perdaMedidaDb: number | null;
  usoCabo: 'horizontal' | 'backbone' | 'externo' | null;
  portaA: PortaCaminho; // na ordem do caminho
  portaB: PortaCaminho;
}

export interface SegmentoCalculado {
  perdaEstimadaDb: number | null;
  perdaUsadaDb: number | null;
  origem: 'medida' | 'estimada' | 'sem_dado';
  conectores: number;
}

export interface Orcamento {
  meio: Meio;
  comprimentoOndaNm: number | null;
  comprimentoTotalM: number;
  perdaTotalDb: number | null;
  conectores: number;
  fusoes: number;
  segmentos: SegmentoCalculado[];
  avisos: string[];
}

const arred = (n: number) => Math.round(n * 100) / 100;

export function calcularOrcamento(meio: Meio, segmentos: SegmentoEntrada[], ondaPedida?: number): Orcamento {
  const avisos: string[] = [];
  let comprimento = 0;
  let semComprimento = 0;
  for (const s of segmentos) {
    if (s.tipo === 'cabo' || s.tipo === 'patch_cord') {
      if (s.comprimentoM == null) semComprimento++;
      else comprimento += s.comprimentoM;
    }
  }
  if (semComprimento) avisos.push(`${semComprimento} trecho(s) sem comprimento cadastrado; o total pode estar subestimado.`);

  if (meio === 'cobre') {
    if (comprimento > PARAMETROS.cobreMaxCanalM) {
      avisos.push(`Canal de cobre com ${arred(comprimento)} m: acima do limite de ${PARAMETROS.cobreMaxCanalM} m.`);
    }
    const permanentes = segmentos.filter((s) => s.tipo === 'cabo' && (s.comprimentoM ?? 0) > PARAMETROS.cobreMaxEnlacePermanenteM);
    if (permanentes.length) {
      avisos.push(`Cabo horizontal acima de ${PARAMETROS.cobreMaxEnlacePermanenteM} m (limite do enlace permanente).`);
    }
    return {
      meio,
      comprimentoOndaNm: null,
      comprimentoTotalM: arred(comprimento),
      perdaTotalDb: null,
      conectores: 0,
      fusoes: 0,
      segmentos: segmentos.map(() => ({ perdaEstimadaDb: null, perdaUsadaDb: null, origem: 'sem_dado', conectores: 0 })),
      avisos,
    };
  }

  const ondas = ONDAS[meio];
  const onda = ondaPedida && ondas.includes(ondaPedida) ? ondaPedida : ondas[0];
  if (ondaPedida && !ondas.includes(ondaPedida)) {
    avisos.push(`Comprimento de onda ${ondaPedida} nm não se aplica a ${meio === 'fibra_mm' ? 'multimodo' : 'monomodo'}; usado ${onda} nm.`);
  }

  let total = 0;
  let conectores = 0;
  let fusoes = 0;
  const calc: SegmentoCalculado[] = segmentos.map((s) => {
    let estimada = 0;
    let con = 0;
    if (s.tipo === 'cabo' || s.tipo === 'patch_cord') {
      const tabela =
        meio === 'fibra_mm'
          ? PARAMETROS.atenuacaoDbKm.fibra_mm
          : s.usoCabo === 'externo'
            ? PARAMETROS.atenuacaoDbKm.fibra_sm_externa
            : PARAMETROS.atenuacaoDbKm.fibra_sm_interna;
      estimada = ((s.comprimentoM ?? 0) / 1000) * tabela[onda];
    } else if (s.tipo === 'fusao') {
      estimada = PARAMETROS.fusaoDb;
      fusoes++;
    } else {
      // Passagem interna (painel/DIO): cada lado com conector é um par conectado (adaptador).
      con = (s.portaA.conector ? 1 : 0) + (s.portaB.conector ? 1 : 0);
      estimada = con * PARAMETROS.conectorParDb;
      conectores += con;
    }
    const medida = s.perdaMedidaDb;
    const usada = medida ?? estimada;
    total += usada;
    return {
      perdaEstimadaDb: arred(estimada),
      perdaUsadaDb: arred(usada),
      origem: medida != null ? 'medida' : 'estimada',
      conectores: con,
    };
  });

  return {
    meio,
    comprimentoOndaNm: onda,
    comprimentoTotalM: arred(comprimento),
    perdaTotalDb: arred(total),
    conectores,
    fusoes,
    segmentos: calc,
    avisos,
  };
}
