# Tradutor de Mangá

Traduz páginas de mangá, manhwa e manhua: lê o texto (OCR), apaga o original,
traduz e encaixa a tradução no balão. Coreano, japonês, chinês e inglês →
português, inglês ou espanhol.

Duas versões no mesmo repositório:

| | Onde roda | OCR e tradução |
|---|---|---|
| **App** (`app/`, Flutter) | Android | No próprio celular (ML Kit), sem internet depois de baixar o idioma |
| **Script** (`python/tradutor_manga.py`) | PC, Termux (Android), iSH/a-Shell (iPhone) | EasyOCR ou OCR.space; Google Tradutor/MyMemory |

<p align="center"><img src="docs/logo.png" width="128" alt="Logo: livro aberto com あ, 한 e 中"></p>

## Instalar o app

1. Baixe `TradutorDeManga-<versão>-64bits.apk` (quase todo celular) ou o
   `-universal.apk` (qualquer celular ARM, maior).
2. Abra o arquivo no celular e permita "instalar apps desta fonte".
3. Se o Play Protect avisar "app desconhecido": **Mais detalhes → Instalar mesmo assim**.
4. Na 1ª tradução de cada idioma o celular baixa o modelo (~30 MB, precisa de
   internet só dessa vez). Em **Configurações** dá para baixar antes.

Para compartilhar: mande o APK por Google Drive (link) ou como **Documento** no
WhatsApp/Telegram. Versões novas instalam por cima e mantêm os capítulos
(desde que compiladas com a mesma chave de assinatura — ver abaixo).

### Passar capítulos para outra pessoa (ou outro aparelho)
- **Mesma Wi-Fi:** segure o dedo nos capítulos › compartilhar › **Link na Wi-Fi**.
  No outro celular: menu › **Receber por link** e leia o QR. No PC: abra o link no
  navegador ou rode `curl -OJ http://192.168.x.x:porta/c/<token>`. O link vale
  enquanto a tela dele estiver aberta.
- **Por arquivo:** compartilhar › **Arquivo do app** (.cbz que o outro app importa
  pronto pelo "Novo capítulo") ou **Só as páginas traduzidas** (para qualquer leitor).

## Desenvolvimento

Mapa de onde fica cada coisa e comandos do dia a dia: [`docs/estrutura.md`](docs/estrutura.md).
Arquitetura do script: [`docs/arquitetura_python.md`](docs/arquitetura_python.md).

Pré-requisitos: Flutter (stable), Android SDK, Python 3 com `numpy` e `Pillow`.

```bash
scripts/testar.sh            # Python + análise + testes de unidade do app
scripts/testar.sh aparelho   # + teste de integração no celular/emulador conectado
scripts/release.sh           # APKs em dist/atual/ (a anterior vai para dist/antigas/), com conferência do R8
```

- **Testes de unidade** (`app/test/`): lógica de texto e onomatopeias, máscaras,
  diagramação, motor da página, biblioteca, tradutor, cache, a esteira inteira
  com peças falsas e a tela de configurações.
- **Teste de integração** (`app/integration_test/`): OCR e tradução reais, com
  o R8 ligado (build *profile*). Instala o app de teste
  `com.tradutormanga.tradutor_manga.teste`, separado do app normal: não apaga
  seus capítulos.
- **Conferência do APK** (`scripts/conferir_apk.sh`): falha se o R8 tiver
  removido as classes do ML Kit (o defeito da v1.0.0).
- **Benchmark** do motor em AOT: `cd app && dart compile exe tool/bench.dart -o /tmp/b && /tmp/b`.

### Estrutura

```
app/lib/nucleo/     motor da página em Dart puro (texto, máscaras, imagem, diagramação)
app/lib/servicos/   isolates de trabalho, OCR, tradução, desenho na GPU, esteira
app/lib/dados/      capítulos em disco (importar .zip/.cbz, exportar .cbz)
app/lib/ui/         telas
python/             script original (referência do motor) e seus testes
docs/               plano do app, arquitetura do script, histórico
scripts/            testes, release, conferência do APK
```

### Assinatura (antes de distribuir para muita gente)

O APK ainda é assinado com a chave de *debug* deste computador. Atualizações
só instalam por cima se forem assinadas pela mesma chave; num computador novo,
quem já tem o app precisaria desinstalar (e perderia os capítulos). Antes de
publicar, crie uma chave própria e guarde uma cópia de segurança dela fora do
repositório (`*.jks` e `key.properties` estão no `.gitignore`).

## Licença

A fonte ComicNeue (`app/assets/fontes/`) é SIL Open Font License (OFL.txt).
O código ainda não tem licença definida.
