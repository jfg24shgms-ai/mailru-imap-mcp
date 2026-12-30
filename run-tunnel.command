#!/bin/bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "$0")" && pwd -P)"
PYTHON="$ROOT/.venv/bin/python"
CLIENT="/opt/homebrew/bin/tunnel-client"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
cd "$ROOT"

if [[ ! -x "$PYTHON" ]]; then
  printf 'Python is not executable: %s\n' "$PYTHON" >&2
  exit 127
fi
if [[ ! -x "$CLIENT" ]]; then
  printf 'tunnel-client is not installed at %s\n' "$CLIENT" >&2
  exit 127
fi

if [[ "${1:-}" == "health" ]]; then
  shift
  set -- health "$@"
else
  set -- run --profile local-stdio "$@"
fi

exec "$PYTHON" -c 'import os, sys; from keyring.backends.macOS import Keyring; 
try: key = Keyring().get_password("mailru-tunnel-key", "openai")
except Exception: sys.exit("Cannot read Keychain item mailru-tunnel-key/openai")
if not key: sys.exit("Keychain item mailru-tunnel-key/openai is unavailable or empty")
os.environ["CONTROL_PLANE_API_KEY"] = key
os.execv("/opt/homebrew/bin/tunnel-client", ["tunnel-client", *sys.argv[1:]])' "$@"
