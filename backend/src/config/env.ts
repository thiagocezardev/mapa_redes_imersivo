import { readFileSync } from 'node:fs';

export interface Env {
  nodeEnv: string;
  port: number;
  databaseUrl: string;
  databaseCa?: string;
  supabaseUrl: string;
  supabaseAnonKey: string;
  dominiosPermitidos: string[];
  authModoTeste: boolean;
  corsOrigens: string[];
}

const PAPEL = 'mapa_rede_api';
const LOCAIS = ['localhost', '127.0.0.1', '::1', ''];

// Valida a configuração na subida. Os erros citam só o NOME das variáveis, nunca os valores.
export function carregarEnv(fonte: NodeJS.ProcessEnv = process.env): Env {
  const erros: string[] = [];
  const nodeEnv = fonte.NODE_ENV || 'development';
  const producao = nodeEnv === 'production';

  const databaseUrl = fonte.DATABASE_URL || '';
  let host = '';
  if (!databaseUrl) erros.push('DATABASE_URL não definida');
  else {
    try {
      const u = new URL(databaseUrl);
      host = u.searchParams.get('host')?.startsWith('/') ? '' : u.hostname;
      const usuario = decodeURIComponent(u.username);
      if (usuario !== PAPEL && !usuario.startsWith(`${PAPEL}.`)) {
        erros.push(`DATABASE_URL deve usar o papel ${PAPEL} (nunca postgres nem service_role)`);
      }
      if (u.searchParams.has('sslmode')) erros.push('DATABASE_URL não pode conter sslmode; use DATABASE_SSL_CA_FILE');
    } catch {
      erros.push('DATABASE_URL inválida');
    }
  }

  let databaseCa: string | undefined;
  if (fonte.DATABASE_SSL_CA_FILE) {
    try {
      databaseCa = readFileSync(fonte.DATABASE_SSL_CA_FILE, 'utf8');
    } catch {
      erros.push('DATABASE_SSL_CA_FILE não pôde ser lido');
    }
  }
  const remoto = !LOCAIS.includes(host);
  if ((remoto || producao) && !databaseCa) erros.push('DATABASE_SSL_CA_FILE é obrigatória para banco remoto ou produção');

  const supabaseUrl = (fonte.SUPABASE_URL || '').replace(/\/+$/, '');
  const supabaseAnonKey = fonte.SUPABASE_ANON_KEY || '';
  const authModoTeste = fonte.AUTH_MODE === 'teste';
  if (authModoTeste && (nodeEnv !== 'test' || remoto)) erros.push('AUTH_MODE=teste só é aceito com NODE_ENV=test e banco local');
  if (!authModoTeste) {
    if (!/^https:\/\//.test(supabaseUrl)) erros.push('SUPABASE_URL deve ser https');
    if (!supabaseAnonKey) erros.push('SUPABASE_ANON_KEY não definida');
  }
  if (fonte.SUPABASE_SERVICE_ROLE_KEY) {
    // Aceita existir por compatibilidade, mas nunca é lida.
    console.warn('Aviso: SUPABASE_SERVICE_ROLE_KEY está definida e será ignorada.');
  }

  if (erros.length) {
    throw new Error('Configuração inválida:\n - ' + erros.join('\n - '));
  }

  return {
    nodeEnv,
    port: Number(fonte.PORT || 3000),
    databaseUrl,
    databaseCa,
    supabaseUrl,
    supabaseAnonKey,
    dominiosPermitidos: (fonte.ALLOWED_EMAIL_DOMAINS || '')
      .split(',')
      .map((d) => d.trim().toLowerCase())
      .filter(Boolean),
    authModoTeste,
    corsOrigens: (fonte.CORS_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean),
  };
}

export const ENV = Symbol('ENV');
