import 'reflect-metadata';
import { Module } from '@nestjs/common';
import { APP_FILTER, APP_GUARD, NestFactory } from '@nestjs/core';
import { AuthGuard } from './auth/auth';
import { FiltroErros } from './common/erros';
import { carregarEnv, ENV } from './config/env';
import { DbService } from './db/db.service';
import { OrdensController } from './ordens/ordens.controller';
import { LigacoesController } from './rede/ligacoes.controller';
import { RastreioService } from './rede/rastreio.service';
import { RedeController } from './rede/rede.controller';
import { UsuariosController } from './usuarios/usuarios.controller';

export function criarModulo(env = carregarEnv()) {
  @Module({
    controllers: [UsuariosController, RedeController, LigacoesController, OrdensController],
    providers: [
      { provide: ENV, useValue: env },
      DbService,
      RastreioService,
      { provide: APP_GUARD, useClass: AuthGuard },
      { provide: APP_FILTER, useClass: FiltroErros },
    ],
  })
  class AppModule {}
  return AppModule;
}

export async function criarApp(env = carregarEnv()) {
  const app = await NestFactory.create(criarModulo(env), {
    logger: env.nodeEnv === 'test' ? ['error'] : ['log', 'warn', 'error'],
  });
  app.setGlobalPrefix('api/v1');
  app.enableCors({ origin: env.corsOrigens.length ? env.corsOrigens : false });
  app.getHttpAdapter().getInstance().disable('x-powered-by');
  app.enableShutdownHooks();
  return app;
}

if (require.main === module) {
  (async () => {
    const env = carregarEnv();
    const app = await criarApp(env);
    await app.listen(env.port);
    console.log(`Mapa de Rede Rede API ouvindo na porta ${env.port}`);
  })().catch((e) => {
    console.error(e.message);
    process.exit(1);
  });
}
