#!/usr/bin/env bash
# Compila a ponte do Magic Wormhole (app/android/wormhole, Go) em
# app/android/app/libs/wormhole.aar com o gomobile. Roda sozinho no
# release.sh/testar.sh aparelho quando a .aar falta ou o Go mudou.
#   precisa: Go, gomobile (go install golang.org/x/mobile/cmd/gomobile@latest
#            e gobind), Android SDK + NDK
set -euo pipefail
raiz="$(cd "$(dirname "$0")/.." && pwd)"
src="$raiz/app/android/wormhole"
aar="$raiz/app/android/app/libs/wormhole.aar"
if [ -f "$aar" ] && [ -z "$(find "$src" -newer "$aar" -name '*.go' -o -newer "$aar" -name 'go.*' | head -1)" ]; then
  echo "wormhole.aar em dia"
  exit 0
fi
export PATH="$PATH:$(go env GOPATH)/bin"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
if [ -z "${ANDROID_NDK_HOME:-}" ]; then
  ANDROID_NDK_HOME="$(ls -d "$ANDROID_HOME"/ndk/* | sort -V | tail -1)"
  export ANDROID_NDK_HOME
fi
# javac: o do sistema, ou o Java do Android Studio (o mesmo do Gradle)
if ! command -v javac >/dev/null; then
  for j in "${JAVA_HOME:-}" "$HOME/apps/android-studio/jbr" "$HOME/android-studio/jbr" /opt/android-studio/jbr; do
    if [ -n "$j" ] && [ -x "$j/bin/javac" ]; then export JAVA_HOME="$j" PATH="$j/bin:$PATH"; break; fi
  done
fi
mkdir -p "$(dirname "$aar")"
cd "$src"
tmp="$(mktemp -d)/wormhole.aar"   # só troca a .aar se o build deu certo
gomobile bind -target=android/arm64,android/arm -androidapi 24 -javapkg com.tradutormanga -trimpath -ldflags="-s -w" -o "$tmp" .
mv "$tmp" "$aar"
ls -la "$aar"
