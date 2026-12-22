#!/usr/bin/env bash
set -euo pipefail

if [ -z "${FIREBASE_APPCHECK_RECAPTCHA_ENTERPRISE_SITE_KEY:-}" ]; then
  echo "ERROR: Missing FIREBASE_APPCHECK_RECAPTCHA_ENTERPRISE_SITE_KEY environment variable in Vercel." >&2
  exit 1
fi

FLUTTER_DIR="${HOME}/flutter"
if ! command -v flutter >/dev/null 2>&1; then
  if [ ! -d "${FLUTTER_DIR}" ]; then
    echo "Installing Flutter SDK (stable)..."
    git clone --depth 1 -b stable https://github.com/flutter/flutter.git "${FLUTTER_DIR}"
  fi
  export PATH="${FLUTTER_DIR}/bin:${PATH}"
fi

flutter --version
flutter config --enable-web --no-analytics
flutter pub get
flutter build web --release \
  --dart-define=FIREBASE_APPCHECK_RECAPTCHA_ENTERPRISE_SITE_KEY="${FIREBASE_APPCHECK_RECAPTCHA_ENTERPRISE_SITE_KEY}"
