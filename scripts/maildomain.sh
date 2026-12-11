#!/usr/bin/env bash
# /usr/local/bin/maildomain (source: scripts/maildomain.sh)
# =========================================================================
# Multi-domain mail server management CLI for docker-Postfix-AD.
# Backward-compatible with legacy single-domain volumes (adopts PRIMARY
# domain & /etc/opendkim/keys/default.{private,txt} automatically).
#
# Usage:
#   maildomain list
#   maildomain add <domain>
#   maildomain dkim <domain>
#   maildomain check [domain]
#   maildomain del <domain>
# =========================================================================
set -euo pipefail

DOMAINS_FILE="${MAILDOMAIN_DOMAINS_FILE:-/etc/postfix/domains}"
HELO_CHECK="${MAILDOMAIN_HELO_CHECK:-/etc/postfix/helo_check}"
LOCAL_ONLY1="${MAILDOMAIN_LOCAL_ONLY1:-/etc/postfix/local_only_domains}"
LOCAL_ONLY2="${MAILDOMAIN_LOCAL_ONLY2:-/etc/postfix/local_only2_domains}"
ALIASES_FILE="${MAILDOMAIN_ALIASES_FILE:-/etc/postfix/aliases}"
USERDB_FILE="${MAILDOMAIN_USERDB_FILE:-/etc/dovecot/local-userdb}"
OPENDKIM_DIR="${MAILDOMAIN_OPENDKIM_DIR:-/etc/opendkim}"
RSPAMD_DKIM_DIR="${MAILDOMAIN_RSPAMD_DKIM_DIR:-/var/lib/rspamd/dkim}"
LOCALUSER_BIN="${MAILDOMAIN_LOCALUSER_BIN:-/usr/local/bin/localuser}"
ENV_FILE="${MAILDOMAIN_ENV_FILE:-/etc/dovecot/postlogin.env}"

if [ -f "$ENV_FILE" ]; then
  # shellcheck source=/dev/null
  . "$ENV_FILE"
fi

usage() {
  cat << 'EOF'
Usage:
  maildomain list             List all hosted domains (PRIMARY + SECONDARY) and status
  maildomain add <domain>     Add a secondary domain (Postfix, OpenDKIM, Rspamd, postmaster/spam)
  maildomain dkim <domain>    Show DNS records (MX, SPF, DKIM TXT, DMARC) for a domain
  maildomain check [domain]   Audit local config, DKIM keys, and live DNS records
  maildomain del <domain>     Remove a secondary domain (preserves /home/vmail mail files)

Examples:
  maildomain list
  maildomain add test2.com
  maildomain dkim test2.com
  maildomain check test2.com
  maildomain del test2.com
EOF
}

validate_domain() {
  local dom="$1"
  if [[ ! "$dom" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$ ]]; then
    echo "ERROR: Invalid domain name '$dom'. Use lowercase FQDN like test2.com" >&2
    exit 1
  fi
}

get_primary_domain() {
  if [ -f "$DOMAINS_FILE" ]; then
    grep -v '^[[:space:]]*$' "$DOMAINS_FILE" | head -n 1 | tr -d '\r\n ' | tr '[:upper:]' '[:lower:]'
  elif [ -n "${DOMAIN_NAME:-}" ]; then
    printf '%s' "$DOMAIN_NAME" | tr '[:upper:]' '[:lower:]'
  fi
}

domain_exists() {
  local dom="$1"
  [ -f "$DOMAINS_FILE" ] && grep -qiE "^[[:space:]]*${dom}[[:space:]]*$" "$DOMAINS_FILE"
}

resolve_dkim_paths() {
  # Sets DKIM_PRIV and DKIM_TXT for a domain (supports legacy primary path and per-domain subdir)
  local dom="$1"
  local primary
  primary="$(get_primary_domain)"
  if [ -f "${OPENDKIM_DIR}/keys/${dom}/default.private" ]; then
    DKIM_PRIV="${OPENDKIM_DIR}/keys/${dom}/default.private"
    DKIM_TXT="${OPENDKIM_DIR}/keys/${dom}/default.txt"
  elif [ "$dom" = "$primary" ] && [ -f "${OPENDKIM_DIR}/keys/default.private" ]; then
    DKIM_PRIV="${OPENDKIM_DIR}/keys/default.private"
    DKIM_TXT="${OPENDKIM_DIR}/keys/default.txt"
  else
    DKIM_PRIV="${OPENDKIM_DIR}/keys/${dom}/default.private"
    DKIM_TXT="${OPENDKIM_DIR}/keys/${dom}/default.txt"
  fi
}

reload_services() {
  if command -v postmap >/dev/null 2>&1; then
    for f in "$HELO_CHECK" "$LOCAL_ONLY1" "$LOCAL_ONLY2" "$ALIASES_FILE"; do
      [ -f "$f" ] && postmap "$f" 2>/dev/null || true
    done
  fi
  if command -v postfix >/dev/null 2>&1; then
    postfix reload >/dev/null 2>&1 || true
  fi
  if command -v supervisorctl >/dev/null 2>&1; then
    supervisorctl restart opendkim >/dev/null 2>&1 || true
  fi
}

print_dns_records() {
  local dom="$1"
  local mail_host="${HOST_NAME:-mail.$(get_primary_domain)}"
  resolve_dkim_paths "$dom"

  echo "========================================================================="
  echo "  DNS Records for: ${dom}  (Shared Mail Host: ${mail_host})"
  echo "-------------------------------------------------------------------------"
  echo "  1) MX Record:"
  echo "     ${dom}.        IN  MX   10 ${mail_host}."
  echo ""
  echo "  2) SPF Record (TXT):"
  echo "     ${dom}.        IN  TXT  \"v=spf1 mx a:${mail_host} ~all\""
  echo ""
  echo "  3) DKIM Record (TXT - default._domainkey.${dom}):"
  if [ -f "$DKIM_TXT" ]; then
    sed 's/^/     /' "$DKIM_TXT"
  else
    echo "     [MISSING] DKIM public key file not found at ${DKIM_TXT}"
  fi
  echo ""
  echo "  4) DMARC Record (TXT - _dmarc.${dom}):"
  echo "     _dmarc.${dom}. IN  TXT  \"v=DMARC1; p=quarantine; rua=mailto:postmaster@${dom}\""
  echo "========================================================================="
}

cmd_list() {
  if [ ! -f "$DOMAINS_FILE" ] || [ ! -s "$DOMAINS_FILE" ]; then
    echo "(no domains configured in $DOMAINS_FILE)"
    return 0
  fi
  local primary
  primary="$(get_primary_domain)"
  printf '%-28s %-10s %-10s %-24s\n' "DOMAIN" "ROLE" "DKIM_KEY" "BUILTIN_MAILBOXES"
  printf '%-28s %-10s %-10s %-24s\n' "----------------------------" "----------" "----------" "------------------------"
  while IFS= read -r raw; do
    local dom
    dom="$(printf '%s' "$raw" | tr -d '\r\n ' | tr '[:upper:]' '[:lower:]')"
    [ -z "$dom" ] && continue
    local role="SECONDARY"
    [ "$dom" = "$primary" ] && role="PRIMARY"
    resolve_dkim_paths "$dom"
    local dkim_st="MISSING"
    [ -f "$DKIM_PRIV" ] && dkim_st="OK"
    local pm_ok="no" sp_ok="no"
    if [ -f "$USERDB_FILE" ]; then
      grep -qiE "^postmaster@${dom}:" "$USERDB_FILE" && pm_ok="ok"
      grep -qiE "^spam@${dom}:" "$USERDB_FILE" && sp_ok="ok"
    fi
    printf '%-28s %-10s %-10s postmaster:%s, spam:%s\n' "$dom" "$role" "$dkim_st" "$pm_ok" "$sp_ok"
  done < "$DOMAINS_FILE"
}

cmd_add() {
  local dom
  dom="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
  [ -n "$dom" ] || { usage; exit 1; }
  validate_domain "$dom"

  if domain_exists "$dom"; then
    echo "ERROR: Domain '$dom' is already configured in $DOMAINS_FILE." >&2
    exit 1
  fi

  # 1. Postfix domain & protection tables
  printf '%s\n' "$dom" >> "$DOMAINS_FILE"
  if [ -f "$HELO_CHECK" ] && ! grep -qiE "^${dom}[[:space:]]+" "$HELO_CHECK"; then
    printf '%s\tREJECT\n' "$dom" >> "$HELO_CHECK"
  fi
  if [ -f "$LOCAL_ONLY1" ] && ! grep -qiE "^${dom}[[:space:]]+" "$LOCAL_ONLY1"; then
    printf '%s\tOK\n' "$dom" >> "$LOCAL_ONLY1"
  fi
  if [ -f "$LOCAL_ONLY2" ] && ! grep -qiE "^${dom}[[:space:]]+" "$LOCAL_ONLY2"; then
    printf '%s\tOK\n' "$dom" >> "$LOCAL_ONLY2"
  fi

  # 2. Per-domain RFC aliases (abuse & mailer-daemon -> postmaster@<dom>)
  if [ -f "$ALIASES_FILE" ]; then
    if ! grep -qiE "^abuse@${dom}[[:space:]]+" "$ALIASES_FILE"; then
      printf 'abuse@%s\tpostmaster@%s\n' "$dom" "$dom" >> "$ALIASES_FILE"
    fi
    if ! grep -qiE "^mailer-daemon@${dom}[[:space:]]+" "$ALIASES_FILE"; then
      printf 'mailer-daemon@%s\tpostmaster@%s\n' "$dom" "$dom" >> "$ALIASES_FILE"
    fi
  fi

  # 3. Generate 2048-bit RSA OpenDKIM key & update KeyTable/SigningTable/TrustedHosts
  local keydir="${OPENDKIM_DIR}/keys/${dom}"
  mkdir -p "$keydir"
  if [ ! -f "${keydir}/default.private" ]; then
    if command -v opendkim-genkey >/dev/null 2>&1; then
      (cd "$keydir" && opendkim-genkey -b 2048 -r -s default -d "$dom")
    else
      echo "WARNING: opendkim-genkey not found; skipped DKIM key generation." >&2
    fi
  fi
  if [ -f "${keydir}/default.private" ]; then
    chown -R opendkim:opendkim "$keydir" 2>/dev/null || true
    chmod 600 "${keydir}/default.private" 2>/dev/null || true
    mkdir -p "$RSPAMD_DKIM_DIR"
    cp -f "${keydir}/default.private" "${RSPAMD_DKIM_DIR}/${dom}.dkim.key"
    chown _rspamd:_rspamd "${RSPAMD_DKIM_DIR}/${dom}.dkim.key" 2>/dev/null || true
    chmod 600 "${RSPAMD_DKIM_DIR}/${dom}.dkim.key" 2>/dev/null || true
  fi

  local key_entry="default._domainkey.${dom} ${dom}:default:${keydir}/default.private"
  local sign_entry="*@${dom} default._domainkey.${dom}"
  touch "${OPENDKIM_DIR}/KeyTable" "${OPENDKIM_DIR}/SigningTable" "${OPENDKIM_DIR}/TrustedHosts"
  grep -Fqx "$key_entry" "${OPENDKIM_DIR}/KeyTable" || printf '%s\n' "$key_entry" >> "${OPENDKIM_DIR}/KeyTable"
  grep -Fqx "$sign_entry" "${OPENDKIM_DIR}/SigningTable" || printf '%s\n' "$sign_entry" >> "${OPENDKIM_DIR}/SigningTable"
  grep -qiE "^${dom}$" "${OPENDKIM_DIR}/TrustedHosts" || printf '%s\n' "$dom" >> "${OPENDKIM_DIR}/TrustedHosts"
  chown -R opendkim:opendkim "$OPENDKIM_DIR" 2>/dev/null || true

  # 4. Create dedicated built-in local accounts (postmaster_<dom> & spam_<dom>)
  local created_lines=""
  local pm_user="postmaster_${dom}"
  local sp_user="spam_${dom}"
  if [ -x "$LOCALUSER_BIN" ]; then
    local pw_pm pw_sp
    pw_pm="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 16)"
    pw_sp="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 16)"
    "$LOCALUSER_BIN" add "$pm_user" "postmaster@${dom}" "$pw_pm" >/dev/null 2>&1 || true
    "$LOCALUSER_BIN" add "$sp_user" "spam@${dom}" "$pw_sp" >/dev/null 2>&1 || true
    created_lines+="  Login: ${pm_user}  |  Email: postmaster@${dom}  |  Password: ${pw_pm}\n"
    created_lines+="  Login: ${sp_user}  |  Email: spam@${dom}  |  Password: ${pw_sp}\n"
  fi

  # 5. Reload services
  reload_services

  echo "OK: Secondary domain '${dom}' added successfully."
  if [ -n "$created_lines" ]; then
    echo ""
    echo "========================================================================="
    echo "  BUILT-IN LOCAL ACCOUNTS FOR ${dom} (shown ONCE)"
    echo "-------------------------------------------------------------------------"
    printf "%b" "$created_lines"
    echo "-------------------------------------------------------------------------"
    echo "  Change password anytime: localuser passwd ${pm_user} / ${sp_user}"
    echo "========================================================================="
  fi
  echo ""
  print_dns_records "$dom"
}

cmd_dkim() {
  local dom
  dom="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
  [ -n "$dom" ] || dom="$(get_primary_domain)"
  [ -n "$dom" ] || { usage; exit 1; }
  validate_domain "$dom"
  if ! domain_exists "$dom"; then
    echo "ERROR: Domain '$dom' is not configured in $DOMAINS_FILE." >&2
    exit 1
  fi
  print_dns_records "$dom"
}

check_one_domain() {
  local dom="$1"
  local primary
  primary="$(get_primary_domain)"
  echo "=== Checking domain: ${dom} ($([ "$dom" = "$primary" ] && echo PRIMARY || echo SECONDARY)) ==="

  resolve_dkim_paths "$dom"
  [ -f "$DKIM_PRIV" ] && echo "  [OK]   OpenDKIM private key: $DKIM_PRIV" || echo "  [WARN] OpenDKIM private key missing: $DKIM_PRIV"
  [ -f "${RSPAMD_DKIM_DIR}/${dom}.dkim.key" ] && echo "  [OK]   Rspamd DKIM key: ${RSPAMD_DKIM_DIR}/${dom}.dkim.key" || echo "  [WARN] Rspamd DKIM key missing: ${RSPAMD_DKIM_DIR}/${dom}.dkim.key"
  grep -q "default._domainkey.${dom}" "${OPENDKIM_DIR}/KeyTable" 2>/dev/null && echo "  [OK]   OpenDKIM KeyTable entry present" || echo "  [WARN] OpenDKIM KeyTable entry missing"
  grep -q "@${dom}" "${OPENDKIM_DIR}/SigningTable" 2>/dev/null && echo "  [OK]   OpenDKIM SigningTable entry present" || echo "  [WARN] OpenDKIM SigningTable entry missing"

  if [ -f "$USERDB_FILE" ] && grep -qiE "^postmaster@${dom}:" "$USERDB_FILE"; then
    echo "  [OK]   Built-in mailbox: postmaster@${dom}"
  else
    echo "  [WARN] Built-in mailbox missing: postmaster@${dom}"
  fi
  if [ -f "$USERDB_FILE" ] && grep -qiE "^spam@${dom}:" "$USERDB_FILE"; then
    echo "  [OK]   Built-in mailbox: spam@${dom}"
  else
    echo "  [WARN] Built-in mailbox missing: spam@${dom}"
  fi

  if command -v dig >/dev/null 2>&1; then
    local mx spf dkim_dns
    mx="$(dig +short +time=3 +tries=1 MX "$dom" 2>/dev/null | head -n 1 || true)"
    spf="$(dig +short +time=3 +tries=1 TXT "$dom" 2>/dev/null | grep -i 'v=spf1' | head -n 1 || true)"
    dkim_dns="$(dig +short +time=3 +tries=1 TXT "default._domainkey.${dom}" 2>/dev/null | grep -i 'v=DKIM1' | head -n 1 || true)"
    [ -n "$mx" ] && echo "  [OK]   DNS MX: $mx" || echo "  [WARN] DNS MX not found for $dom"
    [ -n "$spf" ] && echo "  [OK]   DNS SPF: $spf" || echo "  [WARN] DNS SPF not found for $dom"
    [ -n "$dkim_dns" ] && echo "  [OK]   DNS DKIM TXT (default._domainkey.${dom}) published" || echo "  [WARN] DNS DKIM TXT not found for default._domainkey.${dom}"
  fi
}

cmd_check() {
  local target="${1:-}"
  if [ -n "$target" ]; then
    target="$(printf '%s' "$target" | tr '[:upper:]' '[:lower:]')"
    validate_domain "$target"
    if ! domain_exists "$target"; then
      echo "ERROR: Domain '$target' is not configured in $DOMAINS_FILE." >&2
      exit 1
    fi
    check_one_domain "$target"
  else
    while IFS= read -r raw; do
      local dom
      dom="$(printf '%s' "$raw" | tr -d '\r\n ' | tr '[:upper:]' '[:lower:]')"
      [ -z "$dom" ] && continue
      check_one_domain "$dom"
    done < "$DOMAINS_FILE"
  fi
}

strip_matching_lines() {
  local file="$1"
  local pattern="$2"
  [ -f "$file" ] || return 0
  local tmp
  tmp="$(mktemp)"
  grep -viE "$pattern" "$file" > "$tmp" || true
  mv -f "$tmp" "$file"
}

cmd_del() {
  local dom
  dom="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
  [ -n "$dom" ] || { usage; exit 1; }
  validate_domain "$dom"

  local primary
  primary="$(get_primary_domain)"
  if [ "$dom" = "$primary" ]; then
    echo "ERROR: Cannot delete PRIMARY domain '${dom}'." >&2
    exit 1
  fi
  if ! domain_exists "$dom"; then
    echo "ERROR: Domain '${dom}' is not configured in $DOMAINS_FILE." >&2
    exit 1
  fi

  local esc_dom
  esc_dom="$(printf '%s' "$dom" | sed 's/\./\\./g')"

  # 1. Remove from Postfix tables
  strip_matching_lines "$DOMAINS_FILE" "^[[:space:]]*${esc_dom}[[:space:]]*$"
  strip_matching_lines "$HELO_CHECK" "^${esc_dom}[[:space:]]+"
  strip_matching_lines "$LOCAL_ONLY1" "^${esc_dom}[[:space:]]+"
  strip_matching_lines "$LOCAL_ONLY2" "^${esc_dom}[[:space:]]+"
  strip_matching_lines "$ALIASES_FILE" "^(abuse|mailer-daemon|postmaster)@${esc_dom}[[:space:]]+"

  # 2. Remove OpenDKIM & Rspamd DKIM keys/entries
  strip_matching_lines "${OPENDKIM_DIR}/KeyTable" "^default\._domainkey\.${esc_dom}[[:space:]]+"
  strip_matching_lines "${OPENDKIM_DIR}/SigningTable" "^\*@${esc_dom}[[:space:]]+"
  strip_matching_lines "${OPENDKIM_DIR}/TrustedHosts" "^${esc_dom}$"
  rm -rf "${OPENDKIM_DIR}/keys/${dom}"
  rm -f "${RSPAMD_DKIM_DIR}/${dom}.dkim.key"

  # 3. Remove domain built-in local accounts (preserving /home/vmail/*@<dom>)
  if [ -x "$LOCALUSER_BIN" ]; then
    LOCALUSER_ALLOW_BUILTIN_DEL=1 "$LOCALUSER_BIN" del "postmaster_${dom}" >/dev/null 2>&1 || true
    LOCALUSER_ALLOW_BUILTIN_DEL=1 "$LOCALUSER_BIN" del "spam_${dom}" >/dev/null 2>&1 || true
  fi

  # 4. Reload services
  reload_services
  echo "OK: Removed secondary domain '${dom}' (existing mailbox files under /home/vmail/*@${dom} were preserved)."
}

ACTION="${1:-}"
shift || true

case "$ACTION" in
  list)  cmd_list ;;
  add)   cmd_add "$@" ;;
  dkim)  cmd_dkim "$@" ;;
  check) cmd_check "$@" ;;
  del)   cmd_del "$@" ;;
  *)     usage; exit 1 ;;
esac
