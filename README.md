# Mapa de Rede LCM

Documentação física da rede corporativa: locais, racks, patch panels, DIOs, switches, tomadas, cabos, fusões e o caminho de cada ponto, com etiqueta QR em cada elemento, rastreio ponta a ponta, estimativa de perda óptica e um fluxo de ordem de serviço entre instaladores externos e a equipe interna.

```
App Flutter (Android) ──login──▶ Supabase Auth
        │
        └──token──▶ API NestJS ──papel mapa_rede_lcm_api──▶ Postgres compartilhado
```

O app nunca acessa tabelas direto. A API usa um papel Postgres próprio, com privilégio mínimo, no modelo do Organograma (skill `supabase-compartilhado-sem-service-role`). A service role key não entra em nenhum ponto.

## Pastas

| Pasta | O que tem |
|---|---|
| `database/` | Migrations `0001_fundacao` e `0002_rede_fisica`, executor próprio (`migrate`, `--dry-run`, `verify`), estrutura esperada em `expected/`, SQL de inspeção somente leitura e testes |
| `backend/` | API NestJS: autenticação por JWKS, permissões por perfil, CRUD, rastreio, impacto, perdas e OS |
| `app/` | App Flutter focado em Android, no visual Checkpoint LCM |

## Modelo

- **Locais** em árvore: prédio → andar → sala (ou área externa).
- **Elementos** dentro de um local, e opcionalmente dentro de outro elemento (painel no rack, com posição em U). Cada um tem um código de etiqueta (padrão TIA-606, ex.: `BL1-3-TI-RK01-PP01`) e um `qr_token` aleatório.
- **Portas** por elemento, com lado (frente, traseira ou único), meio (cobre, fibra SM, fibra MM) e conector. Painéis e DIOs nascem com frente, traseira e a passagem interna entre elas.
- **Ligações**: `patch_cord` e `cabo` (externas) e `fusao` e `passagem_interna` (internas). O banco garante no máximo uma externa e uma interna por porta, recusa cobre com fibra e SM com MM, e não deixa apagar porta com ligação.
- **Cabos** agrupam as fibras de um mesmo cabo físico (ex.: backbone de 12 fibras).
- **Ordens de serviço** com responsável e empresa executora.
- **Medições** (power meter/OTDR) e **auditoria** somente inserção.

## Perfis

| Perfil | Pode |
|---|---|
| `admin` | Tudo, inclusive liberar e revogar acesso |
| `interno` | Cadastrar e alterar a rede, abrir e validar OS |
| `instalador` | Cadastrar só dentro de uma OS atribuída a ele; tudo fica **pendente de validação**; não altera o que já foi validado |
| `leitor` | Consultar, ler QR, rastrear |

Fluxo da OS: `aberta → em_execucao → aguardando_validacao → concluida` (ou devolvida para `em_execucao`, ou `cancelada`, que desfaz os itens pendentes e libera as portas). Validar transforma tudo que estava pendente em ativo.

## Perda estimada

Valores máximos de referência da ANSI/TIA-568 (em `backend/src/rede/perdas.ts`): fibra MM 3,5 dB/km a 850 nm e 1,5 a 1300 nm; SM 1,0 dB/km em cabo interno e 0,5 em externo; 0,75 dB por par de conectores; 0,3 dB por fusão. Um trecho com `perda_medida_db` usa a medição no lugar da estimativa. Em cobre, o app mostra o comprimento e avisa acima de 90 m (enlace permanente) e 100 m (canal).

## Rodar localmente

**Banco (testes, Postgres local descartável):**

```bash
cd database && npm install
TEST_DATABASE_URL='postgresql://postgres@localhost:5432/postgres' npm test
```

**API:**

```bash
cd backend && npm install
TEST_DATABASE_URL='postgresql://postgres@localhost:5432/postgres' npm test   # unitários + integração
cp .env.example .env   # preencha
npm run build && npm start
```

**App:**

```bash
cd app
bash scripts/preparar_android.sh          # gera android/ e aplica permissões (uma vez)
cp config/dev.example.json config/dev.json   # preencha
flutter run --dart-define-from-file=config/dev.json
```

## Implantação no Supabase compartilhado

1. Rode `database/inspecao/01_inspecao_somente_leitura.sql` no SQL Editor. Todas as contagens de colisão devem dar zero.
2. Confirme no mapa do banco (`docs-banco/`) que o prefixo `mapa_rede_lcm` está livre.
3. `DATABASE_MIGRATION_URL=... npm run migrate:dry` e depois `npm run migrate` (na pasta `database/`).
4. Uma vez, no SQL Editor: `alter role mapa_rede_lcm_api login password '<senha-forte>';` e guarde a senha no gerenciador de segredos.
5. Cadastre o primeiro admin: `insert into public.mapa_rede_lcm_authorized_users (email, nome, papel) values ('voce@lcm.com.br', 'Seu nome', 'admin');`
6. `npm run verify` deve responder OK.
7. Suba a API com a `DATABASE_URL` do `mapa_rede_lcm_api` no pooler 6543 e a CA.
8. Depois, regenere o mapa do banco e registre o sistema `mapa_rede_lcm` na seção 2 da skill do mapa.

Nada é criado em `auth.*`, nada usa `on all tables` nem `default privileges`, e os testes provam por retrato antes e depois que nenhum objeto de outro sistema muda.

## Próximos passos sugeridos

- Fotos por elemento e por OS (bucket privado próprio, sem usar os compartilhados).
- Importação de laudos de certificação (Fluke LinkWare) e de traços OTDR.
- Descoberta via SNMP/LLDP para comparar o que está documentado com o que o switch enxerga.
- Impressão de etiquetas em lote (PDF ou impressora térmica).
- Realidade aumentada no rack, usando a etiqueta como âncora.
