# Mapa de Rede Imersivo

Aplicação para documentar, visualizar e explorar uma infraestrutura física de rede: locais, racks, patch panels, DIOs, switches, tomadas, cabos, fusões e o caminho de cada ponto.

O projeto combina um app Flutter para Android, uma API NestJS e um banco PostgreSQL. A experiência é orientada por mapa, rastreio ponta a ponta, leitura de etiquetas QR, estimativa de perda óptica e controle do ciclo de vida das alterações.

## Arquitetura

```text
App Flutter (Android) ── autenticação ──▶ API NestJS ──▶ PostgreSQL
       │                                      │
       └──── leitura de QR e rastreio ────────┘
```

O aplicativo não acessa o banco diretamente. A API concentra autenticação, autorização, validações, auditoria e regras de negócio, usando uma conexão com privilégios mínimos.

## Pastas

| Pasta | Conteúdo |
|---|---|
| `database/` | Migrações, executor, inspeções, catálogo, estrutura esperada e testes |
| `backend/` | API NestJS, autenticação por JWKS, permissões, CRUD, rastreio e cálculo de perdas |
| `app/` | Aplicação Flutter com navegação, busca, leitura de QR e mapa de rede |

## Modelo de dados

- **Locais** organizados em árvore, como prédio, andar, sala ou área externa.
- **Elementos** vinculados a um local e, opcionalmente, aninhados em outro elemento, como um painel dentro de um rack.
- **Portas** com lado, meio físico e conector: cobre, fibra monomodo ou fibra multimodo.
- **Ligações** entre portas, incluindo patch cords, cabos, fusões e passagens internas.
- **Cabos** que agrupam as fibras de um mesmo trecho físico.
- **Ordens de serviço** com fluxo de criação, execução, validação e cancelamento.
- **Medições** de perda óptica e registros de auditoria somente para inserção.

Cada elemento pode receber um código de etiqueta e um token QR aleatório para consulta e rastreio.

## Perfis de acesso

| Perfil | Permissões |
|---|---|
| `admin` | Gerenciar dados e acessos |
| `interno` | Cadastrar e alterar a rede, abrir e validar ordens |
| `instalador` | Registrar itens dentro de uma ordem atribuída, sempre aguardando validação |
| `leitor` | Consultar, ler QR e rastrear conexões |

O fluxo de uma ordem de serviço é:

```text
aberta → em_execucao → aguardando_validacao → concluida
```

Também é possível devolver a ordem para execução ou cancelá-la, desfazendo os itens ainda pendentes.

## Cálculo de perda

O sistema estima perdas ópticas usando parâmetros configuráveis de fibra, conectores e fusões. Quando existe uma medição real, o valor medido substitui a estimativa.

Em enlaces de cobre, o aplicativo exibe o comprimento e sinaliza valores acima dos limites configurados para enlace permanente e canal.

## Rodar localmente

### Banco de desenvolvimento

```bash
cd database
npm install
TEST_DATABASE_URL='postgresql://postgres@localhost:5432/postgres' npm test
```

### API

```bash
cd backend
npm install
cp .env.example .env
npm run build
npm start
```

Para executar os testes de integração:

```bash
TEST_DATABASE_URL='postgresql://postgres@localhost:5432/postgres' npm test
```

### App Flutter

```bash
cd app
bash scripts/preparar_android.sh
cp config/dev.example.json config/dev.json
flutter run --dart-define-from-file=config/dev.json
```

Use somente URLs, tokens e credenciais locais nos arquivos de desenvolvimento. Não versionar arquivos `.env`, chaves ou tokens reais.

## Migrações e verificação

O diretório `database/` possui comandos para executar migrações, simular alterações e verificar a estrutura:

```bash
npm run migrate:dry
npm run migrate
npm run verify
```

As migrações usam um namespace próprio para evitar colisões quando o projeto é executado em um banco que contém outros objetos.

## Próximos passos

- anexar fotos por elemento e por ordem de serviço;
- importar laudos de certificação e traços OTDR;
- comparar a documentação com descobertas via SNMP/LLDP;
- imprimir etiquetas em lote;
- explorar o rack com realidade aumentada usando a etiqueta como âncora.

## Privacidade da demonstração

Esta cópia não contém dados reais de rede, usuários, e-mails, credenciais, certificados ou conexões de produção. Os exemplos são destinados exclusivamente a testes locais e demonstrações técnicas.
## Hospedagem segura

A publicação recomendada separa a interface estática da API e evita qualquer segredo no navegador:

1. **Frontend estático:** hospede os arquivos em um CDN/hosting estático. O navegador recebe somente a chave pública do Supabase para iniciar magic link ou Google Provider; ela não autoriza acesso direto aos dados.
2. **MFA obrigatório:** após o primeiro login, exija um segundo fator TOTP por aplicativo autenticador antes de liberar recursos protegidos.
3. **Sessão curta:** use TTL curto e rotação controlada. O frontend envia o JWT, e o backend valida assinatura, emissor, audiência, expiração e identidade.
4. **Backend e banco:** use o Supabase por transaction pool, com uma role exclusiva do projeto, acesso mínimo às tabelas necessárias e sem bypass de RLS. As políticas devem restringir leitura e alteração aos dados do próprio usuário.
5. **Sem service token:** não use `service_role` ou equivalente no frontend, no repositório ou no fluxo normal da aplicação.
6. **Secrets na nuvem:** mantenha variáveis somente no Secret Manager. Cada projeto deve ter uma conta de serviço própria, com leitura apenas dos seus secrets; faça rotação semanal e nunca imprima credenciais nos logs.
7. **Borda:** restrinja CORS a origens conhecidas, aplique rate limiting por IP/usuário/rota e proteção de geolocalização na borda ou WAF.

Antes de produção, valide RLS, MFA, rotação de secrets, CORS e rate limiting com testes automatizados e revisão de segurança.
