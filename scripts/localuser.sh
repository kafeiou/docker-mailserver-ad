#!/usr/bin/env bash
# /usr/local/bin/localuser (source: scripts/localuser.sh)
# =========================================================================
# Manage optional local virtual accounts (e.g., postmaster@domain) alongside
# AD/LDAP without touching Active Directory.
#
# Usage:
#   localuser add <user@domain> [password]
#   localuser passwd <user@domain> [new_password]
#   localuser del <user@domain>
#   localuser list
# =========================================================================
set -euo pipefail

PASSWD_FILE="${LOCALUSER_PASSWD_FILE:-/etc/dovecot/local-users}"
MAILBOX_MAP="${LOCALUSER_MAILBOX_MAP:-/etc/postfix/local_mailboxes}"
ALIASES_FILE="${LOCALUSER_ALIASES_FILE:-/etc/postfix/aliases}"
ENV_FILE="${LOCALUSER_ENV_FILE:-/etc/dovecot/postlogin.env}"

if [ -f "$ENV_FILE" ]; then
  # shellcheck source=/dev/null
  . "$ENV_FILE"
fi

usage() {
  cat << 'EOF'
Usage:
  localuser add <user@domain> [password]     Create a local virtual mailbox account
  localuser passwd <user@domain> [password]  Change password of an existing local account
  localuser del <user@domain>                Delete a local virtual mailbox account
  localuser list                             List all local virtual mailbox accounts
EOF
}

validate_email() {
  local email="$1"
  if [[ ! "$email" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]]; then
    echo "ERROR: Invalid email format '$email'. Must be full address like postmaster@test.com" >&2
    exit 1
  fi
}

ensure_files() {
  mkdir -p "$(dirname "$PASSWD_FILE")" "$(dirname "$MAILBOX_MAP")"
  [ -f "$PASSWD_FILE" ] || touch "$PASSWD_FILE"
  [ -f "$MAILBOX_MAP" ] || touch "$MAILBOX_MAP"
}

fix_perms() {
  if getent group dovecot >/dev/null 2>&1; then
    chown root:dovecot "$PASSWD_FILE" 2>/dev/null || true
    chmod 640 "$PASSWD_FILE" 2>/dev/null || true
  else
    chmod 600 "$PASSWD_FILE" 2>/dev/null || true
  fi
  chmod 644 "$MAILBOX_MAP" 2>/dev/null || true
}

rebuild_postfix_maps() {
  if command -v postmap >/dev/null 2>&1; then
    postmap "$MAILBOX_MAP" 2>/dev/null || true
    [ -f "$ALIASES_FILE" ] && postmap "$ALIASES_FILE" 2>/dev/null || true
  fi
  if command -v postfix >/dev/null 2>&1; then
    postfix reload >/dev/null 2>&1 || true
  fi
}

hash_password() {
  local plain="$1"
  if command -v doveadm >/dev/null 2>&1; then
    doveadm pw -s SHA512-CRYPT -p "$plain"
  else
    echo "ERROR: doveadm not found; cannot hash password." >&2
    exit 1
  fi
}

read_password_prompt() {
  local p1 p2
  read -rsp "Enter password: " p1
  echo >&2
  read -rsp "Confirm password: " p2
  echo >&2
  if [ -z "$p1" ]; then
    echo "ERROR: Password cannot be empty." >&2
    exit 1
  fi
  if [ "$p1" != "$p2" ]; then
    echo "ERROR: Passwords do not match." >&2
    exit 1
  fi
  printf '%s' "$p1"
}

sync_postmaster_alias() {
  local action="$1"
  local email="$2"
  [ -f "$ALIASES_FILE" ] || return 0

  local lower_email
  lower_email="$(printf '%s' "$email" | tr '[:upper:]' '[:lower:]')"
  local lower_domain
  lower_domain="$(printf '%s' "${DOMAIN_NAME:-}" | tr '[:upper:]' '[:lower:]')"

  # Only toggle bare 'postmaster' alias when managing postmaster@<DOMAIN_NAME> (or if DOMAIN_NAME unset, postmaster@*)
  if [[ "$lower_email" == "postmaster@${lower_domain}" ]] || { [ -z "$lower_domain" ] && [[ "$lower_email" == postmaster@* ]]; }; then
    if [ "$action" = "disable" ]; then
      if grep -qE '^postmaster[[:space:]]+' "$ALIASES_FILE"; then
        sed -i -E 's/^(postmaster[[:space:]]+)/# [managed by localuser] \1/' "$ALIASES_FILE"
        echo "Updated $ALIASES_FILE: disabled 'postmaster' forwarding so mail delivers directly to $email"
      fi
    elif [ "$action" = "restore" ]; then
      if ! grep -qE '^postmaster[[:space:]]+' "$ALIASES_FILE"; then
        if grep -qE '^# \[managed by localuser\] postmaster[[:space:]]+' "$ALIASES_FILE"; then
          sed -i -E 's/^# \[managed by localuser\] (postmaster[[:space:]]+)/\1/' "$ALIASES_FILE"
          echo "Updated $ALIASES_FILE: restored 'postmaster' forwarding alias"
        elif [ -n "${SPAM_EMAIL:-}" ]; then
          printf 'postmaster     %s\n' "$SPAM_EMAIL" >> "$ALIASES_FILE"
          echo "Updated $ALIASES_FILE: restored 'postmaster -> $SPAM_EMAIL' fallback"
        fi
      fi
    fi
  fi
}

cmd_add() {
  local email="${1:-}"
  local pass="${2:-}"
  [ -n "$email" ] || { usage; exit 1; }
  validate_email "$email"
  ensure_files

  if grep -qiE "^${email}:" "$PASSWD_FILE"; then
    echo "ERROR: Local user '$email' already exists. Use 'localuser passwd $email' to update password." >&2
    exit 1
  fi

  [ -n "$pass" ] || pass="$(read_password_prompt)"
  local hashed
  hashed="$(hash_password "$pass")"

  printf '%s:%s::::::\n' "$email" "$hashed" >> "$PASSWD_FILE"

  # Add to Postfix virtual_mailbox_maps
  if ! grep -qiE "^${email}[[:space:]]+" "$MAILBOX_MAP"; then
    printf '%s    %s/\n' "$email" "$email" >> "$MAILBOX_MAP"
  fi

  fix_perms
  sync_postmaster_alias "disable" "$email"
  rebuild_postfix_maps
  echo "OK: Created local account '$email' (login with full email '$email')."
}

cmd_passwd() {
  local email="${1:-}"
  local pass="${2:-}"
  [ -n "$email" ] || { usage; exit 1; }
  validate_email "$email"
  ensure_files

  if ! grep -qiE "^${email}:" "$PASSWD_FILE"; then
    echo "ERROR: Local user '$email' does not exist." >&2
    exit 1
  fi

  [ -n "$pass" ] || pass="$(read_password_prompt)"
  local hashed
  hashed="$(hash_password "$pass")"

  local tmp
  tmp="$(mktemp)"
  grep -viE "^${email}:" "$PASSWD_FILE" > "$tmp" || true
  printf '%s:%s::::::\n' "$email" "$hashed" >> "$tmp"
  mv -f "$tmp" "$PASSWD_FILE"

  fix_perms
  echo "OK: Updated password for local account '$email'."
}

cmd_del() {
  local email="${1:-}"
  [ -n "$email" ] || { usage; exit 1; }
  validate_email "$email"
  ensure_files

  local lower_email lower_domain
  lower_email="$(printf '%s' "$email" | tr '[:upper:]' '[:lower:]')"
  lower_domain="$(printf '%s' "${DOMAIN_NAME:-}" | tr '[:upper:]' '[:lower:]')"
  if [ -n "$lower_domain" ] && { [ "$lower_email" = "postmaster@${lower_domain}" ] || [ "$lower_email" = "spam@${lower_domain}" ]; }; then
    echo "ERROR: '$email' is a built-in system account and cannot be deleted. Use 'localuser passwd $email' to change its password." >&2
    exit 1
  fi

  if ! grep -qiE "^${email}:" "$PASSWD_FILE"; then
    echo "ERROR: Local user '$email' does not exist." >&2
    exit 1
  fi

  local tmp1 tmp2
  tmp1="$(mktemp)"
  grep -viE "^${email}:" "$PASSWD_FILE" > "$tmp1" || true
  mv -f "$tmp1" "$PASSWD_FILE"

  tmp2="$(mktemp)"
  grep -viE "^${email}[[:space:]]+" "$MAILBOX_MAP" > "$tmp2" || true
  mv -f "$tmp2" "$MAILBOX_MAP"

  fix_perms
  sync_postmaster_alias "restore" "$email"
  rebuild_postfix_maps
  echo "OK: Removed local account '$email' (mailbox files under /home/vmail/$email were preserved)."
}

cmd_list() {
  ensure_files
  if [ ! -s "$PASSWD_FILE" ]; then
    echo "(no local accounts configured)"
    return 0
  fi
  cut -d: -f1 "$PASSWD_FILE" | grep -v '^[[:space:]]*$' || true
}

ACTION="${1:-}"
shift || true

case "$ACTION" in
  add)    cmd_add "$@" ;;
  passwd) cmd_passwd "$@" ;;
  del)    cmd_del "$@" ;;
  list)   cmd_list ;;
  *)      usage; exit 1 ;;
esac
