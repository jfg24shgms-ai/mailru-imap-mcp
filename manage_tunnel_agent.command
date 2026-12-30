#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h}"
PYTHON="$ROOT/.venv/bin/python"
LABEL="local.mailru-local.tunnel"
DOMAIN="gui/$(/usr/bin/id -u)"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
CLIENT="/opt/homebrew/bin/tunnel-client"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

case "${1:-}" in
  install)
    [[ -x "$CLIENT" ]] || { print -u2 "Не найден tunnel-client: $CLIENT"; exit 1; }
    [[ -x "$PYTHON" ]] || { print -u2 "Не найден Python: $PYTHON"; exit 1; }
    [[ -x "$ROOT/run-tunnel.command" ]] || { print -u2 "Не найден run-tunnel.command"; exit 1; }
    [[ -f "$HOME/.config/tunnel-client/local-stdio.yaml" ]] || { print -u2 "Не найден профиль local-stdio"; exit 1; }
    if ! /usr/bin/security find-generic-password -s mailru-tunnel-key -a openai -w >/dev/null 2>&1; then
      print -u2 "Не удалось прочитать Keychain item mailru-tunnel-key/openai. LaunchAgent не установлен."
      exit 1
    fi
    print "Установить автозапуск существующего туннеля local-stdio?"
    print -n "Для подтверждения введи YES: "
    read answer
    [[ "$answer" == "YES" ]] || { print "Отменено."; exit 1; }

    mkdir -p "$HOME/Library/LaunchAgents"
    launchctl bootout "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
    if /usr/bin/pgrep -f '/opt/homebrew/bin/tunnel-client run --profile local-stdio' >/dev/null 2>&1; then
      print -u2 "Уже запущен отдельный tunnel-client local-stdio; останови его перед установкой, чтобы не создавать дубль."
      exit 1
    fi
    cat > "$PLIST" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$ROOT/run-tunnel.command</string></array>
  <key>WorkingDirectory</key><string>$ROOT</string>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string></dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>StandardOutPath</key><string>/dev/null</string>
  <key>StandardErrorPath</key><string>/dev/null</string>
</dict></plist>
PLIST_EOF
    chmod 600 "$PLIST"
    plutil -lint "$PLIST"
    launchctl bootstrap "$DOMAIN" "$PLIST"
    print "LaunchAgent установлен. Проверка: $ROOT/manage_tunnel_agent.command status"
    ;;
  stop|uninstall)
    launchctl bootout "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
    rm -f "$PLIST"
    print "Туннель остановлен, LaunchAgent удалён."
    ;;
  status)
    if ! launchctl print "$DOMAIN/$LABEL"; then
      print -u2 "LaunchAgent не установлен или не загружен."
      exit 1
    fi
    print -r -- "--- Проверка готовности туннеля и control-plane ---"
    if "$ROOT/run-tunnel.command" health --port 8080 --require-control-plane-poll; then
      print "Туннель готов; профиль конфигурирует MCP через локальный stdio сервер."
    else
      print -u2 "Туннель пока не готов. Проверь доступность Keychain и состояние LaunchAgent."
      exit 1
    fi
    ;;
  *)
    print "Использование: $0 install | stop | status"
    exit 2
    ;;
esac
