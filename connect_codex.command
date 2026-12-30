#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
DIR="$PWD"
if [[ ! -x "$DIR/.venv/bin/python" ]]; then
  echo "Сначала запусти setup.command." >&2; exit 1
fi
if ! command -v codex >/dev/null 2>&1; then
  echo "Codex CLI не найден. Можно добавить STDIO MCP вручную в ChatGPT Desktop."
  echo "Command: $DIR/.venv/bin/python"
  echo "Argument: $DIR/mailru_mcp.py"
  exit 1
fi
if codex mcp get mailru_local >/dev/null 2>&1; then
  echo "mailru_local уже зарегистрирован. Не перезаписываю существующую конфигурацию."
  codex mcp get mailru_local
  exit 0
fi
echo "Добавить локальный сервер Mail.ru (только чтение) к Codex MCP?"
read -r -p "Введи YES: " answer
[[ "$answer" == "YES" ]] || { echo "Отменено"; exit 0; }
codex mcp add mailru_local -- "$DIR/.venv/bin/python" "$DIR/mailru_mcp.py"
codex mcp list
echo "Перезапусти Codex/ChatGPT Desktop. Проверь сервер командой /mcp и попроси показать 5 последних писем."
