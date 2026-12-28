# alexmoney

Orçamento pessoal por potes, inspirado no YNAB e adaptado ao Brasil: faturas, parcelas, renda PJ e empréstimos.

- `app/engine.js`: cálculos. As regras estão em [docs/REGRAS.md](docs/REGRAS.md).
- `app/import.js`: OFX, CSV, JSON ([formato](docs/IMPORTAR.md)), duplicados e lançamento por texto.
- `app/guide.js`: guia do começo, que monta o orçamento a partir das respostas.
- `app/store.js`: gravação e sincronização no banco da página publicada no Claude.
- `app/app.js`, `app/style.css`: telas. `app/icons.js`: ícones e cores. `app/fonts/`: Gabarito e Figtree (licença OFL). `app/seed.js`: categorias iniciais e demonstração.

Não há etapa de build. Publique os arquivos de `app/` como estão.

```
npm test        # cálculos e importação
npm run e2e     # fluxo no navegador (precisa do Playwright)
npm run dev     # abre localmente, sem salvar dados
```

## App para Mac (`mac/`)

SwiftUI para macOS 13, sem Xcode: usa os cálculos de `ios/AlexmoneyCore`. Com as Command Line Tools instaladas:

```
bash mac/build.sh      # gera mac/build/Alexmoney.app
```

Os dados ficam em `~/Library/Application Support/Alexmoney`. Para trazer o orçamento do iPhone, exporte uma cópia lá e use "Importar cópia".

### Sincronizar Mac e iPhone

Vai por um repositório **privado** seu no GitHub, num arquivo só (`alexmoney.sync`), embaralhado com uma senha que não sai dos aparelhos.

1. [Crie um repositório privado](https://github.com/new), por exemplo `alexmoney-dados`.
2. [Crie uma chave de acesso](https://github.com/settings/personal-access-tokens/new) só para esse repositório, com a permissão *Contents: Read and write*.
3. No Mac, em "Sincronizar", e no iPhone, em Configurações, escreva `usuario/repositorio`, cole a chave e escolha a mesma senha (8 caracteres ou mais).

Ao abrir, o app confere a nuvem e mostra o que vai mudar antes de gravar. Item mudado nos dois aparelhos fica com a mudança mais recente.

No `AlexmoneyCore`, não use `if` ou `switch` como valor sem `return`: o Swift 5.8 não compila.

## App para iPhone (`ios/`)

Versão nativa em SwiftUI, para iOS 27. Abra `ios/Alexmoney.xcodeproj` no Xcode 27.

- `ios/AlexmoneyCore/`: os mesmos cálculos e importação, em Swift, com os mesmos testes. Uma regra nova precisa entrar aqui e em `app/engine.js`.
- `ios/Alexmoney/`: telas. `AppModel.swift` guarda o orçamento em um arquivo no aparelho; não há sincronização com a versão web.
- Para trazer os dados da web: lá, "Exportar tudo"; no app, "Importar uma cópia" na tela inicial ou "Restaurar cópia" em Configurações, na aba Contas. O caminho inverso também funciona, mas o que foi apagado no app não some da web. Restaurar uma cópia no app troca o orçamento inteiro pelo dela; o de antes fica guardado.

O GitHub Actions (`.github/workflows/ios.yml`) testa o núcleo e compila o app só quando pedido, pelo botão "Run workflow" na aba Actions. O arquivo gerado não tem assinatura: para instalar no iPhone é preciso assinar com uma conta da Apple.

O workflow `Fotos` fotografa as telas no simulador, com dados fictícios. No campo "Só estas telas" dá para pedir algumas, como `mes pote-escuro`. No fim da página da execução, baixe `fotos`: `todas.jpg` junta todas em uma imagem. Uma tela nova entra na lista de `ios/fotos.sh` e em `show`, em `RootView.swift`.
