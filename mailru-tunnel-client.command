#!/bin/bash
cd "$(dirname "$0")"
exec .venv/bin/python -c 'import os,sys; from keyring.backends.macOS import Keyring; k=Keyring().get_password("mailru-tunnel-key","openai"); sys.exit("KEY NOT FOUND") if not k else None; os.environ["CONTROL_PLANE_API_KEY"]=k; os.execv("/opt/homebrew/bin/tunnel-client",["tunnel-client",*sys.argv[1:]])' "$@"
