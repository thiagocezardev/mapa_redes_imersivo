import { test } from 'node:test';
import assert from 'node:assert/strict';
import { calcularOrcamento, SegmentoEntrada } from './perdas';

const p = (id: string, conector: string | null = 'LC') => ({ id, conector });
const seg = (tipo: SegmentoEntrada['tipo'], comprimentoM: number | null, a = p('a'), b = p('b'), extra: Partial<SegmentoEntrada> = {}): SegmentoEntrada => ({
  tipo, comprimentoM, perdaMedidaDb: null, usoCabo: null, portaA: a, portaB: b, ...extra,
});

test('backbone monomodo: switch → DIO → cabo 300 m → DIO → switch', () => {
  const r = calcularOrcamento('fibra_sm', [
    seg('patch_cord', 3),
    seg('passagem_interna', null, p('f1'), p('t1')), // 2 conectores (frente e traseira)
    seg('cabo', 300),
    seg('passagem_interna', null, p('t2', null), p('f2')), // traseira com pigtail fundido: 1 conector
    seg('fusao', null),
    seg('patch_cord', 3),
  ], 1310);
  // 306 m × 1,0 dB/km = 0,306; 3 conectores × 0,75 = 2,25; 1 fusão 0,3 → 2,856
  assert.equal(r.comprimentoTotalM, 306);
  assert.equal(r.conectores, 3);
  assert.equal(r.fusoes, 1);
  assert.equal(r.perdaTotalDb, 2.86);
  assert.equal(r.comprimentoOndaNm, 1310);
});

test('perda medida substitui a estimada do trecho', () => {
  const r = calcularOrcamento('fibra_mm', [seg('cabo', 1000, p('a'), p('b'), { perdaMedidaDb: 2 })], 850);
  assert.equal(r.perdaTotalDb, 2);
  assert.equal(r.segmentos[0].origem, 'medida');
  assert.equal(r.segmentos[0].perdaEstimadaDb, 3.5);
});

test('cabo externo usa 0,5 dB/km', () => {
  const r = calcularOrcamento('fibra_sm', [seg('cabo', 2000, p('a'), p('b'), { usoCabo: 'externo' })], 1550);
  assert.equal(r.perdaTotalDb, 1);
});

test('onda incompatível cai para a padrão e avisa', () => {
  const r = calcularOrcamento('fibra_mm', [seg('cabo', 100)], 1310);
  assert.equal(r.comprimentoOndaNm, 850);
  assert.ok(r.avisos.some((a) => a.includes('1310')));
});

test('cobre: avisa acima de 100 m e trechos sem comprimento', () => {
  const r = calcularOrcamento('cobre', [seg('patch_cord', 5), seg('cabo', 98), seg('patch_cord', null)]);
  assert.equal(r.perdaTotalDb, null);
  assert.equal(r.comprimentoTotalM, 103);
  assert.ok(r.avisos.some((a) => a.includes('acima do limite')));
  assert.ok(r.avisos.some((a) => a.includes('90 m')));
  assert.ok(r.avisos.some((a) => a.includes('sem comprimento')));
});
