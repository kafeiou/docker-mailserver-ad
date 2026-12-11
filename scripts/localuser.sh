#!/usr/bin/env bash
# /usr/local/bin/localuser (source: scripts/localuser.sh)
# =========================================================================
# Manage local virtual accounts with decoupled login username and email
# address (like AD sAMAccountName vs mail), independent of AD/LDAP.
#
# Usage:
#   localuser add <username> <email> [password]
#   localuser passwd <username> [new_password]
#   localuser del <username>
#   localuser list
# =========================================================================
set -euo pipefail

PASSWD_FILE="${LOCALUSER_PASSWD_FILE:-/etc/dovecot/local-users}"
USERDB_FILE="${LOCALUSER_USERDB_FILE:-/etc/dovecot/local-userdb}"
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
  localuser add <username> <email> [password]  Create a local account (login username decoupled from email)
  localuser passwd <username> [password]       Change password of an existing local account
  localuser del <username>                     Delete a local account (built-in postmaster/spam are protected)
  localuser list                               List all local accounts (USERNAME -> EMAIL)

Examples:
  localuser add sysadmin billing@test.com
  localuser passwd postmaster
  localuser passwd spam
EOF
}

validate_username() {
  local user="$1"
  if [[ ! "$user" =~ ^[A-Za-z0-9._-]+$ ]]; then
    echo "ERROR: Invalid login username '$user'. Use short account name (letters, digits, ., _, -; no '@')." >&2
    exit 1
  fi
}

validate_email() {
  local email="$1"
  if [[ ! "$email" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]]; then
    echo "ERROR: Invalid email format '$email'. Must be full address like billing@test.com" >&2
    exit 1
  fi
}

ensure_files() {
  mkdir -p "$(dirname "$PASSWD_FILE")" "$(dirname "$USERDB_FILE")" "$(dirname "$MAILBOX_MAP")"
  [ -f "$PASSWD_FILE" ] || touch "$PASSWD_FILE"
  [ -f "$USERDB_FILE" ] || touch "$USERDB_FILE"
  [ -f "$MAILBOX_MAP" ] || touch "$MAILBOX_MAP"
}

fix_perms() {
  if getent group dovecot >/dev/null 2>&1; then
    chown root:dovecot "$PASSWD_FILE" "$USERDB_FILE" 2>/dev/null || true
    chmod 640 "$PASSWD_FILE" "$USERDB_FILE" 2>/dev/null || true
  else
    chmod 600 "$PASSWD_FILE" "$USERDB_FILE" 2>/dev/null || true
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

get_email_for_user() {
  local user="$1"
  local line
  line="$(grep -iE "^${user}:" "$PASSWD_FILE" | head -n 1 || true)"
  if [ -z "$line" ]; then
    return 1
  fi
  # Extract user=<email> from extra_fields (field 8+)
  local extra
  extra="$(printf '%s' "$line" | cut -d: -f8-)"
  local email
  email="$(printf '%s' "$extra" | sed -nE 's/.*user=([^[:space:]]+).*/\1/p')"
  printf '%s' "$email"
}

sync_postmaster_alias() {
  local action="$1"
  local email="$2"
  [ -f "$ALIASES_FILE" ] || return 0

  local lower_email lower_domain
  lower_email="$(printf '%s' "$email" | tr '[:upper:]' '[:lower:]')"
  lower_domain="$(printf '%s' "${DOMAIN_NAME:-}" | tr '[:upper:]' '[:lower:]')"

  if [[ "$lower_email" == "postmaster@${lower_domain}" ]] || { [ -z "$lower_domain" ] && [[ "$lower_email" == postmaster@* ]]; }; then
    if [ "$action" = "disable" ]; then
      if grep -qE '^postmaster[[:space:]]+' "$ALIASES_FILE"; then
        sed -i -E 's/^(postmaster[[:space:]]+)/# [managed by localuser] \1/' "$ALIASES_FILE"
        echo "Updated $ALIASES_FILE: disabled 'postmaster' forwarding so mail delivers directly to $email"
      fi
    fi
  fi
}

cmd_add() {
  local user="${1:-}"
  local email="${2:-}"
  local pass="${3:-}"
  if [ -z "$user" ] || [ -z "$email" ]; then
    usage
    exit 1
  fi
  validate_username "$user"
  validate_email "$email"
  ensure_files

  if grep -qiE "^${user}:" "$PASSWD_FILE"; then
    echo "ERROR: Local login username '$user' already exists. Use 'localuser passwd $user' to update password." >&2
    exit 1
  fi
  if grep -qiE "^${email}:" "$USERDB_FILE"; then
    echo "ERROR: Local mailbox email '$email' is already assigned to another local account." >&2
    exit 1
  fi

  [ -n "$pass" ] || pass="$(read_password_prompt)"
  local hashed
  hashed="$(hash_password "$pass")"

  # passdb entry: keyed by login username, rewrites session user=<email>
  printf '%s:%s:1001:1001::/home/vmail/%s::user=%s\n' "$user" "$hashed" "$email" "$email" >> "$PASSWD_FILE"

  # userdb entry: keyed by email for LMTP & post-auth IMAP/POP3
  printf '%s::1001:1001::/home/vmail/%s::\n' "$email" "$email" >> "$USERDB_FILE"

  # Postfix virtual_mailbox_maps entry: keyed by email
  if ! grep -qiE "^${email}[[:space:]]+" "$MAILBOX_MAP"; then
    printf '%s    %s/\n' "$email" "$email" >> "$MAILBOX_MAP"
  fi

  fix_perms
  sync_postmaster_alias "disable" "$email"
  rebuild_postfix_maps
  echo "OK: Created local account login='$user' -> email='$email'."
}

cmd_passwd() {
  local user="${1:-}"
  local pass="${2:-}"
  [ -n "$user" ] || { usage; exit 1; }
  validate_username "$user"
  ensure_files

  local email
  email="$(get_email_for_user "$user" || true)"
  if [ -z "$email" ]; then
    echo "ERROR: Local login username '$user' does not exist." >&2
    exit 1
  fi

  [ -n "$pass" ] || pass="$(read_password_prompt)"
  local hashed
  hashed="$(hash_password "$pass")"

  local tmp
  tmp="$(mktemp)"
  grep -viE "^${user}:" "$PASSWD_FILE" > "$tmp" || true
  printf '%s:%s:1001:1001::/home/vmail/%s::user=%s\n' "$user" "$hashed" "$email" "$email" >> "$tmp"
  mv -f "$tmp" "$PASSWD_FILE"

  fix_perms
  echo "OK: Updated password for local account login='$user' (email='$email')."
}

cmd_del() {
  local user="${1:-}"
  [ -n "$user" ] || { usage; exit 1; }
  validate_username "$user"
  ensure_files

  local email
  email="$(get_email_for_user "$user" || true)"
  if [ -z "$email" ]; then
    echo "ERROR: Local login username '$user' does not exist." >&2
    exit 1
  fi

  local lower_email lower_domain
  lower_email="$(printf '%s' "$email" | tr '[:upper:]' '[:lower:]')"
  lower_domain="$(printf '%s' "${DOMAIN_NAME:-}" | tr '[:upper:]' '[:lower:]')"
  local is_builtin=0
  if [ -n "$lower_domain" ] && { [ "$lower_email" = "postmaster@${lower_domain}" ] || [ "$lower_email" = "spam@${lower_domain}" ]; }; then
    is_builtin=1
  elif [ -f "${LOCALUSER_DOMAINS_FILE:-/etc/postfix/domains}" ]; then
    local email_local="${lower_email%%@*}"
    local email_dom="${lower_email#*@}"
    if [ "$email_local" = "postmaster" ] || [ "$email_local" = "spam" ]; then
      if grep -qiE "^[[:space:]]*${email_dom}[[:space:]]*$" "${LOCALUSER_DOMAINS_FILE:-/etc/postfix/domains}"; then
        is_builtin=1
      fi
    fi
  fi
  if [ "$is_builtin" -eq 1 ] && [ "${LOCALUSER_ALLOW_BUILTIN_DEL:-0}" != "1" ]; then
    echo "ERROR: '$user' ($email) is a built-in system account and cannot be deleted. Use 'localuser passwd $user' to change its password (or 'maildomain del' to remove a secondary domain)." >&2
    exit 1
  fi

  local tmp1 tmp2 tmp3
  tmp1="$(mktemp)"
  grep -viE "^${user}:" "$PASSWD_FILE" > "$tmp1" || true
  mv -f "$tmp1" "$PASSWD_FILE"

  tmp2="$(mktemp)"
  grep -viE "^${email}:" "$USERDB_FILE" > "$tmp2" || true
  mv -f "$tmp2" "$USERDB_FILE"

  tmp3="$(mktemp)"
  grep -viE "^${email}[[:space:]]+" "$MAILBOX_MAP" > "$tmp3" || true
  mv -f "$tmp3" "$MAILBOX_MAP"

  fix_perms
  rebuild_postfix_maps
  echo "OK: Removed local account login='$user' (email='$email'; mailbox files under /home/vmail/$email were preserved)."
}

cmd_list() {
  ensure_files
  if [ ! -s "$PASSWD_FILE" ]; then
    echo "(no local accounts configured)"
    return 0
  fi
  printf '%-24s  %s\n' "USERNAME" "EMAIL"
  printf '%-24s  %s\n' "------------------------" "------------------------------"
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    local u extra e
    u="$(printf '%s' "$line" | cut -d: -f1)"
    extra="$(printf '%s' "$line" | cut -d: -f8-)"
    e="$(printf '%s' "$extra" | sed -nE 's/.*user=([^[:space:]]+).*/\1/p')"
    printf '%-24s  %s\n' "$u" "${e:-$u}"
  done < "$PASSWD_FILE"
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
