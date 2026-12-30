#!/bin/zsh
set -eu
ROOT="$(cd "$(dirname "$0")" && pwd)"
PLIST="$HOME/Library/LaunchAgents/local.mailru-local.monitor.plist"
LABEL="local.mailru-local.monitor"
DOMAIN="gui/$(id -u)"
case "${1:-}" in
  install)
    if [[ ! -x "$ROOT/.venv/bin/python" ]]; then
      print -u2 "Не найден .venv/bin/python. Сначала настрой проект mailru-local."
      exit 1
    fi
    print "Установить почасовой LaunchAgent Mail.ru для $ROOT?"
    print "Он будет запускать IMAP-проверку после входа и раз в час."
    print -n "Для подтверждения введи YES: "
    read answer
    [[ "$answer" == "YES" ]] || { print "Отменено."; exit 1; }
    mkdir -p "$HOME/Library/LaunchAgents" "$HOME/.config/mailru-local"
    cat > "$PLIST" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array>
    <string>$ROOT/.venv/bin/python</string><string>$ROOT/mailru_local.py</string><string>watch</string><string>--notify</string><string>--quiet</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>3600</integer>
  <key>StandardOutPath</key><string>/dev/null</string>
  <key>StandardErrorPath</key><string>$HOME/.config/mailru-local/watch-error.log</string>
</dict></plist>
PLIST_EOF
    chmod 600 "$PLIST"
    plutil -lint "$PLIST"
    launchctl bootout "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
    launchctl bootstrap "$DOMAIN" "$PLIST"
    print "LaunchAgent установлен и запущен."
    ;;
  stop|uninstall)
    launchctl bootout "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
    rm -f "$PLIST"
    print "Мониторинг остановлен; LaunchAgent удалён."
    ;;
  status)
    launchctl print "$DOMAIN/$LABEL"
    ;;
  *)
    print "Использование: $0 install | stop | status"
    exit 2
    ;;
esac
