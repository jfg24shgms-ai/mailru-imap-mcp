#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
DIR="$PWD"
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Эта настройка предназначена для macOS." >&2; exit 1
fi
if ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3,10) else 1)'; then
  echo "Нужен Python 3.10 или новее. Установи Python с https://www.python.org/downloads/macos/ и повтори запуск." >&2
  exit 1
fi
echo "Создаю локальное виртуальное окружение и устанавливаю MCP/Keychain-пакеты."
python3 -m venv "$DIR/.venv"
"$DIR/.venv/bin/python" -m pip install -r "$DIR/requirements.txt"
echo
echo "Для входа нужен пароль внешнего приложения: создай его в настройках безопасности Mail.ru."
echo "Пароль вводится скрыто здесь, прямо на Mac; в чат его не отправляй."
"$DIR/.venv/bin/python" "$DIR/mailru_local.py" setup
echo
echo "Локальное подключение к IMAP проверено."
echo "Чтобы подключить помощника в Codex CLI, запусти connect_codex.command."
echo "Либо добавь STDIO MCP в настольном ChatGPT (Settings → MCP servers → Add server):"
echo "  Name: mailru_local"
echo "  Command: $DIR/.venv/bin/python"
echo "  Argument: $DIR/mailru_mcp.py"
echo "  После сохранения — Restart."
