import {
  ArgumentsHost,
  BadRequestException,
  Catch,
  ConflictException,
  ExceptionFilter,
  HttpException,
  Logger,
} from '@nestjs/common';
import { z, ZodTypeAny } from 'zod';

export function validar<S extends ZodTypeAny>(schema: S, dados: unknown): z.output<S> {
  const r = schema.safeParse(dados);
  if (!r.success) {
    const msgs = r.error.issues.map((i) => `${i.path.join('.') || 'corpo'}: ${i.message}`);
    throw new BadRequestException({ mensagem: 'Dados inválidos', detalhes: msgs });
  }
  return r.data;
}

export function conflitoVersao(): never {
  throw new ConflictException({
    mensagem: 'Este item foi alterado por outra pessoa. Recarregue e tente de novo.',
    codigo: 'versao',
  });
}

const MASCARA = /(authorization|password|senha|token|secret|apikey|cookie|service_role)/i;
export function mascarar(obj: unknown): unknown {
  if (!obj || typeof obj !== 'object') return obj;
  if (Array.isArray(obj)) return obj.map(mascarar);
  return Object.fromEntries(
    Object.entries(obj as Record<string, unknown>).map(([k, v]) => [k, MASCARA.test(k) ? '***' : mascarar(v)]),
  );
}

// Traduz erros do Postgres para respostas claras, sem detalhes técnicos.
@Catch()
export class FiltroErros implements ExceptionFilter {
  private readonly log = new Logger('Erro');

  catch(e: any, host: ArgumentsHost) {
    const res = host.switchToHttp().getResponse();
    if (e instanceof HttpException) {
      const corpo = e.getResponse();
      res.status(e.getStatus()).json(typeof corpo === 'string' ? { mensagem: corpo } : normalizar(corpo));
      return;
    }
    const codigo: string | undefined = e?.code;
    const msg: string = e?.message || '';
    switch (codigo) {
      case '23505':
        return res.status(409).json({ mensagem: traduzirUnico(msg, e?.constraint), codigo: 'duplicado' });
      case '23503':
        return res.status(409).json({
          mensagem: 'Este item está em uso por outro registro (por exemplo, uma porta com ligação). Desfaça as ligações antes.',
          codigo: 'em_uso',
        });
      case '23514':
      case 'P0001':
        return res.status(422).json({ mensagem: limpar(msg), codigo: 'regra' });
      case '22P02':
        return res.status(400).json({ mensagem: 'Identificador inválido', codigo: 'formato' });
    }
    this.log.error(limpar(msg), e?.stack);
    res.status(500).json({ mensagem: 'Erro inesperado. Tente novamente em instantes.' });
  }
}

function normalizar(corpo: any) {
  if (corpo && typeof corpo === 'object' && 'mensagem' in corpo) return corpo;
  const m = Array.isArray(corpo?.message) ? corpo.message.join('; ') : corpo?.message || 'Erro';
  return { mensagem: m };
}

function limpar(msg: string) {
  // Mensagens das nossas regras já estão em português; constraints de check viram texto genérico.
  if (/violates check constraint/.test(msg)) return 'Algum campo está fora do formato permitido.';
  return msg;
}

function traduzirUnico(msg: string, constraint?: string) {
  if (/já tem uma ligação/.test(msg)) return msg;
  if (constraint?.includes('codigo')) return 'Já existe um item com este código.';
  if (constraint?.includes('email')) return 'Este e-mail já está cadastrado.';
  if (constraint?.includes('portas_numero')) return 'Já existe uma porta com este número neste elemento.';
  return 'Registro duplicado.';
}
