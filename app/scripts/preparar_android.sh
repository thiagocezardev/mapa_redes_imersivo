#!/usr/bin/env bash
# Gera a pasta android/ (depois de gerada, versione no git) e aplica as permissões do app.
# Rode uma vez, na pasta app/:  bash scripts/preparar_android.sh
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -d android ]; then
  flutter create --platforms=android --org br.com.Rede --project-name mapa_rede .
  # O flutter create gera um teste de exemplo que não se aplica a este app.
  rm -f test/widget_test.dart
fi

MAN=android/app/src/main/AndroidManifest.xml
python3 - "$MAN" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
perms = [
    '<uses-permission android:name="android.permission.INTERNET"/>',
    '<uses-permission android:name="android.permission.CAMERA"/>',
    '<uses-permission android:name="android.permission.VIBRATE"/>',
]
for perm in perms:
    if perm not in s:
        s = s.replace('<application', perm + '\n    <application', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="Mapa de Rede"', s, count=1)
open(p, 'w', encoding='utf-8').write(s)
PY

# Em desenvolvimento a API local costuma ser http://10.0.2.2:3000 (emulador).
# Libera HTTP sem TLS só na variante debug.
DBG=android/app/src/debug/AndroidManifest.xml
if ! grep -q usesCleartextTraffic "$DBG"; then
  python3 - "$DBG" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
if 'xmlns:tools' not in s:
    s = s.replace('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)
s = s.replace('</manifest>', '    <application android:usesCleartextTraffic="true" tools:ignore="GoogleAppIndexingWarning"/>\n</manifest>')
open(p, 'w', encoding='utf-8').write(s)
PY
fi

flutter pub get
echo "Pronto. Rode com: flutter run --dart-define-from-file=config/dev.json"
