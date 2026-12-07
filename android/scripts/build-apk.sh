#!/usr/bin/env bash
# Builds the debug APK and copies it to android/dist/discord-editor-android.apk.
#
# JDK lookup order (when $JAVA_HOME is unset or invalid):
#   1. /usr/libexec/java_home -v 21            (macOS)
#   2. Homebrew openjdk@21                     (Apple Silicon / Intel prefixes)
#   3. `java` on $PATH
# Android SDK lookup order (when $ANDROID_HOME is unset or invalid):
#   $ANDROID_SDK_ROOT → $HOME/Library/Android/sdk (macOS) → $HOME/Android/Sdk (Linux)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

has_jdk() { [ -n "${1:-}" ] && [ -x "$1/bin/java" ]; }

resolve_java_home() {
  if has_jdk "${JAVA_HOME:-}"; then printf '%s\n' "$JAVA_HOME"; return 0; fi
  if [ -x /usr/libexec/java_home ]; then
    local found
    if found="$(/usr/libexec/java_home -v 21 2>/dev/null)" && has_jdk "$found"; then
      printf '%s\n' "$found"; return 0
    fi
  fi
  local candidate
  for candidate in \
    /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home \
    /usr/local/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home; do
    if has_jdk "$candidate"; then printf '%s\n' "$candidate"; return 0; fi
  done
  if command -v java >/dev/null 2>&1; then
    local java_bin
    java_bin="$(command -v java)"
    # Follow symlinks (e.g. /usr/bin/java → /usr/lib/jvm/…/bin/java) to find the JDK root.
    while [ -L "$java_bin" ]; do
      local link
      link="$(readlink "$java_bin")"
      case "$link" in /*) java_bin="$link" ;; *) java_bin="$(dirname "$java_bin")/$link" ;; esac
    done
    candidate="$(cd "$(dirname "$java_bin")/.." && pwd)"
    if has_jdk "$candidate"; then printf '%s\n' "$candidate"; return 0; fi
  fi
  return 1
}

has_sdk() { [ -n "${1:-}" ] && [ -d "$1/platforms" ]; }

resolve_android_home() {
  local candidate
  for candidate in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" \
    "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do
    if has_sdk "$candidate"; then printf '%s\n' "$candidate"; return 0; fi
  done
  return 1
}

JAVA_HOME="$(resolve_java_home)" || {
  echo "error: JDK 21 not found. Set JAVA_HOME to a JDK 21 installation." >&2; exit 1; }
ANDROID_HOME="$(resolve_android_home)" || {
  echo "error: Android SDK not found. Set ANDROID_HOME (or ANDROID_SDK_ROOT)." >&2; exit 1; }
export JAVA_HOME ANDROID_HOME
export PATH="$JAVA_HOME/bin:$PATH"
echo "==> JAVA_HOME=$JAVA_HOME"
echo "==> ANDROID_HOME=$ANDROID_HOME"

cd "$ROOT"
./gradlew :app:assembleDebug

mkdir -p dist
cp app/build/outputs/apk/debug/app-debug.apk dist/discord-editor-android.apk
ls -la dist/discord-editor-android.apk
