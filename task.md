# Fase 2 — Texto fora de balão: detecção, limpeza e encaixe (checklist)

Reconstrução (não depende de páginas reais):
- [x] `lib/nucleo/reconstruir.dart` — `difundir` (borrão guiado, pirâmide) e `patchMatch` (multiescala)
- [x] `reconstruir` (imagem.dart) escolhe por região: textura → difundir (anel liso) → PatchMatch → TELEA
- [x] Testes sintéticos: degradê, listras/diagonal, sem fonte (cai no TELEA); erro < limiar e < TELEA simples
- [x] Benchmark AOT (PC: frase 70 ms, onomatopeia 210 ms) (tempo por página no `tool/bench.dart`)

Correções do capítulo real "texto fora dos baloes" (2 páginas japonesas, criado como zh-tw):
- [x] Idioma trocado: escritaProvavel + alerta no leitor + "Idioma original…" (mudarIdioma)
- [x] Página pequena (< 600 px): alerta
- [x] Texto fora do balão grande demais: tetoPelaArea (fatorAreaFora 1.6)
- [x] Release 1.4.1

Colisão de textos (capítulo real "texto fora do balo 3", página 1):
- [x] Encaixe em sequência sem sobrepor (_semColisoes), bloco inteiro bloqueado
- [x] Degradê: área aberta quando a original espremeria; sem balão extra fora de balão
- [x] Diagnóstico --plano no tool/grupos.dart; conferido nas 5 páginas reais (0 colisões)
- [x] Release 1.4.2

Detecção e encaixe (precisa de páginas reais com texto fora de balão):
- [ ] Classificar `arte`/`liso` também por densidade de bordas e variância local
- [ ] Tipo `caixa` (legenda em retângulo fechado)
- [x] Agrupar legendas/narração por alinhamento (juntarColunasAlinhadas; página real)
- [ ] Encaixe fora de balão: mapa de espaço calmo (poucas bordas) e caixa semitransparente opcional (posição livre e contorno já feitos)
- [ ] Testes com páginas reais + `scripts/testar.sh`, release, docs, commit
