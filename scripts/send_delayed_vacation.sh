#!/bin/sh
# ==============================================================================
# Fast-Path Guardrail for 15-Second Delayed Auto-Reply (<1ms when disabled)
# Avoids spawning python3 for every inbound email when recipient has no active
# vacation/auto-reply configuration.
# ==============================================================================

CFG=""
if [ -n "$HOME" ] && [ -f "$HOME/sieve/autoreply_config.json" ]; then
  CFG="$HOME/sieve/autoreply_config.json"
elif [ -n "$RECIPIENT" ]; then
  RCPT=$(printf '%s' "$RECIPIENT" | tr '[:upper:]' '[:lower:]')
  if [ -f "/home/vmail/${RCPT}/sieve/autoreply_config.json" ]; then
    CFG="/home/vmail/${RCPT}/sieve/autoreply_config.json"
  elif [ -f "/home/vmail/${RCPT%%@*}/sieve/autoreply_config.json" ]; then
    CFG="/home/vmail/${RCPT%%@*}/sieve/autoreply_config.json"
  fi
fi

# If no config exists or "enabled": true is absent, drain stdin cleanly and exit
if [ -z "$CFG" ] || ! grep -q '"enabled"[[:space:]]*:[[:space:]]*true' "$CFG" 2>/dev/null; then
  cat >/dev/null 2>&1
  exit 0
fi

exec /usr/bin/python3 /usr/lib/dovecot/sieve-pipe/send_delayed_vacation.py
