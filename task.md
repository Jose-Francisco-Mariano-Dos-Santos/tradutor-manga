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

Detecção e encaixe (precisa de páginas reais com texto fora de balão):
- [ ] Classificar `arte`/`liso` também por densidade de bordas e variância local
- [ ] Tipo `caixa` (legenda em retângulo fechado)
- [x] Agrupar legendas/narração por alinhamento (juntarColunasAlinhadas; página real)
- [ ] Encaixe fora de balão: posição livre perto do original (mapa de espaço calmo), contorno, caixa semitransparente opcional
- [ ] Testes com páginas reais + `scripts/testar.sh`, release, docs, commit
