# alexmoney

Orçamento pessoal por potes ou envelopes, adaptado ao Brasil: faturas, parcelas, renda PJ, empréstimos e contas divididas.

Para agentes de IA e contribuidores: leia [AGENTS.md](AGENTS.md) e [docs/MODOS.md](docs/MODOS.md) antes de editar — os dois modos compartilham os mesmos lançamentos, mas usam regras e telas diferentes.

- `app/engine.js`: cálculos da versão web. As regras estão em [docs/REGRAS.md](docs/REGRAS.md).
- `app/import.js`: OFX, CSV, JSON ([formato](docs/IMPORTAR.md)), duplicados e lançamento por texto.
- `app/guide.js`: guia do começo, que monta o orçamento a partir das respostas.
- `app/store.js`: gravação e sincronização no banco da página publicada no Claude.
- `app/app.js`, `app/style.css`: telas. `app/icons.js`: ícones e cores. `app/fonts/`: Gabarito e Figtree (licença OFL). `app/seed.js`: categorias iniciais e demonstração.

Não há etapa de build na web. Publique os arquivos de `app/` como estão.

```
npm test                                     # cálculos e importação (web)
npm run e2e                                  # fluxo no navegador (precisa do Playwright)
npm run dev                                  # abre localmente, sem salvar dados
swift test --package-path ios/AlexmoneyCore  # testes do núcleo Swift
```

## App para Mac (`mac/`)

SwiftUI para macOS 13, sem Xcode: usa os cálculos de `ios/AlexmoneyCore`. Com as Command Line Tools instaladas:

```
bash mac/build.sh      # gera mac/build/Alexmoney.app
```

Os dados ficam em `~/Library/Application Support/Alexmoney`. Para trazer o orçamento do iPhone, exporte uma cópia lá e use "Importar cópia" (atenção: cópias versão 3 com o modo Envelopes exigem recompilar/atualizar o app do Mac antes de importar ou sincronizar).

### Sincronizar Mac e iPhone

Vai por um repositório **privado** seu no GitHub, num arquivo só (`alexmoney.sync`), embaralhado com uma senha que não sai dos aparelhos.

1. [Crie um repositório privado](https://github.com/new), por exemplo `alexmoney-dados`.
2. [Crie uma chave de acesso](https://github.com/settings/personal-access-tokens/new) só para esse repositório, com a permissão *Contents: Read and write*.
3. No Mac, em "Sincronizar", e no iPhone, em Configurações, escreva `usuario/repositorio`, cole a chave e escolha a mesma senha (8 caracteres ou mais).

Ao abrir, o app confere a nuvem e mostra o que vai mudar antes de gravar. Item mudado nos dois aparelhos fica com a mudança mais recente.

No `AlexmoneyCore`, não use `if` ou `switch` como valor sem `return`: o Swift 5.8 não compila.

## App para iPhone (`ios/`)

Versão nativa em SwiftUI, para iOS 27 (foco principal do projeto). Abra `ios/Alexmoney.xcodeproj` no Xcode 27.

- **Dois modos de uso (escolhidos em Configurações):** **Potes** (orçamento com o dinheiro que existe nas contas, reserva automática de faturas e plano do próximo dinheiro) e **Envelopes** (plano mensal por limite de gasto em cada envelope, reiniciando todo mês com os mesmos valores).
- `ios/AlexmoneyCore/`: motor financeiro (`Engine.swift`, `Envelopes.swift`, `Outlook.swift`, `IncomePlan.swift`, `Stats.swift`), importação em lote, cópia com histórico/integridade SHA-256, sincronização pelo GitHub e testes em Swift.
- `ios/Alexmoney/`: telas (`AppModel.swift` guarda o orçamento e o histórico no aparelho), avisos locais de vencimento e ações nos Atalhos do iPhone.
- **Cópias (exportar/restaurar):** o iPhone abre cópias antigas da web (v1) e gera cópias v2/v3 com histórico e conferência de integridade. Para restaurar, use "Importar uma cópia" na tela inicial ou "Cópia" em Configurações (no Início). Restaurar uma cópia substitui o orçamento inteiro pelo dela; o de antes fica guardado para recuperar. A versão web ainda lê apenas cópias v1.

### Gerar o app pelo GitHub Actions

O workflow **Gerar IPA** (`.github/workflows/build-ipa.yml`) compila o app apenas quando disparado manualmente na aba Actions ("Run workflow"), usando `xcode-27` por padrão (com `macos-26` e `macos-26-intel` como alternativas). O artefato gerado é `Alexmoney-ipa`, sem assinatura: para instalar no iPhone é preciso assinar com uma conta da Apple.
