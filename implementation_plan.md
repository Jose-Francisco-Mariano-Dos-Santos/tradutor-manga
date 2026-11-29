# Plano — App 1.4 → 2.0 (tradução online, reconstrução, biblioteca, perfil, sincronia)

Base: `docs/plano_app.md`, `docs/arquitetura_python.md`, `README.md`. Cada fase termina com
`flutter analyze`, `flutter test`, `scripts/release.sh` (R8 conferido), commit + tag. Decisões
marcadas **[DECIDIR]** estão no fim.

---

## Fase 1 — Escolha do tradutor (offline e online) — ✅ FEITA (app 1.4.0, 2026-11-29)

Como ficou: motores em `lib/servicos/traducao/` (um arquivo por motor; `MotorLlm` comum a
Groq/Gemini), cadeia em `Tradutor` (online na ordem → ML Kit), preferências em
`lib/dados/preferencias.dart` (`tradutores.json` sem chaves; chaves no `CofreSeguro`).
Desvios do plano: `traducao/motor.dart` em vez de mover a interface; motor que der 401/403/456
fica desligado no resto do capítulo; "consumo do mês" só existe na API do DeepL (no "Testar").

| Motor | Tipo | Grátis | Qualidade / contexto | Velocidade |
|---|---|---|---|---|
| ML Kit (atual) | offline | sempre | fraca, fala por fala | ~50 ms/fala |
| **DeepL** | online, chave | 500 mil caracteres/mês | boa; página inteira num pedido (contexto) | rápido |
| **Microsoft Translator** (Azure F0) | online, chave | 2 milhões caracteres/mês | boa (nível Google), sem contexto entre falas | rápido |
| **Groq** (LLM, ex.: GPT-OSS/Llama) | online, chave | ~1.000 pedidos/dia nos modelos grandes | **a melhor em contexto**: página inteira + nomes dos personagens + gírias; 1 pedido por página | muito rápido (centenas de tokens/s) |
| **Gemini** (LLM) | online, chave | cota grátis variável por projeto (cortada em 2026) | ótima em contexto | rápido |
| LibreTranslate | online, servidor | servidores públicos limitados ou próprio | parecida com o offline | depende do servidor |

Escolha recomendada: **Groq** (contexto + velocidade, grátis) com DeepL e Microsoft como
alternativas; ML Kit sempre como reserva offline. Limites conferidos em 2026-11 (fontes no fim);
o app mostra o erro de cota (429/456) e cai no próximo motor da lista.
- LLM (Groq/Gemini): prompt fixo de tradutor de mangá; entrada = falas numeradas da página na ordem
  de leitura (+ glossário do capítulo com nomes já vistos); saída JSON `{id: tradução}` validada
  (falta/sobra de id → refaz só a fala individualmente).

- `[NEW] lib/servicos/traducao/motor.dart` — interface `MotorTraducao` (já existe em `tradutor.dart`) ganha `traduzirLote(List<String>)` e `nome/precisaInternet`.
- `[NEW] lib/servicos/traducao/deepl.dart` — `POST /v2/translate`, várias falas por pedido (contexto da página), `api-free.deepl.com` vs `api.deepl.com` pela chave (`:fx`), `GET /v2/usage` para mostrar o consumo. Erros 403/456/429 → mensagem legível.
- `[NEW] lib/servicos/traducao/microsoft.dart`, `groq.dart`, `gemini.dart` (LLM com o mesmo formato de lote), `libretranslate.dart`.
- Ordem de reserva configurável (ex.: Groq → DeepL → ML Kit).
- `[MODIFY] lib/servicos/tradutor.dart` — escolhe o motor pela configuração; sem internet ou cota esgotada → cai no ML Kit e avisa; chave do cache inclui o motor.
- `[NEW] lib/dados/preferencias.dart` — motor padrão + motor por capítulo; chaves em `flutter_secure_storage` (Keystore do Android), nunca no estado do capítulo nem no .cbz.
- `[MODIFY] lib/ui/config.dart` — seção "Tradutor": escolher motor, colar chave, "Testar chave", consumo do mês.
- `[MODIFY] lib/ui/inicio.dart` — "Novo capítulo": tradutor (padrão = configuração).
- Dependências: `http`, `flutter_secure_storage`.
- Testes: `MockClient` (formato do pedido, lote, erros, fallback offline, chave nunca gravada em arquivo).
- Script Python: `--tradutor deepl` + `DEEPL_KEY` (mesma ordem de fallback).

## Fase 2 — Texto fora de balão: detecção, limpeza e encaixe — ✅ FEITA (app 1.4.1–1.4.2, 2026-11-29)

Feito: reconstrução (difundir + PatchMatch, `lib/nucleo/reconstruir.dart`), narração em colunas
(`juntarColunasAlinhadas`), teto de fonte pela área fora de balão (`tetoPelaArea`), encaixe em sequência
sem colisões (`_semColisoes`; área aberta em degradê, sem balão extra fora de balão), alerta de idioma
trocado/página pequena, `tool/grupos.dart --plano`.
**Adiado** (nenhum caso nas 5 páginas reais dos capítulos de teste; mexer sem caso real arrisca piorar
o que funciona): classificar arte/liso por bordas/variância, tipo `caixa`, caixa semitransparente.
Voltar a eles quando aparecer página real com o defeito. Ideia anotada: repescagem do OCR (reler
áreas com cara de texto não lidas, como no script Python) — uma coluna inteira ficou sem leitura.

Plano original:
Detecção:
- `[MODIFY] lib/nucleo/imagem.dart` — classificar `arte`/`liso` também por **densidade de bordas** e **variância local** em volta da linha (hoje só "anel liso ≥ 78%"); legendas em caixa retangular viram `caixa` (novo tipo: retângulo fechado, pinta liso).
- `[MODIFY] lib/nucleo/motor.dart` — agrupar linhas de legenda/narração por alinhamento (mesma coluna/justificação), não só proximidade.

Reconstrução (no lugar do texto apagado), em camadas, escolhida por região:
1. Fundo liso → cor chapada (atual).
2. Retícula/padrão → `copiarTextura` (atual).
3. **Novo: PatchMatch** (`[NEW] lib/nucleo/reconstruir.dart`) — preenche com retalhos parecidos da vizinhança (formas e texturas), em Dart AOT no recorte da máscara, multiescala.
4. **Novo: borrão guiado** — difusão das cores da borda para dentro respeitando arestas (para degradês/céu), em vez do TELEA puro.
5. **[DECIDIR] Opcional: modelo de IA de inpainting** no aparelho (MI-GAN/LaMa-mobile em TFLite, ~30 MB, melhor em desenho complexo).
- Teste com páginas sintéticas e com as páginas reais do capítulo de teste: erro médio na faixa em volta < limiar, sem "mancha".

Encaixe fora de balão:
- `[MODIFY] lib/nucleo/diagramador.dart` — procurar a melhor posição livre perto do original (mapa de "espaço calmo": poucas bordas), escala pelo tamanho original, contorno automático para contraste; caixa semitransparente opcional quando não houver espaço.

## Fase 3 — Biblioteca: pastas, favoritos, lixeira, seleção — ✅ FEITA (app 1.5.0, 2026-11-29)

Como ficou: índice em `lib/dados/indice.dart` (`biblioteca.json`; capítulos continuam em pastas
próprias no disco), telas em `lib/ui/inicio.dart` + `lib/ui/biblioteca/`. Desvios: lista (não grade);
"compactar" e "compartilhar" são a mesma ação (gera o .cbz/.zip e abre o compartilhar); o apagar do
leitor também vai para a lixeira.

Plano original:

- `[NEW] lib/dados/indice.dart` — `biblioteca.json`: pastas `{id, nome, cor, capa, paiId}` (aninhadas), capítulos `{pastaId, favorito, apagadoEm}`; migração automática dos capítulos atuais para a raiz.
- `[MODIFY] lib/dados/biblioteca.dart` — mover, favoritar, **lixeira** (some da lista, apagado de vez após 30 dias ou "Esvaziar"), **apagar todos** (vai para a lixeira, com confirmação), restaurar.
- `[NEW] lib/ui/biblioteca/` — grade/lista de pastas e capítulos; capa da pasta (imagem escolhida ou 1ª página do 1º capítulo); cor da pasta; caminho (pasta › subpasta); busca.
- **Segurar o dedo** → modo seleção (vários itens): apagar, mover, favoritar, compactar, compartilhar — sem abrir o capítulo.
- Compactar/compartilhar: capítulo ou pasta inteira → `.cbz` (um capítulo) ou `.zip` (pasta com subpastas) pelo menu de compartilhar.
- Testes de unidade do índice (aninhamento, mover para dentro de si mesma bloqueado, lixeira, migração) e de widget (segurar → selecionar → apagar).

## Fase 4 — Mais formatos de entrada — ✅ FEITA (app 1.6.0, 2026-11-29)

Como ficou: `lib/dados/pdf.dart` + `lib/dados/ccitt.dart` e a importação em `biblioteca.dart`.
**Desvio do plano:** PDF sem `pdfrx`/PDFium — mangá em PDF é uma imagem por página, então as imagens
são extraídas em Dart puro (sem +5 MB por arquitetura no APK, testável no PC sem baixar PDFium).
Não lê: PDF de texto/vetor, JPEG 2000, JBIG2, LZW, fax G3 2D (mensagem clara). Limite de 200 MB.

Plano original:

- `.pdf` (página → imagem pelo PDFium, pacote `pdfrx`), `.zip/.cbz`, `.tar`, `.tar.gz/.tgz`, `.tar.bz2`, `.tar.xz`, `.epub` (imagens), `.cbt`. `.rar/.cbr` e `.7z/.cb7` **não** (sem biblioteca livre confiável no Flutter) — mensagem clara.
- `[MODIFY] lib/dados/biblioteca.dart` (`importar`) + `[MODIFY] MainActivity.kt` (tipos aceitos no seletor).
- Testes: um arquivo de cada formato gerado no teste.

## Fase 5 — Perfil e estatísticas — ✅ FEITA (app 1.7.0, 2026-11-29)

Como ficou: `lib/dados/perfil.dart` (Perfil + Eventos juntos, em vez de perfil.dart + eventos.dart),
`lib/ui/perfil.dart`. Foto "recortada" = mostrada em círculo (sem tela de recorte manual).

Plano original:

- `[NEW] lib/dados/perfil.dart` — nome, descrição, foto (PNG/JPG/**GIF/WebP animado**, recortada), data de criação.
- `[NEW] lib/dados/eventos.dart` — registro só de acréscimo (`eventos.jsonl`): `lido`, `traduzido`, `favoritado`, `compartilhado` com data. "Lido" = viu ≥ 90% das páginas.
- `[NEW] lib/ui/perfil.dart` — cartões por faixa: **1, 7, 30, 365 dias e desde o início**.
- Testes com relógio falso (limites das faixas).

## Fase 6 — Senha do app — ✅ FEITA (app 1.8.0, 2026-11-29)

Como ficou: `lib/dados/seguranca.dart`, `lib/servicos/bloqueio.dart`, `lib/ui/bloqueio.dart`, seção nas
configurações. 30 mil iterações de PBKDF2 (~1 s num celular barato; o hash fica no Keystore e há espera
após erros). FLAG_SECURE só com a senha ligada (sem senha, capturas de tela continuam). MainActivity
virou FlutterFragmentActivity e os temas, AppCompat (exigências do local_auth).

Plano original:

- PIN/senha (hash PBKDF2 com sal, nunca em texto), biometria opcional (`local_auth`), bloquear ao voltar do segundo plano após N minutos, tela de bloqueio esconde o conteúdo nos "recentes" (`FLAG_SECURE`).
- Esqueceu a senha: só apagando os dados do app (avisado ao criar).
- Testes do hash e do fluxo de bloqueio.

## Fase 7 — Compartilhar e sincronizar entre pessoas — ✅ FEITA (app 1.9.0, 2026-11-29)

Como ficou: `lib/dados/pacote.dart`, `lib/servicos/compartilhar/{servidor,cliente}.dart`, `lib/ui/compartilhar.dart`.
Capítulo recebido que já existe aqui: só o conteúdo muda (nome, pasta e favorito daqui ficam). Capítulo
traduzindo neste aparelho não é trocado (aviso "tente depois"). Sincronia só quando o usuário pede.


Decidido: **A + B**, com **link** (pedido do usuário):
- **A. Pacote:** exportar capítulo/pasta como `.cbz`/`.zip` com metadados (`tradutor.json`); importar mantém pasta, ordem, favoritos.
- **B. Link na mesma Wi-Fi:** o app vira um servidor HTTP temporário e mostra **link + QR code**
  (`http://192.168.x.x:porta/c/<token>`). Quem recebe abre o link no app (sincroniza a pasta), no
  navegador (baixa o .cbz) ou no terminal: `curl -O <link>`. Token aleatório de uso limitado, expira
  ao fechar; só a mesma rede alcança. Sincronia: lista de capítulos com versão; baixa só o que mudou.
  - `[NEW] lib/servicos/compartilhar/servidor.dart` (dart:io HttpServer), `cliente.dart`, `[NEW] lib/ui/compartilhar.dart`; dependência `qr_flutter` + leitor de QR (`mobile_scanner`).
- **C. Link pela internet (experimental, fase 7b):** o protocolo **Magic Wormhole** faz exatamente
  isso (código curto tipo `7-guitarra-oceano`, criptografia ponta a ponta, servidores de retransmissão
  públicos, sem conta; o outro lado pode até usar `wormhole receive` no PC). Em Dart não há
  implementação madura: seria preciso empacotar a versão em Go (wormhole-william) para o Android.
  Fica para depois da fase 7, se a B não bastar. Serviços de "upload anônimo por link" foram
  descartados (privacidade e termos que proíbem esse tipo de conteúdo).
- Conflitos: o mais recente vence por capítulo; apagados vão para a lixeira do outro lado.

### Detalhamento (2026-11-29, aprovado)

**Identidade do capítulo.** `estado.json` ganha `id` (aleatório, 16 hex, criado ao importar ou na
1ª leitura de capítulo antigo) e `modificado` (segundos). `salvar()` atualiza `modificado`;
ao receber de outro aparelho grava o `modificado` de lá (os dois ficam iguais → não baixa de novo).

**Pacote = .cbz que qualquer leitor abre** (sem duplicar imagens):
```
0001.jpg 0002.jpg …            páginas traduzidas (o que os leitores mostram, como hoje)
tradutor.json                  versão do formato, id, nome, modificado, criado, cfg, pasta
                               (caminho de nomes+cores), favorito, páginas: k -> estado, dims,
                               arquivos, e quais 000N.jpg são os tiles da página k
tradutor/orig/<k>.img          originais (.img: leitores ignoram) → dá para refazer do outro lado
tradutor/ocr/<k>.json          OCR salvo (refazer sem ler de novo)
```
Pasta = `.zip` com um pacote .cbz por capítulo nas subpastas (como hoje). Ao compartilhar por
arquivo, o app pergunta: **pacote do app** (com originais, ~2× maior) ou **só as traduzidas** (.cbz de hoje).
Importar (botão "Novo capítulo" ou receber pelo link) reconhece `tradutor.json` e restaura tudo
pronto, sem traduzir de novo: pasta (recria ou reaproveita a de mesmo nome), favorito, ordem
das páginas, data de criação (ordem "em que adicionei"), OCR. Mesmo `id` já na biblioteca: o mais
recente (`modificado`) vence; o mais antigo é ignorado; o local mantém o nome.

**Link na Wi-Fi.** `HttpServer` em `0.0.0.0`, porta livre, token de 128 bits (comparação em tempo
constante); para ao sair da tela, após 30 min parado ou após 30 tokens errados.
```
GET /c/<token>            navegador (Accept: text/html): página com a lista e links .cbz/.zip
                          curl/outros: o arquivo (.cbz de 1 capítulo, .zip da pasta) — `curl -OJ <link>`
GET /c/<token>/lista.json capítulos {id, nome, modificado, pasta, favorito} + apagados {id, em}
GET /c/<token>/cap/<id>   pacote .cbz do capítulo (gerado na hora, guardado até fechar)
```
Receber no app: colar o link ou ler o QR → compara a lista com a biblioteca → baixa só o que é novo
ou mais recente (progresso, cancelar) → capítulos que estão na lixeira de lá e não mudaram aqui
depois disso vão para a lixeira daqui. IP mostrado: endereços IPv4 privados (Wi-Fi e roteador do
próprio celular). HTTP sem TLS: só a mesma rede alcança, o token protege; avisado na tela.

**Arquivos**
- `[NEW] app/lib/dados/pacote.dart` — `exportarPacote(cap, tmp, originais:)`, `lerPacote` /
  `importarPacote(bib, arquivo)` (um .cbz ou .zip de .cbz), `ResultadoImportacao` (novos, atualizados, ignorados)
- `[MODIFY] app/lib/dados/biblioteca.dart` — `Capitulo.id/modificado`; `exportarZipPasta(…, pacote:)`;
  `substituir` (troca o conteúdo mantendo o nome); `importar` desvia para o pacote quando há `tradutor.json`
- `[MODIFY] app/lib/dados/indice.dart` — `garantirCaminho([nomes/cores])` (recria/reaproveita pastas)
- `[NEW] app/lib/servicos/compartilhar/servidor.dart` — `ServidorCompartilhar` (rotas acima, enderecos())
- `[NEW] app/lib/servicos/compartilhar/cliente.dart` — `ClienteCompartilhar`: `lista`, `sincronizar` (progresso, cancelar)
- `[MODIFY] app/lib/servicos/processador.dart` — `receberPacote`, `sincronizar(link)`: cancela a tradução
  do capítulo que vai ser trocado; eventos `compartilhado`
- `[NEW] app/lib/ui/compartilhar.dart` — `TelaLink` (QR, link, copiar, instrução do curl, quem baixou,
  parar) e `TelaReceber` (colar/ler QR, lista do que vai mudar, progresso)
- `[MODIFY] app/lib/ui/inicio.dart` — compartilhar: "Arquivo (pacote)", "Arquivo (só traduzidas)",
  "Link na Wi-Fi"; menu: "Receber por link"
- `[MODIFY] app/pubspec.yaml` — `qr_flutter` (desenhar), `mobile_scanner` (ler; versão *unbundled*,
  modelo do Google Play Services, para não crescer o APK); 1.9.0+2900
- `[MODIFY] app/android/...` — permissão de câmera; regras do R8 se o `mobile_scanner` precisar;
  `scripts/conferir_apk.sh` confere as classes do leitor de QR
- `[NEW] app/test/compartilhar_test.dart` — pacote ida e volta (pasta, favorito, ordem, OCR, tiles, nada
  retraduzido), mesmo id mais novo/mais velho, lixeira do outro lado, servidor real no loopback
  (token errado = 404, HTML p/ navegador, .cbz p/ curl, lista.json), sincronizar duas bibliotecas
- Docs: CLAUDE.md (árvore), CHANGELOG, README (como usar o link/curl), task.md

**Fora desta fase:** Magic Wormhole pela internet (7b); sincronia automática em segundo plano
(o celular que compartilha precisa estar com a tela de link aberta).

Aviso: compartilhar mangá traduzido entre pessoas envolve direitos autorais; o app só move arquivos que o usuário já tem (sem catálogo público).

## Fase 8 — Logo e visual (temas, grade/lista, navegação) — ✅ FEITA (app 2.0.0, 2026-11-29)

Como ficou: logo em `scripts/gerar_icone.py` (gera vetores, PNGs e `docs/logo.*`); `dados/aparencia.dart`,
`ui/{tema,casa,logo,aparencia}.dart`, `ui/biblioteca/grade.dart`. Mudanças em relação ao plano: "Novo
capítulo" não ficou em passos, e sim com o essencial em cima e "Mais opções" recolhido (menos toques). A cor
do papel de parede (Android 12) ficou de fora para não adicionar uma dependência. Logo e "Sobre" usam as
licenças do Flutter (showLicensePage).

**Princípios (pesquisa 2026-11: Material 3, guias de navegação do Android, leitores como Mihon/Yōkai/Kahon):**
1. *A capa é o conteúdo*: a grade mostra as páginas, não cartões; texto só nome + 1 linha de estado.
2. *Uma ação principal por tela* (botão grande "Adicionar"); o resto em menus/folhas (divulgação progressiva:
   opções avançadas aparecem quando fazem sentido, ex.: "Personalizar" dentro de Aparência).
3. *Navegação de 3–5 destinos iguais embaixo*, com rótulo e ícone único (guia do Android).
4. *Estado vazio ensina*: diz o que fazer e oferece o botão para fazer.
5. *Leitor some*: barras escondidas ao ler (como o Kahon), um toque traz de volta.
6. *Cor com função*: superfícies tonais do Material 3; destaque só no que é tocável ou importa; contraste AA.
7. *Menos texto, verbos claros*: botões dizem a ação ("Traduzir", "Receber"), avisos trazem a solução.

Pedido do usuário (2026-11-29): logo de **livro abrindo com 3 folhas, cada uma com um símbolo comum
de uma língua**; biblioteca em **grade e em lista** (a pessoa escolhe); **vários temas prontos** e
personalização até certo ponto.

**Logo**
- Livro aberto visto de frente, 3 folhas em leque saindo da lombada; em cada folha um símbolo:
  **あ** (japonês), **한** (coreano), **中** (chinês); fundo escuro com a cor de destaque do tema padrão.
  Letras convertidas em contorno (fontTools + Noto Sans CJK, licença OFL) — o ícone não depende de fonte.
- Ícone adaptável do Android (`mipmap-anydpi-v26`: frente em vetor + fundo) + PNGs para Android 7
  (mdpi…xxxhdpi) + ícone monocromático (Android 13, "ícones temáticos"). Gerados por um script
  (`scripts/gerar_icone.py`), não à mão.
- **Animação no app** (`ui/logo.dart`, CustomPainter): as 3 folhas passam uma a uma (あ → 한 → 中) e
  o livro fecha mostrando **A** (a tradução). Aparece na abertura do app enquanto a biblioteca carrega,
  na biblioteca vazia e em "Sobre". Respeita "remover animações" do Android.

**Temas** (`dados/aparencia.dart` + `ui/tema.dart`, salvo em `aparencia.json`)
- Presets: Escuro + rosa (atual), Escuro + roxo, Azul + branco (claro), Escuro + branco (monocromático),
  Laranja + preto/cinza, Verde + escuro, AMOLED (preto puro, economiza bateria). Cada um = fundo,
  superfície, destaque, claro/escuro.
- Personalizar (por cima do preset): **cor de destaque** (paleta de 12 + "a do papel de parede" no
  Android 12+), **fundo** (claro / escuro / preto puro / seguir o celular), **cantos** (retos/arredondados)
  e **tamanho do texto da interface** (90–130%). Pré-visualização ao vivo; botão "voltar ao preset".
- Tudo derivado de um `ColorScheme` (Material 3): nenhuma cor fixa espalhada pelas telas (as cores fixas
  de hoje — amber, redAccent, 0xFF111111 — viram cores do tema: aviso, erro, fundo).

**Biblioteca** (`ui/inicio.dart`, partes novas em `ui/biblioteca/`)
- **Grade** (capas 2/3/4 por linha conforme a largura) e **lista** (miniatura maior); botão na barra
  alterna e o app lembra. Na capa: barra de progresso da tradução, selo de estado (traduzindo, falha,
  alerta), estrela de favorito; pasta = capa com a cor da pasta e a contagem.
- **Navegação embaixo** (NavigationBar): Biblioteca · Favoritos · Perfil · Ajustes. O menu ⋮ fica só com
  o que é da pasta (nova pasta, ordenar, compartilhar por link, receber, lixeira, apagar todos).
- Biblioteca vazia: logo animado + "Adicionar capítulo" + "Receber de outro aparelho" + formatos aceitos.
- "Novo capítulo" em passos claros (1. idiomas  2. tradutor e estilo  3. escolher arquivos), com ícones
  e o resumo do que foi escolhido; mantém a última configuração.

**Leitor e outras telas**
- Leitor: toque na página esconde/mostra as barras (tela cheia), indicador "página 3 de 20", barra de
  progresso fina; o resto igual.
- Ajustes em seções com ícones (Aparência nova no topo, Tradutor, Idiomas, Senha, Armazenamento, Sobre).
- Textos e botões revisados para dizer o que fazem (ex.: "Compartilhar" → folha com as 3 opções já
  explicadas; avisos com ação).

**Arquivos**
- `[NEW] scripts/gerar_icone.py` — desenha o ícone (SVG + PNGs + vetor do Android) a partir das fontes Noto
- `[NEW/MODIFY] app/android/app/src/main/res/mipmap-*/ic_launcher*.png`, `mipmap-anydpi-v26/ic_launcher.xml`,
  `drawable/ic_launcher_foreground.xml`, `ic_launcher_monochrome.xml`, `values/cores_icone.xml`
- `[NEW] app/assets/logo/logo.svg` (para README e "Sobre")
- `[NEW] app/lib/dados/aparencia.dart` — Aparencia (preset, destaque, fundo, cantos, escala, grade/lista), presets
- `[NEW] app/lib/ui/tema.dart` — Aparencia → ThemeData; `[NEW] app/lib/ui/aparencia.dart` — tela de temas
- `[NEW] app/lib/ui/logo.dart` — logo animado; `[NEW] app/lib/ui/biblioteca/grade.dart` — itens em grade e lista
- `[MODIFY] app/lib/main.dart` (tema, navegação, abertura), `ui/inicio.dart`, `ui/leitor.dart`, `ui/config.dart`,
  `ui/perfil.dart`, `ui/compartilhar.dart`, `ui/biblioteca/*.dart` (cores do tema)
- `[NEW] app/test/aparencia_test.dart` — presets/salvar/carregar, contraste mínimo (WCAG AA) de todo preset e
  de toda cor de destaque, grade ↔ lista lembrada, navegação; os testes de tela atuais continuam passando
- Docs: CLAUDE.md (árvore + regra "cores só do tema"), CHANGELOG, README (logo), versão 2.0.0

**Fora desta fase:** escolher uma fonte para a interface (fica a do sistema); ícone animado na tela de
abertura do Android 12 (o sistema só aceita vetor animado; fica a animação dentro do app).

---

## Decisões (2026-11-29)
1. Sincronia: pacote + link na Wi-Fi (curl/navegador/app); Magic Wormhole pela internet como 7b.
2. Reconstrução: só algoritmos no aparelho (PatchMatch + borrão guiado), sem modelo de IA.
3. Tradutores: DeepL, LibreTranslate e, pela pesquisa, Groq, Microsoft e Gemini.
4. Ordem: 1 → 2 → 3 → 4 → 5 → 6 → 7.

## Fontes (limites dos tradutores e Wormhole, consultadas em 2026-11)
- DeepL API Free: https://developers.deepl.com/docs/es/resources/usage-limits
- Microsoft Translator F0: https://azure.microsoft.com/pricing/details/translator/
- Groq (limites por modelo): https://benchlm.ai/free-tier/groq , https://console.groq.com/docs/rate-limits
- Gemini: https://ai.google.dev/gemini-api/docs/rate-limits
- Magic Wormhole (ecossistema): https://magic-wormhole.readthedocs.io/en/latest/ecosystem.html
