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
