import { Executor } from '../db/db.service';
import { mascarar } from './erros';

export async function auditar(
  c: Executor,
  actorId: string,
  acao: string,
  entidade: string,
  entidadeId: string | null,
  dados: Record<string, unknown> = {},
) {
  await c.query(
    `insert into public.mapa_rede_audit_logs (actor_id, acao, entidade, entidade_id, dados)
     values ($1, $2, $3, $4, $5)`,
    [actorId, acao, entidade, entidadeId, JSON.stringify(mascarar(dados))],
  );
}
