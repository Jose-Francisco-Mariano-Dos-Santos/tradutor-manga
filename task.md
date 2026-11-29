# Fase 6 — Senha do app (checklist) — concluída (app 1.8.0)

- [x] `lib/dados/seguranca.dart` — PBKDF2-SHA256 + sal no cofre, espera crescente após 5 erros (persistente)
- [x] `lib/servicos/bloqueio.dart` — ao abrir / ao voltar após N min, semBloquear (seletor, compartilhar), biometria, FLAG_SECURE
- [x] `lib/ui/bloqueio.dart` — Porteiro por cima de todas as telas (Overlay próprio), TelaBloqueio
- [x] Configurações: criar (aviso de esquecer), trocar, tirar, minutos, digital, esconder nos recentes
- [x] Android: FlutterFragmentActivity, temas AppCompat, canal tradutor/janela
- [x] Testes (`seguranca_test.dart`, 9) — o da tela achou o defeito do Overlay (falha sem a correção)
- [x] testar.sh, release, docs, commit + tag
- [ ] No celular: digital, FLAG_SECURE e o tema AppCompat (precisa de licença para usar o aparelho)

# Fase 5 — Perfil e estatísticas (checklist) — concluída (app 1.7.0)

- [x] `lib/dados/perfil.dart` — Perfil (nome, descrição, foto, criado) e Eventos (eventos.jsonl, resumo por faixa)
- [x] Esteira: traduzido (uma vez), favoritado, compartilhado; leitor: lido = 90% das páginas vistas
- [x] `lib/ui/perfil.dart` — foto em círculo (animada), editar, faixas 1/7/30/365/tudo
- [x] Testes com relógio falso (limites das faixas), registro, tela (`perfil_test.dart`, 5)
- [x] testar.sh, release, docs, commit + tag

# Fase 4 — Mais formatos de entrada (checklist) — concluída (app 1.6.0)

- [x] `lib/dados/pdf.dart` — imagens do PDF em Dart puro (árvore de páginas, objstm, JPEG/Flate/hex/A85, paleta, CMYK)
- [x] `lib/dados/ccitt.dart` — fax G4 e G3 1D (idêntico à libtiff, pixel a pixel)
- [x] `biblioteca.dart` — .epub, .tar/.cbt, .tar.gz/.tgz/.tar.bz2/.tar.xz em fluxo; .rar/.7z e PDF sem imagem = mensagem
- [x] Seletores (Android e PC) aceitam os tipos novos; tela mostra a mensagem
- [x] Testes: `formatos_test.dart` (15) + PDFs reais (Pillow, mutool, Ghostscript) conferidos pixel a pixel
- [x] testar.sh, release, docs, commit + tag

# Fase 3 — Biblioteca: pastas, favoritos, lixeira, seleção (checklist) — concluída (app 1.5.0)

- [x] `lib/dados/indice.dart` — Pasta (nome, cor, capa, pai), Indice em `biblioteca.json`: pastas aninhadas,
      capítulo → pasta/favorito/apagadoEm; migração (capítulos atuais na raiz); mover bloqueia pasta dentro de si
- [x] `biblioteca.dart` — índice, visíveis/lixeira, capa da pasta, `.zip` da pasta (subpastas, um .cbz por capítulo)
- [x] `processador.dart` — paraLixeira (cancela tradução), restaurar, esvaziar, purga de 30 dias ao iniciar
- [x] UI `inicio.dart` — pastas + capítulos da pasta atual, caminho, busca, filtro de favoritos, estrela
- [x] Segurar o dedo → seleção: apagar (lixeira), mover, favoritar, compartilhar (.cbz / .zip)
- [x] `lib/ui/biblioteca/pasta.dart` (nova/editar: nome, cor, capa; escolher destino) e `lixeira.dart`
- [x] Menu: "Apagar todos" (vai para a lixeira, com confirmação), Lixeira
- [x] Leitor: anterior/próximo dentro da mesma pasta
- [x] Testes: índice (aninhamento, mover para dentro de si, lixeira, migração, 30 dias) + widget (segurar → selecionar → apagar)
- [x] `scripts/testar.sh`, release, docs, commit + tag
