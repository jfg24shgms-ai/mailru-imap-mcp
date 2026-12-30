#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ ! -x .venv/bin/python ]]; then echo "Сначала запусти setup.command."; exit 1; fi
.venv/bin/python mailru_local.py status
.venv/bin/python mailru_local.py search --folder INBOX --limit 5 --scan-limit 5
