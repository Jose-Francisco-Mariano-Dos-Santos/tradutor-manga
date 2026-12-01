# CLAUDE.md — Tradutor de Mangá

Traduz páginas de mangá/manhwa/manhua: OCR → apaga o texto original → traduz → encaixa no balão.
Dois produtos no mesmo repositório: **app Android** (`app/`, Flutter) e **script** (`python/tradutor_manga.py`, PC/Termux/iOS, com site Flask).
Idioma do projeto (código, commits, docs, conversa): **português**.

## Como buscar informação (obrigatório)

1. **Primeiro esta árvore.** Ela diz em qual arquivo está cada coisa; abra direto o arquivo
   indicado (e só o trecho necessário) em vez de varrer pasta por pasta.
2. **Depois busca dirigida**: Grep/Glob só dentro da pasta que a árvore apontou, pelo nome da
   função/classe citada aqui.
3. **Busca ampla** (o repositório todo) só se a árvore não responder — e então **atualize a
   árvore** com o que encontrou.
4. **Manter a árvore em dia:** arquivo criado, movido ou apagado → atualizar esta seção no mesmo
   commit. `scripts/conferir_arvore.sh` (roda no `scripts/testar.sh` e no CI) falha se algum
   arquivo versionado não estiver citado aqui.

## Árvore do projeto

```
tradutor-manga/
├── CLAUDE.md                  este mapa (ler primeiro)
├── implementation_plan.md     plano em andamento: fases 1–7, decisões, fontes
├── task.md                    checklist da fase em execução
├── README.md                  instalar, compartilhar APK, desenvolver, assinatura
├── CHANGELOG.md               o que mudou em cada versão (app e script)
├── .gitignore                 build/, .dart_tool/, dist/, *.apk, chaves (*.jks, key.properties)
├── .github/workflows/ci.yml   CI: testes Python (com/sem C), flutter analyze/test, APK + conferência R8
├── dist/                      (fora do git) APKs: atual/ = versão nova, antigas/<versão>/ = só a anterior
├── docs/
│   ├── plano_app.md           plano original do app Flutter + situação das fases antigas
│   ├── arquitetura_python.md  pipeline do script e otimizações da v3.6 (tabela de tempos)
│   ├── logo.svg, logo.png     logo (livro com あ 한 中), GERADOS por scripts/gerar_icone.py
│   └── historico/             plano_v3.5.md, checklist_v3.5.md (revisão do script v3.5)
├── scripts/
│   ├── testar.sh              tudo: Python + analyze + test (+ "aparelho" = integração)
│   ├── release.sh             APKs 64/32 bits e universal em dist/atual/ (anterior → antigas/) + conferir_apk.sh
│   ├── conferir_apk.sh        falha se o R8 removeu classes do ML Kit do APK
│   ├── conferir_arvore.sh     falha se um arquivo versionado não estiver nesta árvore
│   ├── gerar_wormhole.sh      compila app/android/wormhole (Go) em app/android/app/libs/wormhole.aar (gomobile; fora do git)
│   └── gerar_icone.py         ícone do app (vetor adaptável + monocromático + PNGs + docs/logo): letras da Noto CJK
│                              viram contorno (fontTools); rodar de novo ao mudar cores/medidas
├── python/
│   ├── tradutor_manga.py      script único v3.6 (referência do motor): OCR (EasyOCR/OCR.space),
│   │                          tradutores web, motor da página, CLI `traduzir`, site Flask `web`,
│   │                          ordem de capítulos (ORDENS) e de páginas (ORDENS_PAGINAS)
│   │                          balão cortado entre páginas (falas_na_borda, parear_bordas, repartir; processar(img, seguinte))
│   └── tests/
│       ├── test_tradutor.py   onomatopeias, limpeza do OCR, máscaras, página sintética, .cbz, balão cortado
│       ├── test_ordem.py      ordem dos capítulos (biblioteca e site)
│       └── test_paginas.py    ordem das páginas (nomes UUID + hora do download reais)
└── app/                       app Flutter (Android; Linux só para desenvolvimento)
    ├── pubspec.yaml           dependências e versão (`version:` = nome+versionCode); pubspec.lock = versões travadas
    ├── analysis_options.yaml  regras do analisador
    ├── README.md, .metadata, .gitignore   gerados pelo flutter create
    ├── assets/
    │   ├── fontes/            ComicNeue-Bold.ttf (texto desenhado) + OFL.txt (licença)
    │   └── dicionario/        ingles.txt.gz (370 mil palavras, correção do OCR) + LICENCA-ingles.txt
    ├── lib/
    │   ├── main.dart          aparência antes do 1º quadro; abertura (logo) enquanto Processador/Bloqueio iniciam;
    │   │                      MaterialApp com o tema escolhido e o tamanho do texto; Porteiro por cima
    │   ├── nucleo/            DART PURO (sem Flutter): roda no isolate e nos testes do host
    │   │   ├── modelos.dart     Linha (caixa do OCR, corpo/altura), Regiao, Grupo, Plano, mediana
    │   │   ├── mascara.dart     Mascara(Uint8List): propagar (inundação O(N)), rotular, dilatar (L1), preencherBuracos
    │   │   ├── imagem.dart      Img RGB; distCor; analisarFundo; estrutura; inundar; detectarBalao;
    │   │   │                    furosEspalhados (retícula); agrupar; juntarColunasAlinhadas (narração em colunas);
    │   │   │                    marcarTinta; tintaSobreArte;
    │   │   │                    regiaoAberta; limparGrupo; reconstruir (copiarTextura → difundir se a borda
    │   │   │                    é suave → patchMatch → inpaint TELEA); virarArte
    │   │   ├── reconstruir.dart difundir (borrão guiado, pirâmide), patchMatch (multiescala, votação),
    │   │   │                    variacaoDaBorda, dilatarQuadrado
    │   │   ├── motor.dart       Config (+tradutor); faixasDeConteudo (OCR); analisar → Analise; finalizar → Desenho;
    │   │   │                    coresDoGrupo; tetos de fonte (tetoPelaArea fora de balão); _semColisoes (encaixe em
    │   │   │                    sequência, sem sobrepor); retangulosDoPlano/caixaDoDesenho; compor (camadas RGBA)
    │   │   ├── diagramador.dart encaixar texto no balão: vaos, larguras, quebrar, tentar, colarCurtas, centrosCandidatos
    │   │   ├── letra.dart       alvoLetra (ML Kit: 24 px CJK, 20 latino), letraDaLeitura, escalaOcr (reduz página
    │   │   │                    larga, amplia letra miúda até 2x), pontosLeitura (comparar duas leituras)
    │   │   ├── repescagem.dart  reler o que a 1ª leitura perdeu (porta do script): separarLeituras/leituraSuspeita,
    │   │   │                    regioesSuspeitas (grade de contraste + anel liso), pareceTexto (letras em fila),
    │   │   │                    realcarRecorte (preto no branco + fator), montarMosaicos (Pedaco → Trecho), juntarReleitura
    │   │   ├── emenda.dart      balão cortado entre páginas: Borda, falasNaBorda (até 3 letras da borda com caminho
    │   │   │                    livre, ou região tocando; frase terminada não), parear, juntarFalas, repartir
    │   │   ├── fonte.dart       Medidor: larguras/altura lidas do .ttf (cmap/hmtx/OS2), limpar caracteres
    │   │   ├── texto.dart       idiomas/destinos; escritaProvavel/escritaCombina (idioma trocado); filtrarRuido; limparOcr; montarOriginal; traduzirSfx;
    │   │   │                    pareceFrase; ordemDeLeitura; arrumarTraducao; textoParaTraducao/restaurarTraducao
    │   │   ├── dicionario.dart  Dicionario (busca binária em bytes); corrigirOcrIngles (confusões do OCR)
    │   │   └── sfx_tabelas.dart GERADO do Python (_SFX_*, riso): não editar à mão
    │   ├── servicos/          tudo que depende do aparelho
    │   │   ├── processador.dart esteira: Ambiente/Trilha/Ocr (injetáveis), fila, 2 páginas por trilha
    │   │   │                    (paginasPorTrilha: OCR/rede de uma enquanto a outra usa o isolate; teto de pixels em andamento,
    │   │   │                    _Orcamento: tira de webtoon espera a vez), _refazerDepois, tempo por etapa
    │   │   │                    (etapas/resumoEtapas), letra por capítulo (_ampliarSePreciso), _repescar, _Emendas (bordas publicadas antes de
    │   │   │                    esperar; a de cima traduz a frase inteira e entrega a parte da de baixo; puxa a vizinha
    │   │   │                    da fila), prioridade da página na tela,
    │   │   │                    falhas por etapa, avisos, alerta do capítulo (idioma trocado, página pequena),
    │   │   │                    mudarIdioma, refazer, apagar, paraLixeira/restaurar/esvaziarLixeira, organizar,
    │   │   │                    favoritar, marcarVista (lido = 90%), perfil/eventos,
    │   │   │                    exportarPasta, ordem, reordenarPaginas
    │   │   ├── trabalhador.dart isolate de trabalho (OpenCV): abrir/faixas/repescar (Repescagem: mosaicos →
    │   │   │                    linhas da página)/analisar/finalizar/compor; decodificar;
    │   │   │                    gravarTiles (JPEG ≤ 4000 px); inpaint TELEA; dicionário por idioma
    │   │   ├── ocr.dart         LeitorOcr (ML Kit por escrita), scriptDo, removerDuplicadas
    │   │   ├── tradutor.dart    Tradutor: cadeia online → ML Kit (reserva), aviso, contexto do capítulo,
    │   │   │                    cache .jsonl por motor (versaoCache); criarMotorOnline; linguaDo, mensagemDeErro,
    │   │   │                    GerenciadorModelos/MotorMlKit, CacheTraducao
    │   │   ├── traducao/        motores online (http; testes com MockClient)
    │   │   │   ├── motor.dart     MotorTraducao (traduzirLote, id), ErroTraducao(status), InfoMotor/motoresOnline,
    │   │   │   │                  pedirJson (erros HTTP legíveis), blocos
    │   │   │   ├── llm.dart       MotorLlm: prompt de mangá, falas numeradas → JSON, refaz id faltando
    │   │   │   ├── groq.dart      MotorGroq (chat/completions, modo JSON)
    │   │   │   ├── gemini.dart    MotorGemini (generateContent)
    │   │   │   ├── deepl.dart     MotorDeepl (lote + context, :fx = grátis, uso do mês)
    │   │   │   ├── microsoft.dart MotorMicrosoft (Azure v3, região)
    │   │   │   └── libretranslate.dart MotorLibre (servidor configurável)
    │   │   ├── compartilhar/    link na mesma Wi-Fi
    │   │   │   ├── servidor.dart  ServidorCompartilhar (HttpServer, token, /c/<t>: HTML/arquivo, lista.json, cap/<id>,
    │   │   │   │                  tudo.zip; para ocioso/erros), Escopo, enderecosLocais
    │   │   │   └── cliente.dart   ClienteCompartilhar (lista, baixar), planejar → PlanoSincronia, normalizarLink
    │   │   ├── bloqueio.dart    Bloqueio (ciclo de vida: pede a senha ao voltar após N min; semBloquear p/ seletor e
    │   │   │                    compartilhar), Biometria (local_auth), FLAG_SECURE pelo canal tradutor/janela
    │   │   ├── render.dart      desenha o texto na GPU (PictureRecorder) em camadas pequenas
    │   │   └── arquivos.dart    escolherArquivos (Android: canal nativo com hora do download), limparCopias
    │   ├── dados/
    │   │   ├── aparencia.dart   Aparencia (aparencia.json): presets, destaque, fundo, cantos, escalaTexto, grade;
    │   │   │                    paleta(escuro:); contraste/luminancia (WCAG), ajustarContraste, textoSobre, misturar
    │   │   ├── seguranca.dart   Seguranca: senha só como hash PBKDF2-SHA256 com sal no Cofre, espera crescente após
    │   │   │                    5 erros (gravada), minutos/biometria/ocultar; pbkdf2, iguais
    │   │   ├── perfil.dart      Perfil (perfil.json + foto), Eventos (eventos.jsonl só de acréscimo: lido, traduzido,
    │   │   │                    favoritado, compartilhado), resumo por faixa (faixasPerfil: 1/7/30/365 dias, tudo)
    │   │   ├── pdf.dart         imagensDoPdf (Dart puro, sem PDFium): árvore de páginas, streams de objetos, maior
    │   │   │                    imagem por página; JPEG direto ou PNG (Flate/hex/A85, preditor PNG, cinza 1–8 bits,
    │   │   │                    RGB, paleta, CMYK, fax CCITT); montarPng
    │   │   ├── ccitt.dart       decodificarCcitt: fax Grupo 4 e Grupo 3 1D (PDF escaneado em P&B)
    │   │   ├── indice.dart      Indice (biblioteca.json): Pasta (nome, cor, capa, pai), favoritos, lixeira (30 dias),
    │   │   │                    mover (bloqueia pasta dentro de si), caminho, descendentes, sincronizar (migração),
    │   │   │                    garantirCaminho (pastas de um pacote)
    │   │   ├── pacote.dart      pacote do app (.cbz + tradutor.json + tradutor/orig, ocr): exportarPacote,
    │   │   │                    exportarZipPacotes, ehPacote, importarPacote (mesmo id: mais recente vence)
    │   │   ├── preferencias.dart Preferencias (cadeia de motores + extras em tradutores.json; ordemPara/motores),
    │   │   │                    Cofre/CofreSeguro (chaves só no flutter_secure_storage)
    │   │   └── biblioteca.dart  Capitulo (estado.json com alerta, id e modificado, orig/, ocr/, k_N.jpg); importar (imagens, .zip/.cbz/
    │   │                        .epub, .pdf, .tar/.cbt e .tar.gz/.bz2/.xz em fluxo; .rar/.7z = FormatoNaoSuportado);
    │   │                        índice, visiveis, ordenados(pasta:), capaDaPasta/definirCapa, exportarZipPasta, apagarDeVez;
    │   │                        dimensoes (cabeçalho); ordens/ordenarCapitulos; ordensPaginas/ordenarPaginas;
    │   │                        reordenarPaginas; exportarCbz; nomeLivre, porId, instalar (troca o conteúdo),
    │   │                        limparRestos; ordemNatural
    │   └── ui/
    │       ├── tema.dart        temaDe(Aparencia) → ThemeData (Material 3), CoresExtras (aviso, sucesso),
    │       │                    context.cores/extras/textos, ControleAparencia + `aparencia` (global)
    │       ├── casa.dart        Casa: navegação embaixo (Biblioteca, Favoritos, Perfil, Ajustes), IndexedStack
    │       ├── logo.dart        LogoAnimado (CustomPainter): folhas あ 한 中 passam, termina em "A"; para após N voltas
    │       ├── aparencia.dart   TelaAparencia: temas prontos, Personalizar (destaque, fundo, cantos, texto), grade/lista
    │       ├── inicio.dart      biblioteca: pastas + capítulos em grade ou lista, caminho, busca, aba Favoritos,
    │       │                    seleção (segurar: apagar/mover/favoritar/compartilhar), estado vazio com logo, menu
    │       │                    (nova pasta, ordenar, link, receber, lixeira, apagar todos), "Novo capítulo"
    │       │                    (idiomas + nome; "Mais opções": tradutor, estilo, SFX, ordem das páginas)
    │       ├── biblioteca/
    │       │   ├── grade.dart     CapaCapitulo/CapaPasta (grade) e LinhaCapitulo/LinhaPasta (lista), estadoDe, selos
    │       │   ├── pasta.dart     DialogoPasta (nome, cor, capa), escolherDestino (árvore, sem a própria pasta)
    │       │   └── lixeira.dart   Lixeira (restaurar, apagar de vez, esvaziar)
    │       ├── leitor.dart      páginas em tiles; tocar = tela cheia; "Página X de Y"; alerta, faixa de falha,
    │       │                    anterior/próximo da mesma pasta, menu
    │       │                    (refazer, ordem das páginas, idioma original, .cbz, apagar = lixeira)
    │       ├── bloqueio.dart    Porteiro (MaterialApp.builder, Overlay próprio) + TelaBloqueio
    │       ├── compartilhar.dart TelaLink (QR, link, curl, quem baixou), TelaReceber (colar/ler QR, o que muda,
    │       │                    progresso), leitor de QR (mobile_scanner)
    │       ├── perfil.dart      TelaPerfil: foto (GIF/WebP animado, círculo), nome, descrição, números por faixa
    │       └── config.dart      Ajustes em seções (Aparência, Tradução, Segurança, Armazenamento, Sobre); idiomas baixados (ML Kit), seção Tradutor (ligar/ordem/chave/testar), Senha do app
    │                            (criar/trocar/tirar, minutos, digital, esconder nos recentes), limpar cache, desempenho
    ├── android/
    │   ├── app/build.gradle.kts  minSdk 24, ML Kit (coreano/japonês/chinês), R8, profile = app de teste
    │   │                         (…tradutor_manga.teste), arquiteturas pelo --target-platform
    │   ├── app/proguard-rules.pro keep do ML Kit (sem isso a tradução quebra no release)
    │   ├── app/src/main/AndroidManifest.xml  nome do app (placeholder nomeApp)
    │   ├── app/src/main/kotlin/.../MainActivity.kt  FlutterFragmentActivity (biometria); seletor de arquivos nativo
    │   │                         (nome, hora do download, seleção); canal tradutor/janela (FLAG_SECURE)
    │   ├── app/src/main/res/values(-night)/styles.xml  temas AppCompat (exigido pelo local_auth no Android 7–8);
    │   │                         values-v31 = abertura do Android 12 (cor + ícone); values/cores.xml = fundo_abertura
    │   ├── app/src/main/res/drawable/ic_launcher_{fundo,frente,mono}.xml, mipmap-*/ic_launcher*  GERADOS por
    │   │                         scripts/gerar_icone.py (não editar à mão); launch_background = fundo escuro + ícone
    │   ├── app/src/debug|profile/AndroidManifest.xml  gerados (permissão de internet em debug/profile)
    │   ├── build.gradle.kts      compileSdk dos plugins = 36; módulos do OpenCV via opencv_modulos.sh
    │   ├── opencv_modulos.sh     só core/imgproc/imgcodecs/photo (OpenCV 22 → 12 MB)
    │   ├── wormhole/             ponte Go do Magic Wormhole (fase 7b): ponte.go (Enviar/Receber, Ouvinte,
    │   │                         Cancelar), ponte_test.go (WORMHOLE_REDE=1 = servidores públicos), go.mod/go.sum
    │   ├── gradle.properties     force-version-code-ignoring-abi; mobile_scanner unbundled (modelo do Play Services)
    │   └── settings.gradle.kts, gradle/wrapper/gradle-wrapper.properties   gerados
    ├── test/                  testes de unidade/widget (host, sem celular)
    │   ├── fakes.dart           AmbienteFalso (cofre, cliente HTTP), TrilhaFalsa, OcrFalso, ModelosFalsos,
    │   │                        MotorFalso, OnlineFalso, CofreMemoria, png()
    │   ├── traducao_online_test.dart motores online (MockClient), cadeia/reserva, preferências, chave fora dos arquivos
    │   ├── logica_test.dart     SFX, limparOcr, máscaras, encaixar, estrutura
    │   ├── pipeline_test.dart   página sintética 800x3000 (= Python), compor, faixas do OCR
    │   ├── reconstruir_test.dart degradê, aresta, textura, queda para o inpaint (fase 2)
    │   ├── processador_test.dart esteira inteira com peças falsas (falhas, cache, prioridade, apagar, refazer)
    │   ├── servicos_test.dart   idiomas→ML Kit, mensagens, cache de tradução, Tradutor
    │   ├── config_test.dart     tela de configurações (erro legível, inglês embutido)
    │   ├── biblioteca_test.dart dimensões, importar, estado, exportar .cbz, ordem dos capítulos
    │   ├── formatos_test.dart   um arquivo de cada formato (PDF à mão: JPEG, Flate, paleta, objstm, CCITT real), sem suporte
    │   ├── seguranca_test.dart  PBKDF2 (vetores RFC), espera após erros, bloqueio ao voltar, FLAG_SECURE, telas
    │   ├── aparencia_test.dart  contraste AA de todo tema/cor/fundo, salvar/ler, grade ↔ lista, tela de temas, logo para
    │   ├── compartilhar_test.dart pacote ida e volta, mais recente vence, zip de pasta, pacote quebrado, servidor
    │   │                        real no loopback (HTML/curl/404/erros), sincronizar duas bibliotecas (só test(), sem widgets)
    │   ├── perfil_test.dart     faixas com relógio falso, registro, perfil, eventos na esteira, tela
    │   ├── indice_test.dart     pastas, mover, lixeira (30 dias), migração, .zip da pasta, capa
    │   ├── biblioteca_ui_test.dart segurar → selecionar → apagar/mover/favoritar, pastas, busca, lixeira,
    │   │                        folha de compartilhar, link errado no receber
    │   ├── leitura_test.dart    escala do OCR pela letra, releitura ampliada, repescagem (trechos, rosto ≠ texto,
    │   │                        realce, mosaico, juntar) na esteira (fase 9)
    │   ├── emenda_test.dart     balão cortado: achar (análise real), parear, repartir; esteira com 1 e 2 trilhas,
    │   │                        vizinha puxada, falha da tradução, vizinha já pronta (sem travar)
    │   ├── paginas_test.dart    ordem das páginas (fixture real: nomes UUID + hora do download)
    │   ├── traducao_texto_test.dart pontuação de scanlation, dicionário, correção do OCR (casos reais)
    │   ├── opencv_test.dart     tiles e inpaint (só com DARTCV_LIB_PATH)
    │   └── fixtures/            pagina.ppm.gz + linhas.json (página sintética)
    ├── integration_test/app_test.dart  no aparelho: gera páginas coreanas, OCR+tradução reais, R8 ligado
    ├── test_driver/integration_test.dart  driver do flutter drive
    └── tool/                  diagnóstico (dart run / dart compile exe)
        ├── bench.dart           benchmark AOT do motor (página sintética) + PatchMatch sobre desenho
        ├── perfil.dart          tempo por etapa da análise
        ├── grupos.dart          como as falas de uma página real são agrupadas; --plano = onde cada texto ficou + colisões
        ├── corrigir.dart        o que a correção do OCR muda em frases reais
        └── digital.dart         impressão digital do motor (4 variações): otimização tem que manter igual
```
Dados no aparelho (não versionados): `app_flutter/biblioteca/<capítulo>/{estado.json, orig/k.img, ocr/k.json, k_N.jpg}`,
`biblioteca/biblioteca.json` (pastas, favoritos, lixeira), `biblioteca/.capas/<pasta>.img`,
`ultima_config.json`, `preferencias.json`, `perfil.json` + `perfil_foto_*`, `eventos.jsonl`, `tradutores.json` (motores ligados/ordem, sem chaves), `cache_traducao.jsonl`.
Chaves das APIs: só no cofre do aparelho (`chave_<motor>` no flutter_secure_storage).

## Comandos

```bash
export PATH="$HOME/development/flutter/bin:$PATH"
scripts/testar.sh            # Python + flutter analyze + flutter test
scripts/testar.sh aparelho   # + integração no celular/emulador (OCR/tradução reais, R8 ligado)
scripts/release.sh           # APKs em dist/atual/ + conferência do R8 (scripts/conferir_apk.sh)
cd app && dart compile exe tool/bench.dart -o /tmp/b && /tmp/b    # benchmark AOT do motor
cd python && python3 -m unittest discover -s tests                # TRADUTOR_SO_NUMPY=1 = caminho do Termux
```
Diagnóstico com páginas reais: `app/tool/grupos.dart` (como as falas são agrupadas; `--plano` mostra colisões), `app/tool/corrigir.dart` (correção do OCR).

## Regras que já custaram caro

- **Sempre validar o APK release** (`scripts/release.sh`). O R8 já removeu classes do ML Kit e quebrou a tradução no celular do usuário (v1.0.0). Regras em `app/android/app/proguard-rules.pro`; o build *profile* também passa pelo R8 de propósito.
- **Teste no aparelho só pelo app de teste** `…tradutor_manga.teste` (build profile). Nunca instalar/desinstalar o pacote normal em teste: apaga os capítulos do usuário.
- **Celular do usuário** (moto g75, USB) **só com aviso**: ele usa o aparelho. Peça antes de conectar/usar. Diagnóstico com dados reais: instalar o build *debug* por cima (mesma chave), ler com `adb shell run-as com.tradutormanga.tradutor_manga`, depois reinstalar o release.
- **PC tem 6 GB de RAM**: emulador + Gradle juntos derrubam o emulador. Compilar primeiro, ligar o emulador depois.
- **versionCode** sobe a cada release e é igual em todos os APKs (`force-version-code-ignoring-abi`); atual em `app/pubspec.yaml` (2.1.1+3002). A 1.0.0 distribuída usava 2001.
- APK assinado com a **chave de debug deste PC** (atualizações só instalam por cima se compiladas aqui).
- Otimização do motor = mesmo resultado: rodar `tool/digital.dart` antes e depois (impressões iguais).
  Máscara do tamanho da janela é o que pesa: fazer a conta no recorte (caixa + folga que a operação enxerga).
- `nucleo/` não pode importar Flutter (`dart:ui`), senão sai do isolate e dos testes do host.
- Experimento com páginas reais do usuário: arquivos só no scratchpad/fora do git (nada de mangá real em fixtures).
- Velocidade importa (alvo: celular de até R$ 700): nada de laço por pixel na thread da interface; máscaras no isolate, OpenCV para codecs/inpaint.
- Mudou o que vai para o tradutor? Suba `Tradutor.versaoCache` (senão traduções velhas voltam do cache).
- Esperar outra página na esteira: publicar o que a vizinha precisa **antes** de esperar e sempre completar
  no `finally` (ver `_Emendas`); com 1 trilha, a vizinha na fila é puxada, senão trava.
- Balão cortado pela borda não vira `balao` (o corte abre o contorno): não confiar só na região do grupo.
- Correção de bug = teste de regressão que **falha sem a correção** (conferir revertendo).
- Chaves de API só em `flutter_secure_storage` (`Cofre`); nunca em `estado.json`, `tradutores.json`, `.cbz` ou git
  (teste "a chave não vai para nenhum arquivo" em `traducao_online_test.dart`).
- Teste com HTTP de verdade (servidor no loopback) só com `test()`: o binding do `testWidgets` responde 400
  a todo pedido HTTP do arquivo inteiro (`compartilhar_test.dart` fica sem widgets).
- **Cores só do tema** (`ui/tema.dart`: `context.cores`, `context.extras.aviso`): nada de `Colors.amber`/`Color(0x…)`
  soltos nas telas (temas claros ficariam ilegíveis). Cor nova com função = campo em `CoresExtras`; preset novo
  passa sozinho pelo teste de contraste em `aparencia_test.dart`.
- Animação que repete para sempre trava o `pumpAndSettle` dos testes: toque N vezes e pare (ver `LogoAnimado`).
- Mudou o formato do pacote (`tradutor.json`)? Suba `versaoPacote` (o app velho recusa com mensagem clara).
- Motor de tradução novo: classe em `servicos/traducao/`, ficha em `motoresOnline`, caso em `criarMotorOnline`,
  teste com `MockClient`; erro de servidor sempre por `pedirJson` (mensagem legível + `status`).

## Espaço em disco (a pasta já chegou a 11 GB)

O código + git ocupa ~10 MB; o resto é cache e APK. Limite: a pasta inteira **não pode passar de 5 GB**; abaixo disso, o cache de build pode ficar (deixa os builds rápidos).

| O que | Tamanho típico | Regenerável? | Regra |
|---|---|---|---|
| `app/build/` | até 5 GB (`test_cache` 1,4 GB, `opencv_core` 0,6 GB) | sim, qualquer build | apagar quando a pasta passar de 5 GB |
| `app/.dart_tool/` | até 3 GB | sim (`flutter pub get`) | apagar junto com `app/build/` |
| `app/android/{.gradle,build,.kotlin}/` | centenas de MB | sim | idem |
| `dist/antigas/` | ~210 MB **por versão** | sim (`git checkout vX.Y.Z` + `scripts/release.sh`) | só a versão anterior; `release.sh` apaga as mais velhas sozinho |
| `dist/atual/` | ~220 MB | sim | manter (é o que se distribui) |

- **Limpar** (quando a pasta passar de 5 GB, depois de copiar os APKs):
  `cd app && flutter clean` (ou `rm -rf app/build app/.dart_tool app/android/.gradle app/android/build app/android/.kotlin`).
  Não limpar no meio de uma sequência de builds: o próximo build demora vários minutos a mais.
- **Conferir** antes de encerrar: `du -sh ~/Projetos/tradutor-manga` — passou de 5 GB, limpar.
- **Nunca** versionar APK/AAB, `.aar`, páginas de mangá ou saídas de benchmark; arquivos de experimento vão no
  scratchpad ou em `/tmp` e são apagados ao terminar.
- Saídas de `tool/*.dart` compiladas (`dart compile exe`) vão para `/tmp`, nunca para dentro do repositório.
- Fora da pasta, mas do mesmo projeto: `~/.gradle/caches` e `~/.pub-cache` crescem com o tempo; se o disco
  apertar, `flutter pub cache clean` e `rm -rf ~/.gradle/caches/` (só com aviso ao usuário: o próximo build baixa tudo de novo).

## Fluxo de trabalho

1. Ler `implementation_plan.md` (fase atual e decisões) antes de começar.
2. Mudança grande: atualizar o plano e esperar aprovação do usuário.
3. Implementar com testes → `scripts/testar.sh` → commit (mensagem em português, `tipo(área): resumo` + porquê).
4. Release: subir `version:` em `app/pubspec.yaml`, `CHANGELOG.md`, `scripts/release.sh`, `git tag vX.Y.Z`.
5. Ao fechar uma fase: marcar no `implementation_plan.md`, atualizar a árvore e registrar padrões novos aqui.
6. Ao encerrar a sessão: conferir o tamanho da pasta; passou de 5 GB, limpar os caches de build (ver "Espaço em disco").

## Estado do plano

Fases (ver `implementation_plan.md`): 1 tradutores online (DeepL, Groq, Microsoft, Gemini, LibreTranslate + offline) · 2 texto fora de balão + reconstrução (PatchMatch, borrão guiado) · 3 pastas/favoritos/lixeira/seleção · 4 PDF/tar/tar.gz · 5 perfil e estatísticas · 6 senha · 7 compartilhar por pacote e link na Wi-Fi (7b: Magic Wormhole) · 9 ler imagem ruim (escala pela letra, repescagem), balão cortado entre páginas, 2 páginas por trilha.
Fases 1–9 feitas (app 1.4.0–2.1.0; 8 = logo e visual; 9 = imagem ruim, balão cortado, velocidade). **Próxima: 7b (link pela internet com Magic Wormhole), se a Wi-Fi não bastar.**
