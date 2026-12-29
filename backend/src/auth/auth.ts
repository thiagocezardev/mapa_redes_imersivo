import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Inject,
  Injectable,
  SetMetadata,
  UnauthorizedException,
  createParamDecorator,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { createHash } from 'node:crypto';
import { createRemoteJWKSet, jwtVerify } from 'jose';
import { ENV, Env } from '../config/env';
import { DbService } from '../db/db.service';

export type Papel = 'admin' | 'interno' | 'instalador' | 'leitor';

export interface Usuario {
  id: string;
  email: string;
  nome: string;
  papel: Papel;
  empresa: string | null;
}

const PUBLICO = 'mapa_rede_publico';
const PAPEIS = 'mapa_rede_papeis';
export const Publico = () => SetMetadata(PUBLICO, true);
// Papéis aceitos na rota. Sem o decorator, qualquer usuário autorizado (inclusive leitor) entra.
export const Papeis = (...p: Papel[]) => SetMetadata(PAPEIS, p);
export const UsuarioAtual = createParamDecorator((_: unknown, ctx: ExecutionContext): Usuario => {
  return ctx.switchToHttp().getRequest().usuario;
});

export const podeEditarRede = (u: Usuario) => u.papel === 'admin' || u.papel === 'interno';

interface Identidade {
  authId: string;
  email: string;
}

@Injectable()
export class AuthGuard implements CanActivate {
  private readonly jwks?: ReturnType<typeof createRemoteJWKSet>;
  private readonly cache = new Map<string, { id: Identidade; ate: number }>();

  constructor(
    private readonly reflector: Reflector,
    private readonly db: DbService,
    @Inject(ENV) private readonly env: Env,
  ) {
    if (!env.authModoTeste) {
      this.jwks = createRemoteJWKSet(new URL(`${env.supabaseUrl}/auth/v1/.well-known/jwks.json`));
    }
  }

  async canActivate(ctx: ExecutionContext): Promise<boolean> {
    const alvo = [ctx.getHandler(), ctx.getClass()];
    if (this.reflector.getAllAndOverride<boolean>(PUBLICO, alvo)) return true;

    const req = ctx.switchToHttp().getRequest();
    const cab: string = req.headers['authorization'] || '';
    const token = cab.startsWith('Bearer ') ? cab.slice(7).trim() : '';
    if (!token) throw new UnauthorizedException({ mensagem: 'Faça login para continuar.' });

    const ident = await this.identificar(token);
    const usuario = await this.autorizar(ident);

    const exigidos = this.reflector.getAllAndOverride<Papel[]>(PAPEIS, alvo);
    if (exigidos && !exigidos.includes(usuario.papel)) {
      throw new ForbiddenException({ mensagem: 'Seu perfil não tem permissão para esta ação.' });
    }
    req.usuario = usuario;
    return true;
  }

  private async identificar(token: string): Promise<Identidade> {
    if (this.env.authModoTeste) {
      // Só em testes locais (validado em carregarEnv): token "teste:<email>".
      const m = /^teste:(.+@.+)$/.exec(token);
      if (!m) throw new UnauthorizedException({ mensagem: 'Sessão inválida.' });
      return { authId: createHash('md5').update(m[1]).digest('hex').replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5'), email: m[1] };
    }

    const chave = createHash('sha256').update(token).digest('hex');
    const agora = Date.now();
    const emCache = this.cache.get(chave);
    if (emCache && emCache.ate > agora) return emCache.id;

    try {
      const { payload, protectedHeader } = await jwtVerify(token, this.jwks!, {
        issuer: `${this.env.supabaseUrl}/auth/v1`,
        audience: 'authenticated',
        algorithms: ['ES256', 'RS256', 'EdDSA'],
      });
      if (protectedHeader.alg === 'none' || payload.role !== 'authenticated' || payload.is_anonymous === true) {
        throw new Error('papel');
      }
    } catch {
      throw new UnauthorizedException({ mensagem: 'Sessão expirada. Faça login de novo.' });
    }

    // Confirma a sessão no Auth com o token do próprio usuário e a chave anon:
    // pega e-mail verdadeiro, confirmação, logout e bloqueio.
    const r = await fetch(`${this.env.supabaseUrl}/auth/v1/user`, {
      headers: { apikey: this.env.supabaseAnonKey, authorization: `Bearer ${token}` },
    });
    if (!r.ok) throw new UnauthorizedException({ mensagem: 'Sessão expirada. Faça login de novo.' });
    const u = (await r.json()) as { id: string; email?: string; email_confirmed_at?: string | null };
    if (!u.email || !u.email_confirmed_at) {
      throw new UnauthorizedException({ mensagem: 'Confirme seu e-mail antes de entrar.' });
    }
    const id = { authId: u.id, email: u.email.toLowerCase() };
    this.cache.set(chave, { id, ate: agora + 30_000 });
    if (this.cache.size > 2000) {
      for (const [k, v] of this.cache) if (v.ate <= agora) this.cache.delete(k);
    }
    return id;
  }

  // Sem cache: revogar acesso (is_active = false) vale na próxima requisição.
  private async autorizar(ident: Identidade): Promise<Usuario> {
    const dominio = ident.email.split('@')[1];
    if (this.env.dominiosPermitidos.length && !this.env.dominiosPermitidos.includes(dominio)) {
      throw new ForbiddenException({ mensagem: 'Seu e-mail não está liberado para este sistema.' });
    }
    let u = await this.db.um<Usuario & { is_active: boolean; auth_user_id: string | null }>(
      `select id, email, nome, papel, empresa, is_active, auth_user_id
         from public.mapa_rede_authorized_users where auth_user_id = $1`,
      [ident.authId],
    );
    if (!u) {
      // Vincula só se o admin já cadastrou o e-mail. Nunca cria cadastro no primeiro login.
      u = await this.db.um(
        `update public.mapa_rede_authorized_users set auth_user_id = $1
          where email = $2 and auth_user_id is null
          returning id, email, nome, papel, empresa, is_active, auth_user_id`,
        [ident.authId, ident.email],
      );
    }
    if (!u || !u.is_active) {
      throw new ForbiddenException({ mensagem: 'Seu acesso ainda não foi liberado. Fale com a equipe de TI.' });
    }
    if (u.email !== ident.email) {
      throw new ForbiddenException({ mensagem: 'O e-mail da sua conta mudou. Fale com a equipe de TI.' });
    }
    return { id: u.id, email: u.email, nome: u.nome, papel: u.papel, empresa: u.empresa };
  }
}
