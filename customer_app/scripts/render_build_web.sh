#!/usr/bin/env bash
# Builds the customer web app on Render (no Flutter preinstalled there).
set -euo pipefail
FLUTTER_VERSION="3.44.2"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ ! -x "$HOME/flutter/bin/flutter" ]; then
  git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$HOME/flutter"
fi
export PATH="$HOME/flutter/bin:$PATH"
flutter config --no-analytics >/dev/null
cd "$ROOT"
flutter pub get
flutter build web --release --dart-define-from-file=config/pezvo.render.json
