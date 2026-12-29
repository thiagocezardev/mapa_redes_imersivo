import { ForbiddenException, NotFoundException } from '@nestjs/common';
import { Usuario, podeEditarRede } from '../auth/auth';
import { Executor } from '../db/db.service';

export type Situacao = 'planejado' | 'pendente_validacao' | 'ativo' | 'desativado';

const OS_ABERTAS = ['aberta', 'em_execucao'];

async function osDoInstalador(c: Executor, u: Usuario, osId: string | null | undefined) {
  if (!osId) {
    throw new ForbiddenException({ mensagem: 'Selecione a ordem de serviço em que você está trabalhando.' });
  }
  const { rows } = await c.query(
    `select responsavel_id, status from public.mapa_rede_ordens_servico where id = $1 for share`,
    [osId],
  );
  const os = rows[0];
  if (!os) throw new NotFoundException({ mensagem: 'Ordem de serviço não encontrada.' });
  if (os.responsavel_id !== u.id) {
    throw new ForbiddenException({ mensagem: 'Esta ordem de serviço não está atribuída a você.' });
  }
  if (!OS_ABERTAS.includes(os.status)) {
    throw new ForbiddenException({ mensagem: 'Esta ordem de serviço não está mais aberta para alterações.' });
  }
}

// Decide a situação de um item novo conforme o perfil.
// Equipe interna grava direto como ativo (ou planejado). Instalador grava como
// pendente de validação, sempre dentro de uma OS atribuída a ele.
export async function situacaoParaNovo(
  c: Executor,
  u: Usuario,
  osId: string | null | undefined,
  pedida?: Situacao,
): Promise<Situacao> {
  if (podeEditarRede(u)) {
    if (osId) {
      const { rows } = await c.query(`select 1 from public.mapa_rede_ordens_servico where id = $1`, [osId]);
      if (!rows[0]) throw new NotFoundException({ mensagem: 'Ordem de serviço não encontrada.' });
    }
    return pedida === 'planejado' ? 'planejado' : 'ativo';
  }
  if (u.papel === 'instalador') {
    await osDoInstalador(c, u, osId);
    return 'pendente_validacao';
  }
  throw new ForbiddenException({ mensagem: 'Seu perfil é somente leitura.' });
}

// Alterar ou remover um item existente.
export async function checarAlteracao(
  c: Executor,
  u: Usuario,
  item: { situacao: Situacao; ordem_servico_id: string | null },
) {
  if (podeEditarRede(u)) return;
  if (u.papel === 'instalador') {
    if (item.situacao !== 'pendente_validacao') {
      throw new ForbiddenException({
        mensagem: 'Este item já foi validado. Peça a alteração à equipe interna pela ordem de serviço.',
      });
    }
    await osDoInstalador(c, u, item.ordem_servico_id);
    return;
  }
  throw new ForbiddenException({ mensagem: 'Seu perfil é somente leitura.' });
}
