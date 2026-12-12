#!/usr/bin/env bash
# Todos os testes automáticos.
#   scripts/testar.sh            -> Python + Flutter (análise e testes de unidade)
#   scripts/testar.sh aparelho   -> + teste de integração no celular/emulador
#                                   conectado (OCR e tradução reais, R8 ligado;
#                                   instala o app de teste separado, não mexe
#                                   nos capítulos do app normal)
set -euo pipefail
raiz="$(cd "$(dirname "$0")/.." && pwd)"

echo "==> árvore de docs/estrutura.md"
"$raiz/scripts/conferir_arvore.sh"

echo "==> Python"
(cd "$raiz/python" && python3 -m unittest discover -s tests -v)

echo "==> Flutter"
cd "$raiz/app"
flutter analyze
flutter test

if [ "${1:-}" = "aparelho" ]; then
  echo "==> integração no aparelho"
  flutter drive --profile --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart
fi
