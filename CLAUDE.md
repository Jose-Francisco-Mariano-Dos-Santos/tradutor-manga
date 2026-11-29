# CLAUDE.md — Tradutor de Mangá

Traduz páginas de mangá/manhwa/manhua: OCR → apaga o texto original → traduz → encaixa no balão.
Dois produtos no mesmo repositório: **app Android** (`app/`, Flutter) e **script** (`python/tradutor_manga.py`, PC/Termux/iOS, com site Flask).
Idioma do projeto (código, commits, docs, conversa): **português**.

## Onde está cada coisa

| Preciso de… | Arquivo |
|---|---|
| Plano em andamento (fases 1–7, decisões) | `implementation_plan.md` |
| Histórico e o que mudou por versão | `CHANGELOG.md`, `git log` |
| Instalar, compartilhar, compilar | `README.md` |
| Plano original do app / arquitetura do script | `docs/plano_app.md`, `docs/arquitetura_python.md` |

### App (`app/lib/`)
- `nucleo/` — **Dart puro** (sem Flutter; roda no isolate e nos testes do host)
  - `motor.dart` — uma página: `analisar` → (tradução fora) → `finalizar` → `compor`; faixas para o OCR
  - `imagem.dart` — fundo, `detectarBalao`, `agrupar`, tinta das letras, `limparGrupo`, reconstrução (copiarTextura/inpaint)
  - `mascara.dart` — máscaras `Uint8List`: inundação O(N), rótulos, dilatação L1
  - `diagramador.dart` — quebra de linha e tamanho da fonte (`encaixar`)
  - `fonte.dart` — medidas lidas do `.ttf` (sem `TextPainter`)
  - `texto.dart` — idiomas, limpeza do OCR, onomatopeias, `textoParaTraducao`
  - `dicionario.dart` — correção de OCR em inglês (lista em `assets/dicionario/`)
  - `sfx_tabelas.dart` — GERADO do Python (`_SFX_*`); não editar à mão
- `servicos/`
  - `processador.dart` — esteira (N trilhas em paralelo, prioridade da página na tela); `Ambiente`/`Trilha`/`Ocr` são injetáveis (testes usam `test/fakes.dart`)
  - `trabalhador.dart` — isolate de trabalho (OpenCV: decodificar/codificar/inpaint; tiles JPEG ≤ 4000 px)
  - `ocr.dart` (ML Kit), `tradutor.dart` (ML Kit + cache `.jsonl` versionado + interfaces `MotorTraducao`/`GerenciadorModelos`)
  - `render.dart` — texto desenhado na GPU em camadas pequenas
  - `arquivos.dart` — seletor de arquivos (Android: canal nativo `tradutor/arquivos` em `MainActivity.kt`)
- `dados/biblioteca.dart` — capítulos em pastas (`orig/`, `ocr/`, `k_N.jpg`, `estado.json`), importar `.zip/.cbz`, ordem de capítulos e de páginas, exportar `.cbz`
- `ui/` — `inicio.dart`, `leitor.dart`, `config.dart`

### Script (`python/`)
`tradutor_manga.py` (arquivo único, v3.6) — referência de comportamento do motor; testes em `python/tests/`.

## Comandos

```bash
export PATH="$HOME/development/flutter/bin:$PATH"
scripts/testar.sh            # Python + flutter analyze + flutter test
scripts/testar.sh aparelho   # + integração no celular/emulador (OCR/tradução reais, R8 ligado)
scripts/release.sh           # APKs em dist/ + conferência do R8 (scripts/conferir_apk.sh)
cd app && dart compile exe tool/bench.dart -o /tmp/b && /tmp/b    # benchmark AOT do motor
cd python && python3 -m unittest discover -s tests                # TRADUTOR_SO_NUMPY=1 = caminho do Termux
```
Diagnóstico com páginas reais: `app/tool/grupos.dart` (como as falas são agrupadas), `app/tool/corrigir.dart` (correção do OCR).

## Regras que já custaram caro

- **Sempre validar o APK release** (`scripts/release.sh`). O R8 já removeu classes do ML Kit e quebrou a tradução no celular do usuário (v1.0.0). Regras em `app/android/app/proguard-rules.pro`; o build *profile* também passa pelo R8 de propósito.
- **Teste no aparelho só pelo app de teste** `…tradutor_manga.teste` (build profile). Nunca instalar/desinstalar o pacote normal em teste: apaga os capítulos do usuário.
- **Celular do usuário** (moto g75, USB) **só com aviso**: ele usa o aparelho. Peça antes de conectar/usar. Diagnóstico com dados reais: instalar o build *debug* por cima (mesma chave), ler com `adb shell run-as com.tradutormanga.tradutor_manga`, depois reinstalar o release.
- **PC tem 6 GB de RAM**: emulador + Gradle juntos derrubam o emulador. Compilar primeiro, ligar o emulador depois.
- **versionCode** sobe a cada release e é igual em todos os APKs (`force-version-code-ignoring-abi`); atual em `app/pubspec.yaml` (1.3.0+2300). A 1.0.0 distribuída usava 2001.
- APK assinado com a **chave de debug deste PC** (atualizações só instalam por cima se compiladas aqui).
- `nucleo/` não pode importar Flutter (`dart:ui`), senão sai do isolate e dos testes do host.
- Velocidade importa (alvo: celular de até R$ 700): nada de laço por pixel na thread da interface; máscaras no isolate, OpenCV para codecs/inpaint.
- Mudou o que vai para o tradutor? Suba `Tradutor.versaoCache` (senão traduções velhas voltam do cache).
- Correção de bug = teste de regressão que **falha sem a correção** (conferir revertendo).
- Chaves de API (fase 1) só em `flutter_secure_storage`; nunca em `estado.json`, `.cbz` ou git.

## Fluxo de trabalho

1. Ler `implementation_plan.md` (fase atual e decisões) antes de começar.
2. Mudança grande: atualizar o plano e esperar aprovação do usuário.
3. Implementar com testes → `scripts/testar.sh` → commit (mensagem em português, `tipo(área): resumo` + porquê).
4. Release: subir `version:` em `app/pubspec.yaml`, `CHANGELOG.md`, `scripts/release.sh`, `git tag vX.Y.Z`.
5. Ao fechar uma fase: marcar no `implementation_plan.md` e registrar padrões novos aqui.

## Estado do plano

Fases (ver `implementation_plan.md`): 1 tradutores online (DeepL, Groq, Microsoft, Gemini, LibreTranslate + offline) · 2 texto fora de balão + reconstrução (PatchMatch, borrão guiado) · 3 pastas/favoritos/lixeira/seleção · 4 PDF/tar/tar.gz · 5 perfil e estatísticas · 6 senha · 7 compartilhar por pacote e link na Wi-Fi (7b: Magic Wormhole).
**Próxima: fase 1 (aguardando aprovação do usuário para começar).**
