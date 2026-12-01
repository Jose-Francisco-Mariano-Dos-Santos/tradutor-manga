#!/usr/bin/env bash
# Gera os APKs de distribuição e confere que o R8 não removeu o ML Kit.
#   scripts/release.sh
# dist/atual/            a versão mais nova (a que se distribui)
# dist/antigas/<versão>/ as anteriores (movidas para cá a cada release)
set -euo pipefail
raiz="$(cd "$(dirname "$0")/.." && pwd)"
cd "$raiz/app"
versao=$(sed -n 's/^version: \([^+]*\)+.*/\1/p' pubspec.yaml)
atual="$raiz/dist/atual"
mkdir -p "$atual"

echo "==> testes"
flutter analyze
flutter test

echo "==> APK por arquitetura (o de 64 bits serve para quase todos os celulares)"
flutter build apk --release --split-per-abi
# build deu certo: a versão que estava em atual/ desce para antigas/<versão>/
for f in "$atual"/TradutorDeManga-*.apk; do
  [ -e "$f" ] || continue
  v=$(basename "$f" | sed 's/^TradutorDeManga-\([0-9.]*\)-.*/\1/')
  [ "$v" = "$versao" ] && continue
  mkdir -p "$raiz/dist/antigas/$v"
  mv "$f" "$raiz/dist/antigas/$v/"
done
# espaço em disco: só a versão anterior fica em antigas/ (as outras saem da tag vX.Y.Z se precisar)
if [ -d "$raiz/dist/antigas" ]; then
  ls -1 "$raiz/dist/antigas" | sort -V | head -n -1 | while read -r velha; do
    rm -rf "$raiz/dist/antigas/$velha"
  done
fi
cp build/app/outputs/flutter-apk/app-arm64-v8a-release.apk "$atual/TradutorDeManga-$versao-64bits.apk"
cp build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk "$atual/TradutorDeManga-$versao-32bits.apk"

echo "==> APK único (qualquer celular ARM)"
flutter build apk --release --target-platform android-arm,android-arm64
cp build/app/outputs/flutter-apk/app-release.apk "$atual/TradutorDeManga-$versao-universal.apk"

echo "==> conferindo o R8 (as classes do ML Kit criadas por reflexão precisam existir)"
"$raiz/scripts/conferir_apk.sh" "$atual/TradutorDeManga-$versao-64bits.apk"

ls -la "$atual"/TradutorDeManga-"$versao"-*.apk
