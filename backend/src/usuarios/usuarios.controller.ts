import { Body, Controller, Get, Param, Patch, Post } from '@nestjs/common';
import { z } from 'zod';
import { Papeis, Publico, Usuario, UsuarioAtual } from '../auth/auth';
import { auditar } from '../common/auditoria';
import { validar } from '../common/erros';
import { DbService } from '../db/db.service';
import { atualizarComVersao, parametroUuid, textoOpc, versao } from '../rede/sql';

const papel = z.enum(['admin', 'interno', 'instalador', 'leitor']);
const novo = z.object({
  email: z.string().trim().toLowerCase().email('e-mail inválido'),
  nome: z.string().trim().min(1).max(160),
  papel,
  empresa: textoOpc(160),
});
const editar = z.object({
  version: versao,
  nome: z.string().trim().min(1).max(160).optional(),
  papel: papel.optional(),
  empresa: textoOpc(160),
  is_active: z.boolean().optional(),
});

@Controller()
export class UsuariosController {
  constructor(private readonly db: DbService) {}

  @Get('saude')
  @Publico()
  saude() {
    return { ok: true, servico: 'mapa-rede' };
  }

  @Get('me')
  me(@UsuarioAtual() u: Usuario) {
    return u;
  }

  // A equipe interna também lista, para escolher o responsável de uma OS.
  @Get('usuarios')
  @Papeis('admin', 'interno')
  listar() {
    return this.db.query(
      `select id, email, nome, papel, empresa, is_active, version, (auth_user_id is not null) as ja_entrou, created_at
         from public.mapa_rede_authorized_users order by is_active desc, nome`,
    );
  }

  @Post('usuarios')
  @Papeis('admin')
  async criar(@Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const d = validar(novo, body);
    return this.db.tx(async (c) => {
      const { rows } = await c.query(
        `insert into public.mapa_rede_authorized_users (email, nome, papel, empresa, created_by)
         values ($1, $2, $3, $4, $5) returning id, email, nome, papel, empresa, is_active, version`,
        [d.email, d.nome, d.papel, d.empresa, u.id],
      );
      await auditar(c, u.id, 'criar', 'usuario', rows[0].id, d);
      return rows[0];
    });
  }

  @Patch('usuarios/:id')
  @Papeis('admin')
  async editar(@Param('id') id: string, @Body() body: unknown, @UsuarioAtual() u: Usuario) {
    const { version, ...d } = validar(editar, body);
    return this.db.tx(async (c) => {
      const r = await atualizarComVersao(c, 'authorized_users', parametroUuid(id), version, d);
      await auditar(c, u.id, 'editar', 'usuario', r.id, d);
      const { auth_user_id, ...semAuth } = r;
      return semAuth;
    });
  }
}
