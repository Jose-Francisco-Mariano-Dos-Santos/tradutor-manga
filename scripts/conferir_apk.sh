#!/usr/bin/env bash
# Confere num APK que o R8 manteve o que o ML Kit cria por reflexão.
# Sem isso o plugin de tradução não se registra no celular (bug da v1.0.0).
#   scripts/conferir_apk.sh caminho.apk
set -euo pipefail
apk="$1"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
unzip -q -o "$apk" 'classes*.dex' -d "$tmp"
faltando=0
for classe in \
  com/google/mlkit/nl/translate/NaturalLanguageTranslateRegistrar \
  com/google/mlkit/common/internal/CommonComponentRegistrar \
  com/google/mlkit/vision/text/internal/TextRegistrar \
  com/google_mlkit_translation/GoogleMlKitTranslationPlugin \
  com/google_mlkit_text_recognition/GoogleMlKitTextRecognitionPlugin; do
  if ! grep -q -a "L$classe;" "$tmp"/classes*.dex; then
    echo "FALTA no APK: $classe"
    faltando=1
  fi
done
if [ "$faltando" = 1 ]; then
  echo "ERRO: o R8 removeu classes do ML Kit (veja android/app/proguard-rules.pro)"
  exit 1
fi
echo "ok: classes do ML Kit presentes em $(basename "$apk")"
