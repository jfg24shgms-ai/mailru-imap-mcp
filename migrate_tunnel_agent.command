#!/bin/zsh
set -euo pipefail

# Two phase migration: prepare and validate everything in a private staging
# directory, then switch the LaunchAgent only after preparation has passed.
SOURCE="${0:A:h}"
DEST="$HOME/.local/share/mailru-local-tunnel"
LABEL="local.mailru-local.tunnel"
DOMAIN="gui/$(/usr/bin/id -u)"
AGENTS="$HOME/Library/LaunchAgents"
PLIST="$AGENTS/$LABEL.plist"
PROFILE_DIR="$HOME/.config/tunnel-client"
PROFILE="$PROFILE_DIR/local-stdio-background.yaml"
CLIENT="/opt/homebrew/bin/tunnel-client"
PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export PATH

STAGE=""
BACKUP_PLIST=""
PROFILE_CREATED=0
DEST_CREATED=0
OLD_AGENT_STOPPED=0
OLD_AGENT_WAS_LOADED=0
NEW_AGENT_LOADED=0
COMMITTED=0
DIAG=""

rollback() {
  local rc=$?
  [[ "$COMMITTED" == 1 ]] && return "$rc"
  set +e
  if [[ "$NEW_AGENT_LOADED" == 1 ]]; then
    /bin/launchctl bootout "$DOMAIN/$LABEL" >/dev/null 2>&1
  fi
  if [[ "$OLD_AGENT_STOPPED" == 1 ]]; then
    if [[ -n "$BACKUP_PLIST" && -f "$BACKUP_PLIST" ]]; then
      /bin/cp -p "$BACKUP_PLIST" "$PLIST"
      if [[ "$OLD_AGENT_WAS_LOADED" == 1 ]]; then
        /bin/launchctl bootstrap "$DOMAIN" "$PLIST" >/dev/null 2>&1
      fi
    else
      /bin/rm -f "$PLIST"
    fi
  fi
  if [[ "$PROFILE_CREATED" == 1 ]]; then /bin/rm -f "$PROFILE"; fi
  if [[ "$DEST_CREATED" == 1 ]]; then /bin/rm -rf "$DEST"; fi
  if [[ -n "$STAGE" && -d "$STAGE" ]]; then /bin/rm -rf "$STAGE"; fi
  if [[ -n "$DIAG" && -f "$DIAG" ]]; then /bin/rm -f "$DIAG"; fi
  if [[ "$rc" != 0 ]]; then
    print -u2 "Миграция не завершена. Предыдущий LaunchAgent восстановлен; проверь состояние: launchctl print $DOMAIN/$LABEL."
  fi
  return "$rc"
}
trap rollback EXIT

usage() {
  print "Использование: $0 install"
  print "Скрипт подготовлен для ручного запуска из обычного Терминала."
}

[[ "${1:-}" == "install" ]] || { usage; exit 2; }
[[ -x "$CLIENT" ]] || { print -u2 "Не найден tunnel-client: $CLIENT"; exit 1; }
PYTHON="$(command -v python3 || true)"
[[ -n "$PYTHON" && -x "$PYTHON" ]] || { print -u2 "Не найден python3."; exit 1; }
[[ -f "$SOURCE/requirements.txt" && -f "$SOURCE/mailru_mcp.py" && -f "$SOURCE/mailru_local.py" && -f "$SOURCE/run-tunnel.command" ]] || {
  print -u2 "В исходном проекте отсутствует один из необходимых файлов."
  exit 1
}
[[ -f "$PROFILE_DIR/local-stdio.yaml" ]] || { print -u2 "Не найден исходный профиль $PROFILE_DIR/local-stdio.yaml"; exit 1; }
if ! /usr/bin/security find-generic-password -s mailru-tunnel-key -a openai -w >/dev/null 2>&1; then
  print -u2 "Не удалось прочитать Keychain item mailru-tunnel-key/openai; исходный агент не изменён."
  exit 1
fi
if [[ -e "$DEST" ]]; then
  print -u2 "Каталог назначения уже существует: $DEST"
  print -u2 "Перемести его вручную в сторону, если это незавершённая предыдущая миграция."
  exit 1
fi
if [[ -e "$PROFILE" ]]; then
  print -u2 "Отдельный профиль уже существует: $PROFILE; он не изменён."
  exit 1
fi

print "Будет подготовлен runtime: $DEST"
print "До успешных проверок текущий туннель, профиль и мониторинг не переключаются."
print -n "Для продолжения введи YES: "
read answer
[[ "$answer" == "YES" ]] || { print "Отменено."; exit 1; }

# PREPARE: all fallible build and profile checks happen before touching launchd.
/bin/mkdir -p "$HOME/.local/share"
STAGE="$(/usr/bin/mktemp -d "$HOME/.local/share/.mailru-local-tunnel.XXXXXX")"
/bin/mkdir -p "$STAGE/app"
/bin/cp "$SOURCE/mailru_mcp.py" "$SOURCE/mailru_local.py" "$SOURCE/requirements.txt" "$SOURCE/run-tunnel.command" "$STAGE/app/"
"$PYTHON" -m venv "$STAGE/app/.venv"
"$STAGE/app/.venv/bin/python" -m pip install --disable-pip-version-check -r "$STAGE/app/requirements.txt"
"$STAGE/app/.venv/bin/python" - <<'PY'
import importlib
for module in ("keyring", "keyring.backends.macOS", "imaplib", "dotenv", "mcp", "certifi"):
    importlib.import_module(module)
print("Python и необходимые зависимости доступны.")
PY

/bin/cp "$PROFILE_DIR/local-stdio.yaml" "$STAGE/local-stdio-background.yaml"
"$STAGE/app/.venv/bin/python" - "$STAGE/local-stdio-background.yaml" "$SOURCE" "$DEST" <<'PY'
from pathlib import Path
import sys

profile = Path(sys.argv[1])
old_root, new_root = sys.argv[2:]
text = profile.read_text(encoding="utf-8")
old_command = f"{old_root}/.venv/bin/python {old_root}/mailru_mcp.py"
new_command = f"{new_root}/.venv/bin/python {new_root}/mailru_mcp.py"
if old_command not in text:
    raise SystemExit("В исходном профиле не найдена ожидаемая команда MCP; файл не изменён.")
if "tunnel_id:" not in text:
    raise SystemExit("В исходном профиле не найден tunnel_id.")
text = text.replace(old_command, new_command)
profile.write_text(text, encoding="utf-8")
PY

# Validate the prepared profile with the client's own configuration validator.
CONTROL_PLANE_API_KEY="$(/usr/bin/security find-generic-password -s mailru-tunnel-key -a openai -w)" \
  "$CLIENT" doctor --profile-file "$STAGE/local-stdio-background.yaml" >/dev/null 2>&1
unset CONTROL_PLANE_API_KEY

# Verify Keychain access through the same Python backend used by the runner.
"$STAGE/app/.venv/bin/python" - <<'PY'
from keyring.backends.macOS import Keyring
try:
    value = Keyring().get_password("mailru-tunnel-key", "openai")
except Exception:
    raise SystemExit("Python не смог прочитать Keychain item mailru-tunnel-key/openai.")
if not value:
    raise SystemExit("Keychain item mailru-tunnel-key/openai отсутствует или пуст.")
print("Доступ Python к Keychain подтверждён.")
PY

/usr/bin/sed 's/--profile local-stdio/--profile local-stdio-background/' "$STAGE/app/run-tunnel.command" > "$STAGE/app/run-tunnel.new"
/bin/mv "$STAGE/app/run-tunnel.new" "$STAGE/app/run-tunnel.command"
/bin/chmod 700 "$STAGE/app/run-tunnel.command"

/bin/mkdir -p "$AGENTS" "$PROFILE_DIR"
if [[ -f "$PLIST" ]]; then
  BACKUP_PLIST="$STAGE/previous-agent.plist"
  /bin/cp -p "$PLIST" "$BACKUP_PLIST"
fi
if /bin/launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then OLD_AGENT_WAS_LOADED=1; fi

print "Подготовка прошла: Python, зависимости, Keychain и профиль проверены."
print "Начинается переключение LaunchAgent."

# SWITCH: retain rollback copies until new /readyz and control-plane checks pass.
/bin/launchctl bootout "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
OLD_AGENT_STOPPED=1
for _ in {1..20}; do
  if ! /usr/bin/pgrep -f '/opt/homebrew/bin/tunnel-client run --profile local-stdio([[:space:]]|$)' >/dev/null 2>&1; then break; fi
  /bin/sleep 1
done
if /usr/bin/pgrep -f '/opt/homebrew/bin/tunnel-client run --profile local-stdio([[:space:]]|$)' >/dev/null 2>&1; then
  print -u2 "Ещё работает tunnel-client local-stdio; запуск остановлен, чтобы не создавать второй процесс."
  exit 1
fi
if /usr/bin/pgrep -f '/opt/homebrew/bin/tunnel-client run --profile local-stdio-background([[:space:]]|$)' >/dev/null 2>&1; then
  print -u2 "Уже работает tunnel-client local-stdio-background; второй экземпляр не запущен."
  exit 1
fi

/bin/mv "$STAGE/app" "$DEST"
DEST_CREATED=1
/bin/mv "$STAGE/local-stdio-background.yaml" "$PROFILE"
PROFILE_CREATED=1

cat > "$PLIST" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$DEST/run-tunnel.command</string></array>
  <key>WorkingDirectory</key><string>$DEST</string>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>$PATH</string></dict>
  <key>RunAtLoad</key><true/><key>KeepAlive</key><true/><key>ThrottleInterval</key><integer>30</integer>
  <key>StandardOutPath</key><string>/dev/null</string><key>StandardErrorPath</key><string>/dev/null</string>
</dict></plist>
PLIST_EOF
/bin/chmod 600 "$PLIST"
/usr/bin/plutil -lint "$PLIST"
/bin/launchctl bootstrap "$DOMAIN" "$PLIST"
NEW_AGENT_LOADED=1

ready=0
DIAG="$(/usr/bin/mktemp "${TMPDIR:-/tmp}/mailru-tunnel-health.XXXXXX")"
for _ in {1..30}; do
  if "$DEST/run-tunnel.command" health --port 8080 --require-control-plane-poll >"$DIAG" 2>&1; then ready=1; break; fi
  /bin/sleep 2
done
if [[ "$ready" != 1 ]]; then
  print -u2 "Новый туннель не прошёл /readyz и/или опрос control-plane. Безопасная диагностика:"
  if [[ -s "$DIAG" ]]; then
    # Health errors are useful here, but redact common credential forms before display.
    /usr/bin/sed -E \
      -e 's/((api[_-]?key|token|password|secret)[=: ]+)[^ ,;]+/\1[СКРЫТО]/Ig' \
      -e 's/(Bearer )[A-Za-z0-9._~+\/-]+/\1[СКРЫТО]/Ig' \
      "$DIAG" | /usr/bin/tail -n 12 >&2
  else
    print -u2 "Команда health не сообщила подробностей; LaunchAgent завершился до ответа."
  fi
  if /bin/launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
    print -u2 "LaunchAgent зарегистрирован, но проверка готовности не прошла; возможны ошибка запуска MCP или недоступность control-plane."
  else
    print -u2 "LaunchAgent не зарегистрирован после bootstrap; проверь путь runtime и права на файлы."
  fi
  exit 1
fi

COMMITTED=1
/bin/rm -rf "$STAGE"
STAGE=""
/bin/rm -f "$DIAG"
DIAG=""
print "Миграция завершена. Новый LaunchAgent использует: $DEST"
print "Профиль: $PROFILE (тот же tunnel_id, отдельный MCP путь)."
print "Проверка готовности и control-plane пройдена. Исходный профиль, Keychain и агент мониторинга не изменялись."
