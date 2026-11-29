# Plano de implementação — tradutor_manga.py v3.4 → v3.5

Arquivo único: `[MODIFY] tradutor_manga.py`. O `tradutor_manga.py.orig` fica como está (backup).
Novo: `[NEW] system_architecture.md` (resumo do pipeline para as próximas mudanças).

---

## 1. Bugs e tolerância a erros (Android/Termux e iOS)

**iOS não tem Termux.** Os equivalentes são **a-Shell** (já vem com Python, numpy e Pillow; **não tem `subprocess`**) e **iSH** (Alpine Linux emulado; usa `apk`). O plano é fazer o script rodar nos três.

| # | Onde | Problema | Correção |
|---|------|----------|----------|
| 1.1 | `_tem_modulo` (l.3301) | Usa `subprocess`: no a-Shell isso quebra, e o `preparar` dá crash | Faz a checagem com `importlib.util.find_spec` quando não houver subprocess (`try/except OSError`) |
| 1.2 | `no_termux` / nova `plataforma()` | Não reconhece iOS | Nova função que devolve `termux`, `ish`, `ashell`, `pc` (por `sys.platform == "ios"`, `os.uname().machine` começando com `iP`, `/etc/alpine-release` + `uname` "ish") |
| 1.3 | `cmd_preparar` | Só conhece `pkg` e `pip` | iSH: `apk add py3-numpy py3-pillow py3-requests py3-flask` e depois pip. a-Shell: só `pip install` dos pacotes puros (requests, deep-translator, flask), porque numpy e Pillow já vêm junto |
| 1.4 | `abrir_navegador` | Só conhece Android | Adiciona `open URL` no a-Shell e `webbrowser.open` como último recurso, tudo dentro de try |
| 1.5 | `cmd_web` (l.3258) | O host padrão `0.0.0.0` vale para o iOS também | Usa `127.0.0.1` em Termux, iSH e a-Shell |
| 1.6 | `CacheOCR.get` (l.1278) | `Linha(*d)` dá crash se o cache vier de uma versão antiga ou estiver corrompido | Envolve em `try/except` e devolve `None`, para que a página seja relida |
| 1.7 | `cmd_traduzir` (l.2741) | Uma exceção numa página derruba o capítulo todo | `try/except` por página: salva a página original e marca como falha |
| 1.8 | `Motor._processar` | Um erro num único balão (em limpar, planejar ou desenhar) faz a página inteira falhar | `try/except` por grupo: aquele balão fica com o original e o resto da página sai normal |
| 1.9 | `Motor._processar` | Falta de memória (`MemoryError`) em página grande no celular | Captura o erro, reduz a página para no máximo 1600 px de largura e tenta de novo uma vez |
| 1.10 | `LeitorLocal.__init__` | `torch.set_num_threads(cpu_count)` no celular esquenta e trava | Limita a `min(4, cpu_count)` em celular |
| 1.11 | `Trabalhador.processar` | Quando `salvar_pagina` dá `OSError` com a pasta ainda existindo (disco cheio), o worker morre | Captura o erro, registra `falha_traducao` e segue para a próxima página |
| 1.12 | `_instalar_substitutos` / imports | `cv2` quebrado no Termux (ImportError de `.so`) pode levantar `OSError`, que não é capturado | Troca para `except Exception` |

## 2. Texto pequeno (todos os idiomas)

- **EasyOCR**: passa `mag_ratio` de acordo com a largura da página (<900 px → 2.0, <1400 px → 1.5) e usa `low_text=0.3`, `text_threshold=0.6`, `min_size=6`. Hoje vale o padrão (`min_size=10`, `mag_ratio=1`), que descarta letras pequenas.
- **OCR.space**: manda `scale=true` (amplia no servidor quando a resolução é baixa) e amplia localmente faixas com largura abaixo de 1000 px (até 2x, respeitando 1 MB e `LARGURA_MAX`). As coordenadas são divididas de volta pelo mesmo fator.
- **Repescagem** (`regioes_suspeitas`): o corte de altura mínima `hb < 12` passa a ser `hb < 8`, e o bloco da grade `c` vira 4 em páginas com menos de 1000 px de largura. Hoje legendas e notas pequenas nem chegam a ser candidatas.
- **`filtrar_ruido`**: o corte `h < 5` fica; acrescento um filtro de confiança relativa para que linha pequena com baixa confiança vá para a repescagem em vez de sumir.

## 3. Letras que "explodem" e tampam o texto em volta

Causas encontradas no código:

1. **`Linha.altura` = altura da caixa do OCR.** Quando o OCR junta duas linhas numa caixa só (acontece muito no OCR.space e com CJK), a "altura da letra" dobra e o tamanho da fonte dobra junto.
2. **O teto por página (`ref * 1.3`) só vale com 3 ou mais balões** (l.2605). Em página com 1 ou 2 balões não existe teto nenhum.
3. **O fallback `balao_extra`** (l.2371-2393) desenha uma elipse maior que o balão, com fundo chapado, por cima de tudo. É isso que cobre as letras dos balões vizinhos.
4. **Região vazia depois da limpeza**: `r.area & ~dilatar(sobrou, 4)` pode zerar a área, e aí o texto cai direto no fallback.

Correções:

- **Altura robusta da letra**: nova `Linha.altura_estimada`, que calcula a altura pela largura dividida pelo número de caracteres (CJK: cerca de 1 caractere por altura; latino: cerca de 0.55 altura por letra). Se a caixa for mais de 1.7x maior que o esperado, ela foi tratada como várias linhas e a altura é dividida.
- **Teto sempre ativo**: o tamanho de um balão fica limitado a `1.35 × mediana da página` (ou a `largura_pagina / 22` quando não há referência). Onomatopeia fica limitada a `2.5 × mediana` e a `largura / 10`.
- **Fallback sem elipse invasora**: antes da elipse, tenta de novo com `smin` reduzido até 7 px e com hifenização. Se ainda assim não couber, desenha só o texto com contorno, dentro da caixa do balão. A elipse só é usada quando não encosta na caixa de nenhum outro grupo (checagem de interseção).
- **Área mínima garantida**: se `r.area` ficar menor que os retângulos do texto original, ela é restaurada para esses retângulos.

## 4. Onomatopeias e texto sobre a arte (fora de balão)

Causas encontradas:

- `limpar_grupo` com `tipo == "arte"` apaga o **retângulo inteiro com margem** e reconstrói. Sem OpenCV (caso do Termux), o `inpaint_simples` é um borrão em pirâmide, e é isso que "come" o desenho.
- Onomatopeias vão para o tradutor na mesma leva dos diálogos e voltam com traduções literais ou sem sentido (ex.: 쾅 → "Kwang", ゴゴゴ → "Gogogo").

Correções:

- **Apagar só a tinta**: para `arte`, a máscara passa a ser os pixels de cor parecida com `cor_texto` (distância de cor), conectados aos retângulos do OCR e dilatados 1-2 px. O retângulo inteiro não é mais apagado. Se não houver cor de texto confiável, uso o retângulo com margem mínima (2 px, não `0.3 × corpo`).
- **Inpaint melhor sem OpenCV**: o `inpaint_simples` ganha uma passada de difusão iterativa restrita à máscara fina. Como a máscara agora é pequena, o borrão some.
- **Dicionário de onomatopeias** (`SFX`, cerca de 150 entradas: ko/ja/zh → pt/en/es). Exemplos: 쾅/ドン/轰 → BUM, 두근/ドキ → TUM-TUM, 휙/シュッ → VUSH, ゴゴゴ → (manter), ㅋㅋ → KKK.
- **Política de SFX** (`--sfx` e `TRADUTOR_SFX`):
  - `auto` (padrão): usa o dicionário quando a onomatopeia está lá; texto de arte que parece frase (5 ou mais letras com espaço, ou pontuação) vai para o tradutor; onomatopeia curta desconhecida **fica como no original, sem apagar a arte**.
  - `traduzir`: o comportamento atual.
  - `manter`: nunca mexe em texto de arte.
- **Tradução separada**: textos de arte vão num lote à parte, para não bagunçar o contexto dos diálogos.

## 5. Tradução errada ou confusa

- **Limpeza antes de traduzir** (`montar_original`): tira letras latinas soltas no meio de CJK (lixo de OCR), junta sílabas repetidas (ㅋㅋㅋㅋㅋ → ㅋㅋㅋ) e remove `|`, `_` e `~` repetidos.
- **Ordem de leitura do lote**: os grupos são ordenados por painel (de cima para baixo e, no mangá `ja`, da direita para a esquerda) antes de ir ao tradutor, para que as falas vizinhas sirvam de contexto.
- **Validação da saída**: tradução que volta com mais de 4x o tamanho do original, ou só com pontuação, é descartada e refeita sozinha.

## 6. Verificação

Não há testes no projeto. Vou:

1. Compilar com `python -m py_compile tradutor_manga.py`.
2. Rodar um teste sintético offline (no scratchpad, fora do projeto): gerar com Pillow uma página com balões, texto pequeno e uma "onomatopeia" sobre uma textura, passar linhas de OCR simuladas e conferir que
   - o tamanho da fonte não passa do teto,
   - o fallback não invade outros balões,
   - a máscara da arte é bem menor que o retângulo inteiro.
3. Rodar `python tradutor_manga.py --help` e `preparar` em modo de checagem.

Não consigo testar em um celular de verdade (Termux, iSH ou a-Shell): essa parte fica para você.

---

**Decisão sua (afeta o item 4):** o padrão `--sfx auto` mantém a onomatopeia original quando ela não está no dicionário. Se você prefere que tudo seja sempre traduzido, o padrão passa a ser `traduzir`.
