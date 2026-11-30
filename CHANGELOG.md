# Histórico de versões

## App 2.1.1 (versionCode 3002) — 2026-11-29

### Mais rápido
- Análise da página ~2x mais rápida e limpeza/encaixe ~40% mais rápidos (as
  contas são feitas só em volta de cada balão, não na janela inteira), com o
  resultado idêntico ao de antes.

### Corrigido
- "Refazer" com o capítulo ainda traduzindo fazia uma página virar falha.
- "Refazer" tocado enquanto a página estava sendo gravada era ignorado.
- Tiras de webtoon gigantes não abrem mais várias ao mesmo tempo (o app podia
  fechar por falta de memória em celular simples).

## App 2.1.0 (versionCode 3001) e script — 2026-11-29

### Novo (fase 9: imagem ruim, balão cortado, velocidade)
- **Lê imagem de baixa qualidade**: a escala da leitura agora vem do tamanho
  da letra (o leitor do Google precisa de ~24 px em coreano/japonês/chinês).
  Letra miúda é ampliada até 2x e lida de novo; o app guarda o tamanho da
  letra do capítulo e as páginas seguintes já abrem na escala certa. Página
  boa continua igual (não paga nada a mais).
- **Repescagem**: o que a 1ª leitura perdeu ou leu como lixo (texto colorido,
  branco no preto, pouco contraste) é relido como texto preto no branco e
  ampliado 2–3x, numa chamada só por página. No script, essa técnica levou a
  leitura de 64% para 77% (texto colorido: de 0% para ~85%).
- **Balão cortado entre duas páginas** (webtoon fatiado): as duas metades vão
  juntas ao tradutor como uma frase e a tradução é repartida entre as páginas.
  Também no script (linha de comando e site).
- **Mais rápido com tradutor online**: cada trilha trabalha em 2 páginas; enquanto
  uma espera a internet ou a leitura, a outra usa o processador (mesma memória).
- Tempo por etapa (abrir, ler, repescar, analisar, traduzir, desenhar, gravar)
  medido no teste do aparelho.

### Observações
- Capítulos já traduzidos só ganham a leitura nova com "Refazer" (a leitura
  antiga fica guardada de propósito).
- O cache de traduções mudou de versão (as frases emendadas são novas).

## App 2.0.0 (versionCode 3000) — 2026-11-29

### Novo (fase 8: logo e visual)
- **Logo**: livro aberto com três folhas — **あ** (japonês), **한** (coreano) e
  **中** (chinês). Ícone adaptável do Android, com versão monocromática para os
  ícones temáticos do Android 13. Dentro do app o logo é animado: as folhas
  passam uma a uma e o livro termina mostrando **A**, a tradução. Ele aparece
  na abertura, na biblioteca vazia e em Ajustes › Sobre.
- **Temas** (Ajustes › Aparência): Escuro + rosa, Escuro + roxo, Azul + branco,
  Escuro + branco, Laranja + cinza, Verde + escuro, AMOLED (preto puro) e
  Papel. Dá para personalizar por cima: cor de destaque (12 opções), fundo
  (claro, escuro, preto puro ou seguir o celular), cantos retos e tamanho do
  texto (90–130%), com pré-visualização. Toda combinação passa no teste de
  contraste (WCAG AA): a cor de destaque é ajustada sozinha se ficar ilegível.
- **Biblioteca em grade ou lista** (botão na barra; o app lembra): capa
  grande, selo de estado (traduzindo, falha, atenção), estrela e barra de
  progresso na capa.
- **Navegação embaixo**: Biblioteca · Favoritos · Perfil · Ajustes. O menu ⋮
  ficou só com o que é da pasta.
- **Biblioteca vazia** explica o que fazer e tem os botões "Adicionar
  capítulo" e "Receber de outro aparelho".
- **Novo capítulo** mais simples: idiomas e nome em cima; tradutor, estilo,
  onomatopeias e ordem em "Mais opções", com o resumo do que está escolhido.
- **Leitor**: um toque na página esconde as barras (tela cheia);
  "Página X de Y" embaixo.
- **Ajustes** em seções com ícones (Aparência, Tradução, Segurança,
  Armazenamento, Sobre com as licenças).
- Abertura sem o clarão branco: fundo escuro com o ícone.

## App 1.9.0 (versionCode 2900) — 2026-11-29

### Novo (fase 7: compartilhar entre pessoas)
- **Link na Wi-Fi**: segure o dedo nos capítulos/pastas › compartilhar › Link na
  Wi-Fi (ou menu › Compartilhar tudo por link). O app mostra um **QR code** e o
  link `http://192.168.x.x:porta/c/<token>`, que funciona enquanto a tela estiver
  aberta (para sozinho após 30 min sem uso ou 30 tentativas com link errado).
  - Outro celular com o app: menu › **Receber por link** (lê o QR ou cola o link):
    baixa só o que é novo ou mudou, com pastas e favoritos; o que foi apagado lá
    vai para a lixeira daqui. Mesmo capítulo dos dois lados: o mais recente vence.
  - Navegador: página com os .cbz para baixar. Terminal: `curl -OJ <link>`.
- **Pacote do app**: compartilhar como "Arquivo do app" gera um .cbz que
  qualquer leitor abre e que, importado no app (Novo capítulo), volta pronto —
  sem traduzir de novo, com originais (dá para refazer), OCR, pasta, favorito e
  ordem. "Só as páginas traduzidas" continua gerando o .cbz menor de antes.
- Leitor de QR pelo Google Play Services (o APK cresce pouco); pede a câmera só
  na hora de ler.

## App 1.8.0 (versionCode 2800) — 2026-11-29

### Novo (fase 6: senha do app)
- **Senha ou PIN** (Configurações › Senha do app): pedida ao abrir e ao voltar
  para o app (na hora, ou depois de 1, 5 ou 15 minutos). Escolher arquivos e
  compartilhar não contam como "sair".
- **Digital** opcional (confirma que funciona antes de ligar).
- Com a senha ligada, o conteúdo **some dos apps recentes** (e o app não
  aceita captura de tela; dá para desligar).
- Só um hash (PBKDF2-SHA256 com sal) fica guardado, no cofre do Android.
  Depois de 5 erros seguidos, espera de 30 s que dobra a cada erro (fechar o
  app não zera). Esqueceu a senha: só apagando os dados do app — avisado ao
  criar.

## App 1.7.0 (versionCode 2700) — 2026-11-29

### Novo (fase 5: perfil e estatísticas)
- **Perfil** (menu › Perfil e estatísticas): nome, descrição e foto (PNG, JPG,
  e GIF/WebP animados, que continuam animados), recortada em círculo; data
  de criação.
- **Números por faixa** — hoje, 7 dias, 30 dias, 1 ano e desde o início:
  capítulos e páginas lidos, capítulos e páginas traduzidos, favoritados e
  compartilhados. "Lido" = viu pelo menos 90% das páginas (conta uma vez).
- O registro fica num arquivo só de acréscimo (`eventos.jsonl`): gravar é
  uma linha, e um app fechado no meio não estraga o histórico.

## App 1.6.0 (versionCode 2600) — 2026-11-29

### Novo (fase 4: mais formatos)
- Importa **.pdf**, **.epub**, **.tar**/**.cbt** e **.tar.gz**/**.tgz**/**.tar.bz2**/**.tar.xz**,
  além de imagens, .zip e .cbz. Os compactados são lidos em fluxo (um arquivo
  de centenas de MB não fica inteiro na memória).
- PDF: uma imagem por página, na ordem das páginas — JPEG como está, ou PNG
  montado a partir de imagens comprimidas (cinza, colorida, com paleta, CMYK e
  fax preto e branco de escaneamento). Conferido com PDFs gerados por Pillow,
  mutool e Ghostscript: as páginas saem idênticas, pixel a pixel. PDF só de
  texto, ou maior que 200 MB, dá uma mensagem clara.
- **.rar/.cbr** e **.7z/.cb7**: mensagem pedindo para converter para .zip/.cbz
  (não há leitor livre confiável no Flutter). Junto com outros arquivos, o
  capítulo é criado e um alerta diz o que ficou de fora.

## App 1.5.0 (versionCode 2500) — 2026-11-29

### Novo (fase 3: biblioteca)
- **Pastas** com nome, cor e capa (imagem escolhida ou a 1ª página do 1º
  capítulo), uma dentro da outra; o caminho aparece no topo
  ("Biblioteca › Série › Volume 1"). "Novo capítulo" dentro de uma pasta já
  cria nela; anterior/próximo no leitor ficam na mesma pasta.
- **Segurar o dedo** num capítulo ou pasta abre a seleção: apagar, mover,
  favoritar e compartilhar (capítulo = .cbz; pasta = .zip com as subpastas e
  um .cbz por capítulo), sem abrir o capítulo.
- **Favoritos** (estrela) e filtro só de favoritos; **busca** por nome em
  todas as pastas.
- **Lixeira**: apagar (inclusive "Apagar todos…" e o apagar do leitor) manda
  para a lixeira, que guarda 30 dias; dá para restaurar ou apagar de vez.
  Capítulo apagado no meio da tradução para; restaurado, continua.
- Capítulos de antes desta versão aparecem na raiz da biblioteca (nada muda
  no disco: as pastas são só um índice, mover é instantâneo).

## App 1.4.2 (versionCode 2402) — 2026-11-29

### Corrigido
- **Textos fora de balão um em cima do outro.** Cada tradução era encaixada
  sozinha, sem saber onde as vizinhas ficaram. Na página real do capítulo de
  teste, "俺たち勇者は…" e "異界を滅ぼすことが…" se sobrepunham, e o título
  (que o OCR leu em 2 pedaços) também. Agora o encaixe é feito em sequência:
  balões primeiro, depois cada texto solto evita o bloco inteiro dos que já
  foram desenhados e o lugar original dos que faltam; se não couber, a letra
  diminui aos poucos até o mínimo legível.
- **Letra minúscula num "balão" inventado** em narração sobre fundo em degradê
  (9 px na mesma página): a área permitida era só a faixa de cor uniforme.
  Agora usa a área aberta em volta quando a faixa espremeria o texto (9 → 25 px)
  e não desenha balão extra fora de balão.
- Mesma causa, mesma página: texto em coluna estreita com 11 px (agora 29 px).

### Diagnóstico
- `tool/grupos.dart … --plano` lista onde cada texto ficou e as colisões.

## App 1.4.1 (versionCode 2401) — 2026-11-29

Fase 2 (parte 1) + correções do capítulo de teste "texto fora dos balões".

### Corrigido
- **Capítulo criado com o idioma errado lia quase nada.** Um capítulo japonês
  marcado como Chinês tradicional passava pelo OCR chinês, que não lê kana
  (はい, それでは...): de 11 linhas, saíam 2. Agora o app reconhece a escrita
  lida (kana = japonês, hangul = coreano) e mostra no leitor um alerta com a
  solução; o novo **⋮ › Idioma original…** troca o idioma e lê tudo de novo.
  Medido no celular com a página real: OCR japonês leu as 11 linhas.
- **Texto fora do balão grande demais.** Uma coluna vertical de 31x196 px virava
  um bloco de letra 33 px sobre o desenho; agora a tradução fica no máximo
  ~2x a área do original (na página real: letra de 31 para 22 px).
- **Narração em colunas cortada em pedaços.** Colunas alinhadas e encostadas
  ("勇者アレクシアは / カルロと幸せな家庭を / 築いたという") viravam grupos
  separados e cada pedaço era traduzido sem o resto da frase; agora são uma fala.
- Página pequena demais (menos de 600 px de largura) mostra um alerta: o texto
  fica com ~8 px e nenhum OCR lê (medido: 400 px não leu nada nem ampliada).

### Novo
- **Reconstrução do fundo** onde o texto sai de cima do desenho: PatchMatch
  (copia retalhos parecidos da vizinhança) em desenho e textura; borrão guiado
  em degradê/céu; retícula continua ladrilhada. Antes: mancha lisa do TELEA.

## App 1.4.0 (versionCode 2400) e script — 2026-11-29

### Novo
- **Escolha do tradutor** (Configurações › Tradutor): Groq (IA), DeepL,
  Microsoft Translator, Gemini (IA) e LibreTranslate, além do ML Kit no aparelho.
  Ligue os que quiser, cole a chave grátis de cada um e ponha na ordem; o
  botão "Testar" confere a chave (no DeepL mostra também o consumo do mês).
- Os online recebem **a página inteira num pedido**, na ordem de leitura, com as
  falas anteriores do capítulo como contexto (nomes e tom se mantêm). Groq e
  Gemini devolvem as falas numeradas; uma que faltar é refeita sozinha.
- **Reserva automática:** sem internet, cota esgotada ou chave inválida, as
  falas passam para o próximo tradutor da lista e, por último, para o do
  aparelho. O aviso diz o que aconteceu ("Groq: sem internet → usando DeepL").
- "Novo capítulo" escolhe o tradutor do capítulo (padrão = o 1º da lista).
- As chaves ficam só no cofre do aparelho (Keystore do Android), nunca nos
  capítulos, no .cbz ou nos arquivos do app.
- Script: `--tradutor deepl` com a chave em `DEEPL_KEY` (sem cota, cai nos grátis).

### Mudou
- Cache de traduções separado por tradutor (`versaoCache` 3): traduções do
  ML Kit não tomam o lugar das da IA.

## App 1.3.0 (versionCode 2300) e script — 2026-11-29

### Corrigido
- **Páginas desordenadas ao enviar um capítulo como várias imagens.** Sites
  dão nomes aleatórios (UUID) às imagens e a ordem pelo nome as embaralhava
  (num capítulo real, a página de título ia para a posição 5). Agora a ordem
  **automática** usa o nome só quando ele tem número de página; senão a **hora
  do download**; senão a **ordem em que você escolheu**. Testado com o seletor
  real do Android e os nomes/horas de um capítulo real.
- `.cbz` com nomes aleatórios mantém a ordem do próprio arquivo.

### Novo
- "Ordem das páginas" ao criar o capítulo (app e site) e "Ordem das páginas…"
  no leitor do app, que reordena um capítulo já importado sem traduzir de novo.
- Seletor de arquivos próprio no Android: lê a hora real do download (o
  seletor genérico copiava o arquivo e essa hora se perdia).

## App 1.2.0 (versionCode 2200) e script — 2026-11-28

### Corrigido
- **Tradução palavra por palavra** em falas com pontuação de scanlation:
  "Where am I?.." virava "Onde eu sou?" (agora "Onde estou?"). O "?.."/"!." e o
  "~" saem antes de traduzir; o "~" do fim volta depois. Medido no celular com
  o tradutor real; o teste de integração confere essa frase.
- **Erros do OCR em inglês** chegavam ao tradutor ("difpicult", "bepore",
  "wretehed", "Ilike", "I'UE"...). Corretor conservador com lista de palavras:
  26 de 507 linhas de um capítulo real corrigidas, nenhuma estragada.
- Traduções feitas antes da correção não voltam do cache.
- **Ordem dos capítulos no site:** o capítulo que terminava de processar por
  último subia para o topo (a lista usava a modificação da pasta).

### Novo
- Ordenar capítulos, no site e no app: **automática** (obra + número do
  capítulo), **nome do arquivo** (ordem natural) ou **ordem em que adicionei**.
  A escolha fica salva e o anterior/próximo do leitor segue a mesma ordem.

## App 1.1.0 (versionCode 2100) — 2026-11-28

### Corrigido
- **Tradução não funcionava no APK instalado** e a tela de configurações dizia
  que os idiomas estavam indisponíveis. O R8 (otimizador do build release)
  removia classes do ML Kit criadas por reflexão e o plugin de tradução nem se
  registrava. Regras de *keep* adicionadas; o teste de integração agora roda
  com o R8 ligado e `scripts/conferir_apk.sh` barra um APK com esse defeito.
- Configurações mostram o motivo real do erro (e "Tentar de novo"); inglês
  aparece como embutido, sem o botão "Remover" que não fazia nada.
- Falha de OCR era marcada como falha de tradução.
- Apagar um capítulo durante o processamento podia recriar a pasta dele.
- "Refazer" durante o processamento deixava páginas pendentes com o capítulo
  marcado como pronto.
- APK único era recusado como "downgrade" por cima do APK de 64 bits.

### Melhorado
- Cache de traduções só de acréscimo (não reescreve o arquivo todo na thread da interface).
- Tela e esteira compartilham o mesmo estado do capítulo (menos leituras de disco).
- APK único menor (sem bibliotecas x86): 134 → 105 MB.
- Testes de integração usam um app separado (`…tradutor_manga.teste`).

## App 1.0.0 (versionCode 2001) — 2026-11-28
- Primeira versão: OCR e tradução no aparelho (ML Kit), motor da página
  portado do script v3.6, texto desenhado na GPU, leitor, .zip/.cbz.
- **Defeito conhecido:** tradução quebrada no APK release (corrigido na 1.1.0).

## Script 3.6 — 2026-11-28
- Parte de imagem 6–11x mais rápida; retícula não vira mais "balão";
  onomatopeia fora de balão tratada como texto na arte; `.cbz` com as partes
  de webtoon em ordem; caixa do OCR fora da página não derruba a página.

## Script 3.5
- Tolerância a erros (Termux, iSH, a-Shell), texto pequeno, onomatopeias,
  limpeza do texto antes de traduzir. Detalhes em `docs/historico/`.

## Script 3.4
- Versão original.
