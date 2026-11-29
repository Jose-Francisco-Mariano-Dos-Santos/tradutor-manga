# Plano de implementação — App "Tradutor de Mangá" em Flutter

> **Para a nova sessão:** leia este arquivo e o `system_architecture.md` antes de tudo.
> A referência de comportamento é o `tradutor_manga.py` (v3.5, já revisado e testado).
> A tarefa é **portar** essa lógica, não reinventar: os limiares e heurísticas do Python
> já foram ajustados, então copie os números e só mude se um teste mostrar que precisa.

## Situação em 2026-11-28 (app criado em `app/`)

Feito e testado (17 testes de unidade + teste de integração no emulador Android com ML Kit real):
- **Fases 0–4 em versão inicial:** OCR e tradução no aparelho, motor de imagem portado do Python v3.6, desenho na GPU, leitor, importar imagens/.zip/.cbz, exportar .cbz, refazer falhas, configurações (modelos de idioma).
- **Velocidade:** motor em Dart AOT em 2–3 isolates sempre vivos (a página é decodificada uma vez); OCR só nas faixas com conteúdo, reduzidas a 1600 px, direto da memória (sem arquivo temporário); tradução fala a fala em paralelo + cache; OCR guardado por página (refazer não relê); texto rasterizado na GPU em camadas pequenas; saída em tiles de até 4000 px e leitor decodificando no tamanho da tela; páginas na tela passam na frente.
- **Medido:** PC (AOT) 800×1500 = 0,19 s, 800×3000 pesada = 0,43 s só a parte de imagem. Emulador Android: 3 páginas em 1,5 s com OCR + tradução reais (2 em paralelo).
- **APK:** OpenCV só com core/imgproc/imgcodecs/photo (`android/opencv_modulos.sh`): arm64 62 MB, armv7 47 MB.

Decisões que mudaram em relação ao plano abaixo:
- Máscaras em **Dart compilado sobre `Uint8List`** (inundação por varredura, rótulos, distância L1) em vez de OpenCV: no isolate AOT ficou mais rápido que o Python + OpenCV e sem copiar Mat. OpenCV só para decodificar/codificar, redimensionar e inpaint.
- Medidas da fonte lidas do `.ttf` (`nucleo/fonte.dart`): a diagramação roda no isolate; a thread da interface só desenha.
- Cache em arquivos JSON (sem sqflite): menos dependências.

Falta:
- Repescagem (reler ampliado o que o ML Kit perdeu; ex.: onomatopeia grande isolada) e japonês vertical (girar colunas).
- Serviço em primeiro plano (processar com a tela apagada) e keystore de assinatura (hoje assina com a chave de debug).
- Testar num celular físico barato e ajustar `Processador.paralelo` e `larguraOcr` com o perfil real (Fase 5).
- Fases 6–7 (loja, PC, iPhone).

Comandos: `cd app && flutter analyze && flutter test`; benchmark AOT: `dart compile exe tool/bench.dart -o /tmp/b && /tmp/b`;
emulador: `adb push integration_test/paginas/*.jpg /data/local/tmp/tm/` e
`flutter drive --profile --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart`.

---

## 0. Contexto e decisões já tomadas

| Tema | Decisão |
|---|---|
| Objetivo | App fácil de compartilhar: APK por link → **Play Store** → PC (Linux/Windows) → iPhone (só se houver Mac) |
| Framework | **Flutter**, um único código para todas as plataformas |
| Prioridade nº 1 | **Velocidade**, inclusive em celular fraco. Nada de laço Dart pixel a pixel |
| OCR (celular) | **Google ML Kit Text Recognition v2**, no aparelho, sem internet e sem cota (`google_mlkit_text_recognition`): latino, coreano, japonês e chinês |
| Tradução (celular) | **ML Kit Translation** no aparelho (`google_mlkit_translation`), com o modelo do idioma baixado uma vez. Opcional nas configurações: "tradução online (melhor qualidade)" |
| Processamento de imagem | **`opencv_dart`**: `floodFill`, `connectedComponents`, `inpaint` (TELEA), `dilate`, `morphologyEx`. Trabalho pesado em `Isolate.run` |
| Onomatopeias | Política **`auto`** (aprovada): traduz pelo dicionário; frase sobre a arte é traduzida; onomatopeia desconhecida fica **original, sem apagar a arte**. Opções: `traduzir` e `manter` |
| Cache | SQLite (`sqflite`; no desktop, `sqflite_common_ffi`): OCR identificado pelo hash da imagem e tradução por (origem, destino, texto) |
| Fonte | ComicNeue-Bold (licença OFL) embutida como asset |
| Idiomas de origem | ko, ja, zh, zh-tw, en. Destinos: pt (padrão), en, es |
| Não usar | O endpoint `gtx` não oficial do Google e uma chave do OCR.space embutida no app (cota compartilhada) |
| Onde fica | Projeto Flutter em `app/` dentro desta pasta. O script Python continua na raiz como referência e versão para PC |

### Pré-requisitos (o usuário faz antes da Fase 1)
- [ ] Android Studio instalado, com SDK, Command-line Tools e plugin Flutter
- [ ] Flutter instalado em `~/development/flutter`, no PATH
- [ ] `flutter config --no-enable-web` (o Chrome não está instalado e a versão web não é alvo)
- [ ] `flutter doctor --android-licenses` aceito
- [ ] `flutter doctor` com ✓ em Flutter, Android toolchain e Android Studio
- [ ] Celular com Depuração USB aparecendo em `flutter devices`

---

## 1. Arquitetura do app

```
app/
  lib/
    main.dart
    modelos/        linha.dart, grupo.dart, regiao.dart, plano.dart   (Linha, Grupo, Regiao, Plano)
    texto/          sfx.dart          (_SFX_*, traduzir_sfx, parece_frase, _normalizar_sfx)
                    limpeza_texto.dart (limpar_ocr, montar_original, arrumar_traducao,
                                       vale_traduzir, caixa_de_frase, ordem_de_leitura)
    ocr/            leitor_mlkit.dart (1ª leitura + repescagem), faixas.dart (faixas_de_conteudo,
                    pontos_de_corte), suspeitas.dart (regioes_suspeitas, parece_texto, realcar_recorte)
    imagem/         agrupar.dart (analisar_fundo, detectar_balao, agrupar, _agrupar_proximas,
                    _dividir_regiao), tinta.dart (marcar_tinta, tinta_sobre_arte, cor_do_texto),
                    limpar.dart (limpar_grupo, reconstruir, copiar_textura, _periodo)
    layout/         diagramador.dart (vaos, larguras, quebrar, tentar, encaixar, colar_curtas,
                    qualidade), centros.dart (centros_candidatos)
    render/         desenhar.dart (TextPainter + Canvas → imagem; cores_do_grupo)
    traducao/       tradutor.dart (ML Kit + online opcional, lote por página, _suspeita, cache)
    motor/          motor.dart (orquestra uma página), fila.dart (esteira paralela, prioridade)
    dados/          banco.dart (SQLite), biblioteca.dart (capítulos, estado por página)
    ui/             inicio.dart, leitor.dart, config.dart
  assets/fontes/ComicNeue-Bold.ttf
  test/             testes unitários portados (ver Fase 1)
```

### Fluxo de uma página (igual ao `Motor._processar` do Python)
1. Decodificar a imagem. Webtoon gigante é cortado em segmentos (`SEGMENTO = 12000`, cortes em faixa sem texto).
2. OCR com ML Kit: só nas `faixas_de_conteudo`, juntando as linhas em `Linha`s. Depois, a repescagem dos trechos suspeitos (recorte realçado e ampliado).
3. `filtrar_ruido` → `agrupar` (tipo `balao`, `liso` ou `arte`) → `marcar_tinta`.
4. `montar_original` (inclui `limpar_ocr`) → `vale_traduzir`.
5. Onomatopeias via `traduzir_sfx` e política `sfx`. Falas em um lote e frases de arte em outro.
6. Tamanho da fonte com **teto sempre ativo**: fala ≤ min(W/22, 1,35 × mediana); arte ≤ min(W/10, 3 × mediana). `Linha.corpo` usa `altura_estimada`.
7. `limpar_grupo` (máscara fina na arte; retícula reconstruída, nunca pintada chapada).
8. `_planejar`/`encaixar`: se não couber, tenta `smin × 0,7`. A elipse extra só é desenhada se não cruzar a caixa de outro grupo.
9. Desenhar e salvar em JPEG/WebP com o codificador nativo.

### Velocidade (obrigatório)
- **ML Kit em isolate:** o ML Kit usa platform channels. Chame do isolate principal (a chamada é assíncrona e roda nativa) ou use `BackgroundIsolateBinaryMessenger`.
- **CPU em isolate:** OpenCV e máscaras rodam em `Isolate.run` ou num pool de 2 a 3 isolates, nunca na thread da interface.
- **Esteira:** ler a página N+1 enquanto traduz a N e desenha a N−1. Páginas **visíveis primeiro**.
- **Imagem reduzida para detecção:** OCR na imagem com no máximo ~1600 px de largura. Recortes de balão em resolução cheia.
- **Encoder nativo:** `flutter_image_compress` no celular. A biblioteca `image` (Dart puro) só como plano B no desktop.
- **Cache:** refazer uma página não refaz OCR nem tradução.
- **Build:** `flutter build apk --release --split-per-abi` para distribuir por link e App Bundle (`.aab`) para a Play Store.

### Metas de velocidade — celular de até R$ 700 (Helio G85/G81, Unisoc T606, 4 GB)
Referência: ~5–7× mais lento por núcleo que o PC de desenvolvimento (Ryzen 7 7735HS).
| Etapa (página típica 800×1500) | Meta no aparelho | Base da estimativa |
|---|---|---|
| OCR ML Kit (imagem ≤ 1600 px) | ≤ 0,8 s | ML Kit v2 em CPU fraca, sem repescagem |
| Tradução ML Kit (≈ 6 falas, em paralelo) | ≤ 0,5 s | 30–100 ms por fala |
| Imagem (agrupar + limpar + encaixar) com OpenCV | ≤ 0,6 s | Python+OpenCV no PC: 0,18 s; nativo é mais rápido |
| Desenhar + JPEG | ≤ 0,3 s | |
| **Total por página** | **≤ 2,5 s; 1ª página na tela em ≤ 3 s** | esteira: ~1 página/s a 1 página/2 s |
| Capítulo de 30 páginas | ≤ 75 s, lendo enquanto termina | |

### Lições da revisão v3.6 do Python (valem para o port)
- **`TextPainter`/`Canvas` não rodam em isolate de fundo** (dependem do `dart:ui`). Layout e desenho ficam no isolate principal, um grupo por vez com `await Future.delayed(Duration.zero)` entre grupos, e o tamanho da fonte por busca binária (já é assim no Python).
- **`Mat` do OpenCV não atravessa isolate.** Usar as funções `*Async` do `opencv_dart` (rodam em thread nativa) e `imdecode`/`imencode` do próprio OpenCV.
- **Nenhum laço Dart por pixel.** Cada máscara do Python tem equivalente no OpenCV: `propagar`→`connectedComponents`/`floodFill`; `dilatar`→`dilate` com cruz 3×3; `dist_cor`→`absdiff` + `max` por canal; `_periodo`→`matchTemplate`/`dft`.
- Copiar as otimizações que deram 6–11× no Python: trabalhar só na caixa da máscara; `estrutura` por aglomerado de texto; teste de vazamento em meia resolução antes da conta cheia; distância de cor calculada uma vez por linha.
- Copiar as correções de defeito: `_furos_espalhados` (retícula não é balão), onomatopeia do dicionário fora de balão vira `arte`, caixas do OCR recortadas à página, partes do webtoon ordenadas por (página, parte).
- **ML Kit Translation traduz uma string por chamada:** não juntar falas com separador (o separador se perde); traduzir fala por fala com `Future.wait` e cache.

---

## 2. Fases

Cada fase termina com `flutter analyze` sem erros, `flutter test` passando e um teste no celular.

### Fase 0: Projeto base
- `flutter create --org <definir com o usuário> --platforms android,linux,windows app`
- Dependências: `google_mlkit_text_recognition`, `google_mlkit_translation`, `opencv_dart`, `sqflite`, `sqflite_common_ffi`, `path_provider`, `file_picker`, `archive` (zip/cbz), `flutter_image_compress`, `share_plus`.
- **Aceite:** o app abre no celular (`flutter run`) e o APK release é gerado.

### Fase 1: Lógica pura, sem imagem (porta direta, com testes)
- `modelos/`, `texto/`, `layout/diagramador.dart` (com medida via `TextPainter`).
- **Testes**, com os mesmos casos já validados no Python:
  - `traduzir_sfx`: `쾅!`→`BUM!`, `두근두근`→`TUM-TUM`, `ドーン`→`BUM`, `ゴゴゴゴ`→`""`, `ㅋㅋㅋㅋ`(es)→`JAJAJA`, `哈哈哈`→`HAHAHA`, `BOOM!`(en→pt)→`BUM!`, `엥?`→`HÃ?`, `응?`→`null`, `안녕하세요`→`null`
  - `limpar_ocr`: `"안녕 l 하세요ㅋㅋㅋㅋㅋㅋ"`→`"안녕 하세요ㅋㅋㅋ"`; `"| THINK SO"`(en)→`"I THINK SO"`; `"10000원"` não muda
  - `parece_frase`: `쿵쿵쿵쿵쿵`→false; `여기는 출입 금지`→true
  - `altura_estimada`: caixa (178,198,345,272) com `"안녕하세요 반가워요"` → corpo ≈ 17 (e não 52)
  - `encaixar`: tradução longa num balão pequeno cabe com letra menor, sem `balao_extra`
- **Aceite:** todos os testes passam.

### Fase 2: OCR e tradução no aparelho
- `leitor_mlkit.dart`: escolher o recognizer pelo idioma (`korean`, `japanese`, `chinese`, `latin`). Converter os blocos e linhas do ML Kit em `Linha`. A confiança do ML Kit pode não vir; nesse caso, use 1.0 e confie em `leitura_suspeita` e `texto_plausivel`.
- **Japonês vertical:** o ML Kit lê mal. Detecte as colunas (caixa alta e estreita), recorte, gire 90° e leia de novo. Teste com páginas reais.
- **Chinês tradicional:** confirmar que o recognizer chinês lê bem e que a tradução `zh` aceita traditional; se não, normalizar.
- `tradutor.dart`: baixar o modelo do idioma com barra de progresso, tradução em lote por página, `_suspeita`, cache em SQLite. Tradução online opcional, desligada por padrão.
- **Aceite:** uma página real em coreano é lida e traduzida offline (modo avião) e o tempo aparece no log.

### Fase 3: Pipeline de imagem
- Portar `agrupar`/`detectar_balao` usando `cv.floodFill` (substitui o `propagar` vetorizado), `connectedComponents` (substitui o `_rotular`) e `dilate` (substitui o `dilatar`).
- `limpar_grupo` + `tinta_sobre_arte` + `reconstruir`: primeiro `copiar_textura` (retícula); se não for retícula, `cv.inpaint` TELEA com raio 3, **só no recorte da máscara**.
- `desenhar`: `TextPainter` com contorno (desenhar o texto duas vezes, primeiro com `Paint..style=stroke`). Cores vêm de `cores_do_grupo`.
- **Aceite:** repetir as páginas sintéticas do Python com os mesmos critérios:
  - SFX sobre retícula preserva os pontos.
  - A máscara da arte é menor que o retângulo.
  - O texto longo encolhe dentro do balão.
  - Uma página de 800×3000 é processada (sem contar OCR e tradução) em menos de 1 s num celular intermediário.

### Fase 4: Interface
- **Início:** escolher idioma de origem, destino, estilo (auto/maiúsculas/normal) e SFX (auto/traduzir/manter). Importar várias imagens, `.zip` ou `.cbz`. Lista de capítulos com progresso.
- **Leitor:** rolagem vertical, páginas aparecendo conforme ficam prontas, aviso nas páginas com falha, botões "tentar de novo as falhas", "refazer tudo", "exportar .cbz" (via `share_plus`) e "apagar". Capítulo anterior e próximo.
- **Configurações:** baixar e remover modelos de idioma, tradução online opcional, limpar cache.
- Processamento continua com a tela apagada, usando um foreground service no Android (verificar `flutter_foreground_task`).
- **Aceite:** um capítulo de 30 páginas é importado e lido enquanto o resto termina sozinho.

### Fase 5: Otimização medida
- Medir com `flutter run --profile` + DevTools num celular fraco.
- Ajustar o número de isolates, o tamanho da imagem de detecção e a qualidade do JPEG.
- Pico de memória com webtoon gigante (processar em segmentos).

### Fase 6: Distribuição
- Keystore de assinatura (guardar fora do git), ícone e nome do app.
- APK por link (`--split-per-abi`), GitHub Releases.
- **Play Store:** conta de desenvolvedor (US$ 25). Contas pessoais novas exigem teste fechado com cerca de 12 testadores por 14 dias (conferir a regra atual). Na página da loja, nenhum mangá, nome ou imagem de obra protegida; descrever como ferramenta. Política de privacidade simples (tudo é processado no aparelho).

### Fase 7: PC e iPhone
- **Desktop (Linux/Windows):** o ML Kit não existe no PC. As opções são Tesseract via FFI (offline) ou OCR.space com a **chave do próprio usuário**. Decidir com o usuário. Tradução online opcional ou o modelo local.
- **iPhone:** só com Mac + Xcode + conta Apple (US$ 99/ano). O ML Kit funciona no iOS.

---

## 3. Riscos conhecidos

| Risco | Mitigação |
|---|---|
| ML Kit fraco em japonês vertical | Recortar as colunas, girar e reler (Fase 2) |
| Tradução offline pior que a online | Opção "online (melhor qualidade)"; dicionário de onomatopeias; ordem de leitura como contexto |
| Repasse a cada pixel em Dart é lento | Tudo em OpenCV ou operação vetorizada dentro de isolate |
| Android mata o processo em segundo plano | Foreground service com notificação de progresso |
| `opencv_dart` aumenta o APK | `--split-per-abi`; avaliar os módulos mínimos do opencv_dart |
| Política da Play Store sobre direitos autorais | O app não traz conteúdo; o usuário importa os próprios arquivos |

## 4. Como verificar a cada passo
```bash
cd app
flutter analyze
flutter test
flutter run                     # no celular conectado
flutter build apk --release --split-per-abi
```

## 5. Para iniciar a nova sessão
Abra o terminal nesta pasta, rode `claude` e diga:
> "Leia implementation_plan.md e system_architecture.md. Confira os pré-requisitos com `flutter doctor` e comece pela Fase 0."

O `--org` do pacote (ex.: `com.seunome`) é decidido com o usuário na Fase 0. Não use dados pessoais sem perguntar.
