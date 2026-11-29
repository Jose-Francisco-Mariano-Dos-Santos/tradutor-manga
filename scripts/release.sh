#!/usr/bin/env bash
# Gera os APKs de distribuição em dist/ e confere que o R8 não removeu o ML Kit.
#   scripts/release.sh
set -euo pipefail
raiz="$(cd "$(dirname "$0")/.." && pwd)"
cd "$raiz/app"
versao=$(sed -n 's/^version: \([^+]*\)+.*/\1/p' pubspec.yaml)
mkdir -p "$raiz/dist"

echo "==> testes"
flutter analyze
flutter test

echo "==> APK por arquitetura (o de 64 bits serve para quase todos os celulares)"
flutter build apk --release --split-per-abi
cp build/app/outputs/flutter-apk/app-arm64-v8a-release.apk "$raiz/dist/TradutorDeManga-$versao-64bits.apk"
cp build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk "$raiz/dist/TradutorDeManga-$versao-32bits.apk"

echo "==> APK único (qualquer celular ARM)"
flutter build apk --release --target-platform android-arm,android-arm64
cp build/app/outputs/flutter-apk/app-release.apk "$raiz/dist/TradutorDeManga-$versao-universal.apk"

echo "==> conferindo o R8 (as classes do ML Kit criadas por reflexão precisam existir)"
"$raiz/scripts/conferir_apk.sh" "$raiz/dist/TradutorDeManga-$versao-64bits.apk"

ls -la "$raiz/dist"/TradutorDeManga-"$versao"-*.apk
