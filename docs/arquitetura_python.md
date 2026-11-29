# Arquitetura — tradutor_manga.py (v3.6)

> Próximo passo do projeto: app Flutter em `app/`. Ver `implementation_plan.md`.
> Histórico: `implementation_plan_v3.5_concluido.md` e `task_v3.5_concluido.md` (revisão do script, concluída).

Arquivo único. Pipeline por página (`Motor._processar`):

1. **OCR** (`LeitorLocal` = EasyOCR | `LeitorNuvem` = OCR.space) → `Linha`s; cache em `CacheOCR`.
   - Letra pequena: `LeitorLocal._readtext` (min_size=8, mag_ratio por largura); nuvem manda `scale=true`
     e amplia páginas < 800 px (`LIMITE_AMPLIAR`); coordenadas divididas de volta pelo fator.
   - `_Repescagem` relê ampliado o que ficou de fora (`regioes_suspeitas`).
2. **filtrar_ruido → agrupar** → `Grupo` com tipo `balao` | `liso` | `arte`.
3. **montar_original** (+ `limpar_ocr`) → texto de cada grupo.
4. **Onomatopeias**: `traduzir_sfx` (dicionários `_SFX_*`, valores (pt, en, es); `""` = manter original).
   Política `Motor.sfx` (`--sfx`/`TRADUTOR_SFX`): auto | traduzir | manter. Arte desconhecida curta
   (`parece_frase` falso) é descartada → original intacto.
5. **Tradutor.traduzir**: falas e frases de arte em lotes separados; `_suspeita` refaz linha que escorregou.
6. **Tamanho**: `Linha.corpo` usa `altura_estimada` (divide caixa que juntou várias linhas).
   Teto sempre ativo em `_processar`: fala ≤ min(W/22, 1.35×mediana); arte ≤ min(W/10, 3×mediana).
7. **limpar_grupo**: balão/liso pinta chapado só se o fundo for liso de verdade (retícula → `reconstruir`).
   Arte apaga só `g.tinta` (máscara fina de `tinta_sobre_arte`; `None` = retângulo justo).
   `reconstruir` trabalha só no recorte da máscara (rápido sem OpenCV).
8. **_planejar / Diagramador.encaixar**: se não couber, tenta smin×0.7 antes da elipse extra;
   a elipse é removida se cruzar a caixa de outro grupo (`self._caixas`).
9. **desenhar**.

Tolerância a erros: limpar/planejar por grupo em try (restaura a janela); `MemoryError` → reduz a página
para 1100 px; `cmd_traduzir` e `Trabalhador` não morrem por uma página.

Plataformas: `plataforma()` → termux | ish | ashell | pc. `tem_subprocess()` falso no a-Shell
(`_rodar` usa runpy p/ pip, `_tem_modulo` usa find_spec). Celular → servidor em 127.0.0.1.

Ao mexer: performance importa (roda em celular). Evitar laços Python por pixel; usar numpy/`propagar`.

## v3.6 — velocidade e defeitos (revisão de 2026-11-28)

Medido no PC (Ryzen 7 7735HS), OCR/tradução simulados, ver `tradutor_manga_v3.5_backup.py` p/ comparar:

| Caso | v3.5 | v3.6 só numpy | v3.6 + SciPy | v3.6 + OpenCV |
|---|---|---|---|---|
| Página 800×1500 (6 balões) | 1,9 s | 0,34 s | 0,21 s | 0,18 s |
| Página 800×3000 (12 grupos, retícula) | 4,4 s | 0,73 s | 0,46 s | 0,41 s |
| Webtoon 800×20000 | 36 s | 5,1 s | — | 2,8 s |

Celular de até R$ 700 (Helio G85/G81/Unisoc T606) ≈ 5–7× mais lento que este PC por núcleo.

Mudanças (todas com teste de equivalência quando a troca era só de velocidade):
- `_rotulos`: componentes conectados em C (OpenCV, senão SciPy, senão o laço numpy). `TRADUTOR_SO_NUMPY=1` força o numpy.
- `propagar`, `preencher_buracos`: só dentro da caixa da máscara. `estrutura`: só perto do texto, por aglomerado (`_cortes_xy`) — resultado idêntico.
- `inundar(so_fechada=True)` (só `detectar_balao`): 1º em meia resolução; se vazar até a beirada devolve `VAZOU`.
- `dist_cor`: distância de cor canal a canal (o `.max(axis=2)` era o maior custo); calculada uma vez por linha.
- Diagramação: `quebrar` com pilha, nº mínimo de linhas em `tentar`, `encaixar` para quando já tem a nota máxima e não repete a lista igual.
- **Defeito:** quadro de retícula virava "balão" gigante e era pintado chapado → `_furos_espalhados`.
- **Defeito:** onomatopeia do dicionário fora de balão em fundo quase liso ficava com as letras originais em volta → vira `arte` (apaga letra + contorno, reconstrói o fundo).
- **Defeito:** `.cbz` com as partes do webtoon fora de ordem (`001-2` antes de `001`) → `chave_arquivo_pagina`.
- **Defeito:** linha de OCR fora da página derrubava a página → `filtrar_ruido` recorta.
- Pré-leitura em bloco só p/ OCR na nuvem (`junta_paginas`); reaproveita a imagem aberta e o hash (`_tm_chave`). Com EasyOCR a 1ª página aparece 8× antes.
- Cache de tradução gravado no máx. a cada 30 s + fim do capítulo + `atexit`. Cache de larguras do `Diagramador` limitado (servidor ligado o dia todo).
- Web: opção de onomatopeias, lembra a última escolha, não recarrega a página por cima dos arquivos escolhidos, valida o envio só pelo cabeçalho.
