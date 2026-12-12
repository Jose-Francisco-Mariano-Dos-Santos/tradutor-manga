#!/usr/bin/env bash
# Falha se algum arquivo versionado não estiver citado na árvore de docs/estrutura.md.
# (A árvore é o primeiro lugar onde se procura informação no projeto.)
set -euo pipefail
raiz="$(cd "$(dirname "$0")/.." && pwd)"
cd "$raiz"
mapa=docs/estrutura.md
faltando=0
while IFS= read -r arq; do
  case "$arq" in
    app/android/app/src/main/res/*|app/linux/*|app/test/fixtures/*|docs/historico/*) continue ;;
  esac
  nome=$(basename "$arq")
  if ! grep -qF "$nome" "$mapa"; then
    echo "fora da árvore de docs/estrutura.md: $arq"
    faltando=1
  fi
done < <(git ls-files --cached --others --exclude-standard)
if [ "$faltando" = 1 ]; then
  echo "ERRO: atualize a árvore de docs/estrutura.md com os arquivos acima"
  exit 1
fi
echo "ok: árvore de docs/estrutura.md cobre todos os arquivos versionados"
