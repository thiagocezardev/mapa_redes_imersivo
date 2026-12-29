import { NotFoundException } from '@nestjs/common';
import { z } from 'zod';
import { conflitoVersao } from '../common/erros';
import { Executor } from '../db/db.service';

export const uuid = z.string().uuid({ message: 'identificador inválido' });
export const versao = z.number().int().positive();
export const codigo = (max = 64) =>
  z
    .string()
    .trim()
    .transform((s) => s.toUpperCase().replace(/\s+/g, '-'))
    .pipe(z.string().regex(new RegExp(`^[A-Z0-9][A-Z0-9._/-]{0,${max - 1}}$`), 'use letras, números, ponto, hífen ou barra'));
export const textoOpc = (max = 2000) =>
  z.string().trim().max(max).nullish().transform((v) => (v ? v : null));
export const nome = z.string().trim().min(1, 'obrigatório').max(160);

export function parametroUuid(id: string) {
  const r = uuid.safeParse(id);
  if (!r.success) throw new NotFoundException({ mensagem: 'Item não encontrado.' });
  return r.data;
}

// UPDATE com controle de concorrência otimista. As chaves vêm sempre de um schema zod
// (lista fechada), nunca direto do corpo da requisição.
export async function atualizarComVersao(
  c: Executor,
  tabela: string,
  id: string,
  version: number,
  campos: Record<string, unknown>,
) {
  const chaves = Object.keys(campos).filter((k) => campos[k] !== undefined);
  const sets = chaves.map((k, i) => `${k} = $${i + 3}`);
  if (!sets.length) sets.push('version = version'); // força o bump mesmo sem mudança
  const { rows } = await c.query(
    `update public.mapa_rede_${tabela} set ${sets.join(', ')} where id = $1 and version = $2 returning *`,
    [id, version, ...chaves.map((k) => campos[k])],
  );
  if (rows[0]) return rows[0];
  const { rows: existe } = await c.query(`select 1 from public.mapa_rede_${tabela} where id = $1`, [id]);
  if (!existe[0]) throw new NotFoundException({ mensagem: 'Item não encontrado.' });
  conflitoVersao();
}

export async function buscarOu404<T = any>(c: Executor, tabela: string, id: string, forUpdate = false): Promise<T> {
  const { rows } = await c.query(
    `select * from public.mapa_rede_${tabela} where id = $1 ${forUpdate ? 'for update' : ''}`,
    [id],
  );
  if (!rows[0]) throw new NotFoundException({ mensagem: 'Item não encontrado.' });
  return rows[0];
}
