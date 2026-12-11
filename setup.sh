#!/bin/bash 

if [ -z "${DOMAIN_NAME}" ] && [ -f "/etc/postfix/domains" ]; then
  DETECTED_DOMAIN=$(head -n 1 /etc/postfix/domains 2>/dev/null | tr -d '\r\n ')
  if [ -n "${DETECTED_DOMAIN}" ] && [ "${DETECTED_DOMAIN}" != "DOMAIN_NAME" ]; then
    DOMAIN_NAME="${DETECTED_DOMAIN}"
  fi
fi

if [ -z "${DOMAIN_NAME}" ]; then
  echo "ERROR: DOMAIN_NAME environment variable is required! Exiting..." >&2
  exit 1
fi

if [ -n "${DOMAIN_NAME}" ]; then
 sed -i "s/DOMAIN_NAME/${DOMAIN_NAME}/g" /etc/postfix/main.cf
 sed -i "s/DOMAIN_NAME/${DOMAIN_NAME}/g" /etc/postfix/local-host-names
 sed -i "s/DOMAIN_NAME/${DOMAIN_NAME}/g" /etc/postfix/helo_check 
 sed -i "s/DOMAIN_NAME/${DOMAIN_NAME}/g" /etc/postfix/domains
 sed -i "s/DOMAIN_NAME/${DOMAIN_NAME}/g" /etc/postfix/local_only_domains
 sed -i "s/DOMAIN_NAME/${DOMAIN_NAME}/g" /etc/postfix/local_only2_domains
 sed -i "s/DOMAIN_NAME/${DOMAIN_NAME}/g" /etc/opendkim/opendkim.conf
 sed -i "s/DOMAIN_NAME/${DOMAIN_NAME}/g" /etc/opendkim/TrustedHosts
 sed -i "s/DOMAIN_NAME/${DOMAIN_NAME}/g" /etc/opendkim/SigningTable
 sed -i "s/DOMAIN_NAME/${DOMAIN_NAME}/g" /etc/opendkim/KeyTable
fi

if [ -n "${HOST_NAME}" ]; then
 sed -i "s/HOST_NAME/${HOST_NAME}/g" /etc/postfix/main.cf
 sed -i "s/HOST_NAME/${HOST_NAME}/g" /etc/postfix/local-host-names
 sed -i "s/HOST_NAME/${HOST_NAME}/g" /etc/dovecot/conf.d/10-ssl.conf
 sed -i "s/HOST_NAME/${HOST_NAME}/g" /etc/opendkim/TrustedHosts
 if [ ! -f "/etc/letsencrypt/live/${HOST_NAME}/fullchain.pem" ];  then
  /make_fake_cert.sh ${HOST_NAME}
 fi
fi

if [ -n "${SEARCH_BASE}" ]; then
 sed -i "s/SEARCH_BASE/${SEARCH_BASE}/g" /etc/postfix/ldap-users.cf
 sed -i "s/SEARCH_BASE/${SEARCH_BASE}/g" /etc/postfix/ldap-aliases.cf
 sed -i "s/SEARCH_BASE/${SEARCH_BASE}/g" /etc/postfix/ldap-local_only.cf
 sed -i "s/SEARCH_BASE/${SEARCH_BASE}/g" /etc/postfix/ldap-local_only2.cf
 sed -i "s/SEARCH_BASE/${SEARCH_BASE}/g" /etc/postfix/saslauthd.conf 
 sed -i "s/SEARCH_BASE/${SEARCH_BASE}/g" /etc/dovecot/dovecot-ldap.conf.ext 
 sed -i "s/SEARCH_BASE/${SEARCH_BASE}/g" /etc/dovecot/dovecot-ldap2.conf.ext 
fi
# -------------------------------------------------------------
# LDAP / LDAPS (Port 389 / 636 TLS) 連線模式配置
# -------------------------------------------------------------
ENABLE_LDAPS=${ENABLE_LDAPS:-false}

if [ "${ENABLE_LDAPS,,}" = "true" ] || [ "${ENABLE_LDAPS}" = "1" ]; then
  echo "Enabling LDAPS (Port 636 / TLS)..."
  # 1. Postfix LDAP 改為 LDAPS 636 + tls_require_cert = no
  sed -i "s/server_host = HOST_IP/server_host = ldaps:\/\/HOST_IP:636\ntls_require_cert = no/g" /etc/postfix/ldap-users.cf
  sed -i "s/server_host = HOST_IP/server_host = ldaps:\/\/HOST_IP:636\ntls_require_cert = no/g" /etc/postfix/ldap-aliases.cf
  sed -i "s/server_host = HOST_IP/server_host = ldaps:\/\/HOST_IP:636\ntls_require_cert = no/g" /etc/postfix/ldap-local_only.cf
  sed -i "s/server_host = HOST_IP/server_host = ldaps:\/\/HOST_IP:636\ntls_require_cert = no/g" /etc/postfix/ldap-local_only2.cf
  
  # 2. Dovecot LDAP 改為 uris = ldaps://HOST_IP:636 + tls_require_cert = never
  sed -i "s/hosts = HOST_IP:389/uris = ldaps:\/\/HOST_IP:636\ntls_require_cert = never/g" /etc/dovecot/dovecot-ldap.conf.ext
  sed -i "s/hosts = HOST_IP:389/uris = ldaps:\/\/HOST_IP:636\ntls_require_cert = never/g" /etc/dovecot/dovecot-ldap2.conf.ext
  
  # 3. SASL 改為 ldaps://HOST_IP:636/ + ldap_ssl: yes + ldap_tls_check_peer: no
  sed -i "s/ldap_servers: ldap:\/\/HOST_IP:389\//ldap_servers: ldaps:\/\/HOST_IP:636\/\nldap_ssl: yes\nldap_tls_check_peer: no/g" /etc/postfix/saslauthd.conf
fi

if [ -n "${HOST_IP}" ]; then
 sed -i "s/HOST_IP/${HOST_IP}/g" /etc/postfix/ldap-users.cf
 sed -i "s/HOST_IP/${HOST_IP}/g" /etc/postfix/ldap-aliases.cf
 sed -i "s/HOST_IP/${HOST_IP}/g" /etc/postfix/ldap-local_only.cf
 sed -i "s/HOST_IP/${HOST_IP}/g" /etc/postfix/ldap-local_only2.cf
 sed -i "s/HOST_IP/${HOST_IP}/g" /etc/postfix/saslauthd.conf 
 sed -i "s/HOST_IP/${HOST_IP}/g" /etc/dovecot/dovecot-ldap.conf.ext 
 sed -i "s/HOST_IP/${HOST_IP}/g" /etc/dovecot/dovecot-ldap2.conf.ext 
 sed -i "s/HOST_IP/${HOST_IP}/g" /etc/crontab
 
fi

if [ -n "${BIND_DN}" ]; then
 sed -i "s/BIND_DN/${BIND_DN}/g" /etc/postfix/ldap-users.cf
 sed -i "s/BIND_DN/${BIND_DN}/g" /etc/postfix/ldap-aliases.cf
 sed -i "s/BIND_DN/${BIND_DN}/g" /etc/postfix/ldap-local_only.cf
 sed -i "s/BIND_DN/${BIND_DN}/g" /etc/postfix/ldap-local_only2.cf
 sed -i "s/BIND_DN/${BIND_DN}/g" /etc/postfix/saslauthd.conf
 sed -i "s/BIND_DN/${BIND_DN}/g" /etc/dovecot/dovecot-ldap.conf.ext 
 sed -i "s/BIND_DN/${BIND_DN}/g" /etc/dovecot/dovecot-ldap2.conf.ext 
fi

if [ -n "${BIND_PW}" ]; then
 SAFE_BIND_PW=$(printf '%s\n' "${BIND_PW}" | sed -e 's/[\/&]/\\&/g')
 sed -i "s/BIND_PW/${SAFE_BIND_PW}/g" /etc/postfix/ldap-users.cf
 sed -i "s/BIND_PW/${SAFE_BIND_PW}/g" /etc/postfix/ldap-aliases.cf
 sed -i "s/BIND_PW/${SAFE_BIND_PW}/g" /etc/postfix/ldap-local_only.cf
 sed -i "s/BIND_PW/${SAFE_BIND_PW}/g" /etc/postfix/ldap-local_only2.cf
 sed -i "s/BIND_PW/${SAFE_BIND_PW}/g" /etc/postfix/saslauthd.conf
 sed -i "s/BIND_PW/${SAFE_BIND_PW}/g" /etc/dovecot/dovecot-ldap.conf.ext 
 sed -i "s/BIND_PW/${SAFE_BIND_PW}/g" /etc/dovecot/dovecot-ldap2.conf.ext 
fi

if [ -n "${ALIASES}" ]; then
 sed -i "s/ALIASES/${ALIASES}/g" /etc/postfix/ldap-aliases.cf
else
 sed -i "s/\,ldap\:\/etc\/postfix\/ldap-aliases\.cf/ /g" /etc/postfix/main.cf
fi

if [ -n "${MY_NETWORKS}" ]; then
 SAFE_MY_NETWORKS=$(printf '%s\n' "${MY_NETWORKS}" | sed -e 's/[\/&]/\\&/g')
 sed -i "s/MY_NETWORKS/${SAFE_MY_NETWORKS}/g" /etc/postfix/main.cf
else
 sed -i "s/\,MY_NETWORKS/ /g" /etc/postfix/main.cf
fi

# 內建系統隔離信箱（固定為本機帳號 spam@<DOMAIN_NAME>，不再依賴 SPAM_EMAIL 環境變數或 LDAP）
SPAM_EMAIL="spam@${DOMAIN_NAME}"

# 舊 Volume 平滑升級：同步多網域動態垃圾信隔離腳本 (quarantine_redirect.lua & autoreply_handler.sieve)
if [ -f "/usr/local/share/kafeiou-multidomain/quarantine_redirect.lua" ]; then
  if [ ! -f "/etc/rspamd/kafeiou.d/quarantine_redirect.lua" ] || ! grep -q "del_rcpt" /etc/rspamd/kafeiou.d/quarantine_redirect.lua; then
    mkdir -p /etc/rspamd/kafeiou.d
    cp -f /usr/local/share/kafeiou-multidomain/quarantine_redirect.lua /etc/rspamd/kafeiou.d/quarantine_redirect.lua
    chown _rspamd:_rspamd /etc/rspamd/kafeiou.d/quarantine_redirect.lua 2>/dev/null || true
  fi
fi
if [ -f "/etc/postfix/milter_header_checks" ] && grep -qE 'REDIRECT' /etc/postfix/milter_header_checks; then
  # 移除舊版單網域硬寫 REDIRECT，避免蓋掉多網域 quarantine_redirect.lua 的 spam@<domain>
  sed -i -E 's|^(/.*REDIRECT.*)|# [migrated to multi-domain milter] \1|' /etc/postfix/milter_header_checks
fi
if [ -f "/usr/local/share/kafeiou-multidomain/autoreply_handler.sieve" ]; then
  if [ ! -f "/etc/dovecot/sieve/global/autoreply_handler.sieve" ] || ! grep -q "rcpt_domain" /etc/dovecot/sieve/global/autoreply_handler.sieve; then
    mkdir -p /etc/dovecot/sieve/global
    cp -f /usr/local/share/kafeiou-multidomain/autoreply_handler.sieve /etc/dovecot/sieve/global/autoreply_handler.sieve
  fi
fi

sed -i "s/SPAM_EMAIL/${SPAM_EMAIL}/g" /etc/postfix/milter_header_checks
sed -i "s/SPAM_EMAIL/${SPAM_EMAIL}/g" /etc/rspamd/kafeiou.d/quarantine_redirect.lua
sed -i "s/SPAM_EMAIL/${SPAM_EMAIL}/g" /etc/postfix/aliases
if [ -f "/etc/dovecot/sieve/global/autoreply_handler.sieve" ]; then
  sed -i "s/SPAM_EMAIL/${SPAM_EMAIL}/g" /etc/dovecot/sieve/global/autoreply_handler.sieve
fi


# -------------------------------------------------------------
# Quota 儲存配額防護一律啟用 (預設 50GB 與 Volume 平滑升級)
# -------------------------------------------------------------
sed -i "s/QUOTA_MAIN/check_policy_service inet\:localhost\:12340/g" /etc/postfix/main.cf
sed -i "s/QUOTA_MAIL/quota/g" /etc/dovecot/conf.d/10-mail.conf
sed -i "s/QUOTA_IMAP/imap_quota/g" /etc/dovecot/conf.d/20-imap.conf

# Volume 掛載舊版 20G 自動平滑升級至 50G（保留管理者自訂非 20G 數值）
if [ -f "/etc/dovecot/conf.d/90-quota.conf" ]; then
  if grep -q "quota_rule = \*:storage=20G" /etc/dovecot/conf.d/90-quota.conf; then
    sed -i "s/quota_rule = \*:storage=20G/quota_rule = \*:storage=50G/g" /etc/dovecot/conf.d/90-quota.conf
  fi
  # 確保 Volume 內的 90-quota.conf 具備 quota-warning 設定
  if ! grep -q "service quota-warning" /etc/dovecot/conf.d/90-quota.conf; then
    cat << 'EOF' >> /etc/dovecot/conf.d/90-quota.conf

plugin {
  quota_warning = storage=95%% quota-warning 95 %u
}

service quota-warning {
  executable = script /usr/lib/dovecot/sieve-pipe/quota_warning.sh
  user = vmail
  unix_listener quota-warning {
    user = vmail
    mode = 0660
  }
}
EOF
  fi
fi

if [ -n "${TZ}" ] ; then
 TZ="${TZ}"; export TZ ;
else
 TZ="Asia/Taipei"; export TZ ;
fi 

if [ ! -f "/etc/opendkim/keys/default.private" ];  then
  /usr/sbin/opendkim-genkey -b 2048 -r -s default -d "${DOMAIN_NAME}" ;
  /usr/bin/cp default.* /etc/opendkim/keys
  /usr/bin/mkdir -p  /var/lib/rspamd/dkim
  /usr/bin/cp default.private /var/lib/rspamd/dkim/${DOMAIN_NAME}.dkim.key
fi

if [ ! -f "/etc/dovecot/dh.pem" ]; then
  echo "Generating 2048-bit Diffie-Hellman parameters for TLS (takes ~10s)..."
  /usr/bin/openssl dhparam 2048 > /etc/dovecot/dh.pem
fi

/usr/bin/chown -R vmail:vmail /home/vmail&
chown -R opendkim:opendkim /etc/opendkim
postmap /etc/postfix/local_only_domains
postmap /etc/postfix/local_only2_domains
postmap /etc/postfix/helo_check
postmap /etc/postfix/sender_bcc
postmap /etc/postfix/recipient_bcc

chown -R _rspamd:_rspamd /etc/rspamd/local.d
chown -R _rspamd:_rspamd /etc/rspamd/kafeiou.d
chown -R _rspamd:_rspamd /var/lib/rspamd

# 安全加固（舊 Volume 平滑升級）：停用 Rspamd controller 透過非本機 TCP 讀取本機檔案/SHM
if [ -f "/etc/rspamd/local.d/worker-controller.inc" ] && ! grep -q "allow_file_and_shm_inputs" /etc/rspamd/local.d/worker-controller.inc; then
  echo "allow_file_and_shm_inputs = false;" >> /etc/rspamd/local.d/worker-controller.inc
  chown _rspamd:_rspamd /etc/rspamd/local.d/worker-controller.inc
fi

# -------------------------------------------------------------
# 系統 SBOM (Software Bill of Materials) 啟動生成與 Rspamd Web UI 整合
# -------------------------------------------------------------
if [ -f "/usr/lib/dovecot/sieve-pipe/generate_sbom.py" ]; then
  /usr/bin/python3 /usr/lib/dovecot/sieve-pipe/generate_sbom.py --output /var/lib/rspamd/sbom-cache.json 2>/dev/null || true
  if [ -f "/var/lib/rspamd/sbom-cache.json" ]; then
    chown root:_rspamd /var/lib/rspamd/sbom-cache.json
    chmod 0644 /var/lib/rspamd/sbom-cache.json
  fi
fi

# 舊 /etc/rspamd Volume 平滑升級：自動補齊 sbom_map.lua 與 rspamd.local.lua 載入項
if [ ! -f "/etc/rspamd/kafeiou.d/sbom_map.lua" ] && [ -f "/usr/local/share/kafeiou-sbom/sbom_map.lua" ]; then
  mkdir -p /etc/rspamd/kafeiou.d
  cp -f /usr/local/share/kafeiou-sbom/sbom_map.lua /etc/rspamd/kafeiou.d/sbom_map.lua
  chown _rspamd:_rspamd /etc/rspamd/kafeiou.d/sbom_map.lua
fi
if [ -f "/etc/rspamd/rspamd.local.lua" ] && ! grep -q "sbom_map.lua" /etc/rspamd/rspamd.local.lua; then
  printf '\n-- 註冊系統 SBOM 唯讀 Map（供受密碼保護的 /sbom.html 查詢）\npcall(dofile, "/etc/rspamd/kafeiou.d/sbom_map.lua")\n' >> /etc/rspamd/rspamd.local.lua
fi

# 冪等注入 SBOM 導覽連結至 Rspamd Web UI (index.html)，升級 Rspamd 後仍可自動恢復
if [ -f "/usr/share/rspamd/www/index.html" ] && ! grep -q "sbom.html" /usr/share/rspamd/www/index.html; then
  /usr/bin/python3 -c '
import re, pathlib
p = pathlib.Path("/usr/share/rspamd/www/index.html")
html = p.read_text(encoding="utf-8", errors="replace")
link = "<li class=\"nav-item\"><a class=\"nav-link\" href=\"sbom.html\" target=\"_blank\" rel=\"noopener\">SBOM</a></li>"
# Insert before the first </ul> closing the main navbar tab list
updated, n = re.subn(r"(<ul[^>]*nav-tabs[^>]*>.*?)(</ul>)", r"\1" + link + r"\2", html, count=1, flags=re.S)
if n == 0:
    updated, n = re.subn(r"(<ul[^>]*navbar-nav[^>]*>.*?)(</ul>)", r"\1" + link + r"\2", html, count=1, flags=re.S)
if n > 0:
    p.write_text(updated, encoding="utf-8")
' 2>/dev/null || true
fi
/usr/sbin/postmap /etc/postfix/aliases
/usr/sbin/postalias lmdb:/etc/aliases

# -------------------------------------------------------------
# 可選本機虛擬帳號機制 (Local Virtual Accounts, e.g. postmaster)
# 預設為空，不影響現有 AD/LDAP 帳號；支援舊 Volume 平滑升級
# -------------------------------------------------------------
touch /etc/dovecot/local-users /etc/dovecot/local-userdb
if getent group dovecot >/dev/null 2>&1; then
  chown root:dovecot /etc/dovecot/local-users /etc/dovecot/local-userdb
  chmod 640 /etc/dovecot/local-users /etc/dovecot/local-userdb
else
  chmod 600 /etc/dovecot/local-users /etc/dovecot/local-userdb
fi

if [ -f "/usr/local/share/kafeiou-dovecot/auth-passwdfile.conf.ext" ]; then
  mkdir -p /etc/dovecot/conf.d
  cp -f /usr/local/share/kafeiou-dovecot/auth-passwdfile.conf.ext /etc/dovecot/conf.d/auth-passwdfile.conf.ext
fi
# 舊 Volume 平滑升級：在 LDAP pass_filter 中排除內建本機帳號 postmaster / spam，避免輸入舊 LDAP 密碼時誤登入
if [ -f "/etc/dovecot/dovecot-ldap.conf.ext" ] && ! grep -q "!(sAMAccountName=postmaster)" /etc/dovecot/dovecot-ldap.conf.ext; then
  sed -i 's|^pass_filter\s*=.*|pass_filter     = (\&(objectClass=*)(!(sAMAccountName=postmaster))(!(sAMAccountName=spam))(!(uid=postmaster))(!(uid=spam))(|(sAMAccountName=%u)(uid=%u)))|' /etc/dovecot/dovecot-ldap.conf.ext
fi
if [ -f "/etc/dovecot/conf.d/10-auth.conf" ]; then
  # 強制確保 auth-passwdfile.conf.ext 永遠位於 auth-ldap.conf.ext 之前（修復舊 Volume 升級順序顛倒）
  sed -i -E '/^#?!include auth-passwdfile\.conf\.ext/d' /etc/dovecot/conf.d/10-auth.conf
  if grep -qE '^(# \[no-ldap\] )?!include auth-ldap\.conf\.ext' /etc/dovecot/conf.d/10-auth.conf; then
    sed -i -E 's|^((# \[no-ldap\] )?!include auth-ldap\.conf\.ext)|!include auth-passwdfile.conf.ext\n\1|' /etc/dovecot/conf.d/10-auth.conf
  else
    echo "!include auth-passwdfile.conf.ext" >> /etc/dovecot/conf.d/10-auth.conf
  fi
fi

touch /etc/postfix/local_mailboxes
chmod 644 /etc/postfix/local_mailboxes
/usr/sbin/postmap /etc/postfix/local_mailboxes
if [ -f "/etc/postfix/main.cf" ] && ! grep -q "local_mailboxes" /etc/postfix/main.cf; then
  sed -i 's|^virtual_mailbox_maps\s*=\s*|virtual_mailbox_maps = lmdb:/etc/postfix/local_mailboxes, |' /etc/postfix/main.cf
fi

# 舊格式本機帳號自動無痛遷移（將早期以完整 email 為登入 Key 的記錄轉為短帳號 + local-userdb，保留原密碼雜湊）
if [ -s "/etc/dovecot/local-users" ] && grep -qE '^[^:]+@[^:]+:' /etc/dovecot/local-users; then
  MIGRATED_TMP="$(mktemp)"
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    f1="$(printf '%s' "$line" | cut -d: -f1)"
    f2="$(printf '%s' "$line" | cut -d: -f2)"
    if [[ "$f1" == *"@"* ]]; then
      short_u="${f1%%@*}"
      printf '%s:%s:1001:1001::/home/vmail/%s::user=%s\n' "$short_u" "$f2" "$f1" "$f1" >> "$MIGRATED_TMP"
      if ! grep -qiE "^${f1}:" /etc/dovecot/local-userdb; then
        printf '%s::1001:1001::/home/vmail/%s::\n' "$f1" "$f1" >> /etc/dovecot/local-userdb
      fi
    else
      printf '%s\n' "$line" >> "$MIGRATED_TMP"
    fi
  done < /etc/dovecot/local-users
  mv -f "$MIGRATED_TMP" /etc/dovecot/local-users
  if getent group dovecot >/dev/null 2>&1; then
    chown root:dovecot /etc/dovecot/local-users /etc/dovecot/local-userdb
    chmod 640 /etc/dovecot/local-users /etc/dovecot/local-userdb
  fi
fi

# 自動初始化內建本機帳號 (登入帳號與 Email 脫鉤：postmaster -> postmaster@<DOMAIN_NAME>、spam -> spam@<DOMAIN_NAME>)
# 僅在該信箱尚未建立時隨機產生 16 碼強密碼並印出於 docker logs（硬碟不留明文密碼）
BUILTIN_CREATED=""
for BUILTIN_SHORT in "postmaster" "spam"; do
  BUILTIN_EMAIL="${BUILTIN_SHORT}@${DOMAIN_NAME}"
  if ! grep -qiE "^${BUILTIN_EMAIL}:" /etc/dovecot/local-userdb; then
    RAND_PW=$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 16)
    if [ -x "/usr/local/bin/localuser" ]; then
      DOMAIN_NAME="${DOMAIN_NAME}" SPAM_EMAIL="${SPAM_EMAIL}" /usr/local/bin/localuser add "${BUILTIN_SHORT}" "${BUILTIN_EMAIL}" "${RAND_PW}" >/dev/null 2>&1 || true
      BUILTIN_CREATED="${BUILTIN_CREATED}  Login: ${BUILTIN_SHORT}  |  Email: ${BUILTIN_EMAIL}  |  Password: ${RAND_PW}\n"
    fi
  fi
done

if [ -n "${BUILTIN_CREATED}" ]; then
  echo "========================================================================="
  echo "  INITIAL BUILT-IN LOCAL ACCOUNTS (shown ONCE on first initialization)"
  echo "-------------------------------------------------------------------------"
  printf "%b" "${BUILTIN_CREATED}"
  echo "-------------------------------------------------------------------------"
  echo "  Change password anytime: docker exec -it <container> localuser passwd <username>"
  echo "========================================================================="
fi

# -------------------------------------------------------------
# LDAP 連線模式切換（可逆式純本機模式 & 斷線逾時防護）
# -------------------------------------------------------------
if [ -z "${HOST_IP}" ]; then
  echo "[INFO] HOST_IP is empty — running in Pure Local Mode (LDAP disabled)."
  if [ -f "/etc/postfix/main.cf" ]; then
    sed -i -E 's|^virtual_mailbox_maps\s*=.*|virtual_mailbox_maps = lmdb:/etc/postfix/local_mailboxes|' /etc/postfix/main.cf
    sed -i -E 's|^virtual_alias_maps\s*=.*|virtual_alias_maps = lmdb:/etc/postfix/aliases|' /etc/postfix/main.cf
    sed -i -E 's|^([[:space:]]*)(check_sender_access ldap:/etc/postfix/ldap-local_only\.cf,)|\1# [no-ldap] \2|' /etc/postfix/main.cf
    sed -i -E 's|^([[:space:]]*)(check_recipient_access ldap:/etc/postfix/ldap-local_only2\.cf,)|\1# [no-ldap] \2|' /etc/postfix/main.cf
  fi
  if [ -f "/etc/dovecot/conf.d/10-auth.conf" ]; then
    sed -i -E 's|^!include auth-ldap\.conf\.ext|# [no-ldap] !include auth-ldap.conf.ext|' /etc/dovecot/conf.d/10-auth.conf
  fi
else
  # 若先前處於純本機模式，自動還原 LDAP 查詢設定
  if [ -f "/etc/postfix/main.cf" ]; then
    if ! grep -q "ldap:/etc/postfix/ldap-users.cf" /etc/postfix/main.cf; then
      sed -i -E 's|^virtual_mailbox_maps\s*=.*|virtual_mailbox_maps = lmdb:/etc/postfix/local_mailboxes, ldap:/etc/postfix/ldap-users.cf|' /etc/postfix/main.cf
    fi
    if [ -n "${ALIASES}" ] && ! grep -q "ldap:/etc/postfix/ldap-aliases.cf" /etc/postfix/main.cf; then
      sed -i -E 's|^virtual_alias_maps\s*=.*|virtual_alias_maps = lmdb:/etc/postfix/aliases,ldap:/etc/postfix/ldap-aliases.cf|' /etc/postfix/main.cf
    fi
    sed -i -E 's|# \[no-ldap\] (check_sender_access ldap:/etc/postfix/ldap-local_only\.cf,)|\1|' /etc/postfix/main.cf
    sed -i -E 's|# \[no-ldap\] (check_recipient_access ldap:/etc/postfix/ldap-local_only2\.cf,)|\1|' /etc/postfix/main.cf
  fi
  if [ -f "/etc/dovecot/conf.d/10-auth.conf" ]; then
    sed -i -E 's|^# \[no-ldap\] !include auth-ldap\.conf\.ext|!include auth-ldap.conf.ext|' /etc/dovecot/conf.d/10-auth.conf
  fi
  # 舊 Volume 平滑升級：確保 Postfix LDAP 查詢設定 timeout = 5
  for lcf in /etc/postfix/ldap-users.cf /etc/postfix/ldap-aliases.cf /etc/postfix/ldap-local_only.cf /etc/postfix/ldap-local_only2.cf; do
    if [ -f "$lcf" ] && ! grep -qE '^timeout\s*=' "$lcf"; then
      echo "timeout = 5" >> "$lcf"
    fi
  done
  # 非阻斷式 3 秒 LDAP 連線健康檢查（連不通僅印警告，不阻擋啟動）
  LDAP_CHECK_PORT=389
  if [ "${ENABLE_LDAPS,,}" = "true" ] || [ "${ENABLE_LDAPS}" = "1" ]; then
    LDAP_CHECK_PORT=636
  fi
  LDAP_FIRST_HOST=$(printf '%s' "${HOST_IP}" | awk '{print $1}')
  if ! timeout 3 bash -c "</dev/tcp/${LDAP_FIRST_HOST}/${LDAP_CHECK_PORT}" >/dev/null 2>&1; then
    echo "========================================================================="
    echo "[WARNING] Cannot reach LDAP server at ${LDAP_FIRST_HOST}:${LDAP_CHECK_PORT} (3s timeout)."
    echo "  - Built-in local accounts (postmaster/spam) & localuser accounts still work."
    echo "  - AD/LDAP users will receive temporary 451 deferrals until LDAP recovers."
    echo "  - If you do not use LDAP, leave HOST_IP empty to enable Pure Local Mode."
    echo "========================================================================="
  fi
fi

# -------------------------------------------------------------
# 每月 2 號 06:00 定期將上月 maillog & secure (.bz2) 寄給 postmaster
# -------------------------------------------------------------
mkdir -p /etc/cron.d
cat << 'EOF' > /etc/cron.d/kafeiou-monthly-logs
# Monthly bzip2 log archive delivery to postmaster (2nd of every month at 06:00)
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
0 6 2 * * root /usr/bin/python3 /usr/lib/dovecot/sieve-pipe/send_monthly_logs.py >> /var/log/monthly_log_mailer.log 2>&1
EOF
chmod 644 /etc/cron.d/kafeiou-monthly-logs
# -------------------------------------------------------------
# 智慧自動回覆 (Email-Driven Auto-Reply / Sieve) 啟動防呆初始化
# -------------------------------------------------------------
mkdir -p /var/spool/postfix/private
chown postfix:postfix /var/spool/postfix/private
chmod 700 /var/spool/postfix/private

mkdir -p /usr/lib/dovecot/sieve-pipe
chown -R vmail:vmail /usr/lib/dovecot/sieve-pipe
chmod -R 755 /usr/lib/dovecot/sieve-pipe

# -------------------------------------------------------------
# 首次登入歡迎信 (First-Login Welcome Email) 初始化
# -------------------------------------------------------------
mkdir -p /etc/dovecot/welcome_templates
if [ -d "/usr/lib/dovecot/sieve-pipe/templates" ]; then
  cp -rf /usr/lib/dovecot/sieve-pipe/templates/* /etc/dovecot/welcome_templates/ 2>/dev/null || true
fi
chown -R vmail:vmail /etc/dovecot/welcome_templates
chmod -R 755 /etc/dovecot/welcome_templates

if [ -f "/usr/lib/dovecot/sieve-pipe/postlogin.sh" ]; then
  cp -f /usr/lib/dovecot/sieve-pipe/postlogin.sh /usr/lib/dovecot/postlogin.sh
  chmod 755 /usr/lib/dovecot/postlogin.sh
  chown vmail:vmail /usr/lib/dovecot/postlogin.sh
fi

if [ -f "/etc/dovecot/conf.d/10-master.conf" ]; then
  if ! grep -q "imap-postlogin" /etc/dovecot/conf.d/10-master.conf; then
    cat << 'EOF' >> /etc/dovecot/conf.d/10-master.conf

service imap {
  executable = imap imap-postlogin
}

service imap-postlogin {
  executable = script-login /usr/lib/dovecot/postlogin.sh
  user = vmail
  unix_listener imap-postlogin {
    user = vmail
    mode = 0660
  }
}

service pop3 {
  executable = pop3 pop3-postlogin
}

service pop3-postlogin {
  executable = script-login /usr/lib/dovecot/postlogin.sh
  user = vmail
  unix_listener pop3-postlogin {
    user = vmail
    mode = 0660
  }
}
EOF
  fi
  if ! grep -q "stats-writer" /etc/dovecot/conf.d/10-master.conf; then
    cat << 'EOF' >> /etc/dovecot/conf.d/10-master.conf

service stats {
  unix_listener stats-writer {
    group = vmail
    mode = 0660
  }
}
EOF
  fi
fi

# -------------------------------------------------------------
# Trash / Junk 30 天自動清理 (Auto-Expunge) 舊 Volume 平滑升級
# -------------------------------------------------------------
if [ ! -f "/etc/dovecot/conf.d/15-autoexpunge.conf" ]; then
  cat << 'EOF' > /etc/dovecot/conf.d/15-autoexpunge.conf
##
## Automatic Trash & Junk Cleanup (Auto-Expunge)
## Permanently removes messages that have been inside Trash / Junk for 30 days
## (counted from the time moved into Trash/Junk, not the original sent date).
## Set autoexpunge = 0 to disable, then run: docker exec -it mailserver doveadm reload
##

namespace inbox {
  mailbox Trash {
    autoexpunge = 30d
  }
  mailbox Junk {
    autoexpunge = 30d
  }
  mailbox "Deleted Items" {
    special_use = \Trash
    auto = no
    autoexpunge = 30d
  }
  mailbox Spam {
    special_use = \Junk
    auto = no
    autoexpunge = 30d
  }
}
EOF
  chmod 644 /etc/dovecot/conf.d/15-autoexpunge.conf
fi


if [ -d "/etc/dovecot/sieve/global" ]; then
  # Volume 平滑升級：自動將舊版直接呼叫 send_delayed_vacation.py 切換為極速快篩 wrapper
  if [ -f "/etc/dovecot/sieve/global/autoreply_handler.sieve" ] && grep -q 'send_delayed_vacation\.py' /etc/dovecot/sieve/global/autoreply_handler.sieve; then
    sed -i 's/send_delayed_vacation\.py/send_delayed_vacation.sh/g' /etc/dovecot/sieve/global/autoreply_handler.sieve
  fi
  for sf in /etc/dovecot/sieve/global/*.sieve; do
    [ -f "$sf" ] && (/usr/bin/sievec "$sf" 2>/dev/null || /usr/sbin/sievec "$sf" 2>/dev/null || true)
  done
  chown -R vmail:vmail /etc/dovecot/sieve
fi

# Volume 平滑升級：解除舊版 Postfix main.cf 中 default_destination_rate_delay 對內部 LMTP 的連帶限速
if [ -f "/etc/postfix/main.cf" ]; then
  if grep -qE '^default_destination_rate_delay\s*=' /etc/postfix/main.cf; then
    sed -i 's/^default_destination_rate_delay\s*=/#default_destination_rate_delay =/' /etc/postfix/main.cf
  fi
  if ! grep -qE '^lmtp_destination_rate_delay\s*=' /etc/postfix/main.cf; then
    echo "lmtp_destination_rate_delay = 0s" >> /etc/postfix/main.cf
  fi
  if ! grep -qE '^lmtp_destination_concurrency_limit\s*=' /etc/postfix/main.cf; then
    echo "lmtp_destination_concurrency_limit = 20" >> /etc/postfix/main.cf
  fi
fi

# 導出 Ollama 與時區設定供 Sieve 外部腳本讀取（Dovecot sieve_extprograms 預設隔離環境變數）
# 防呆清理：修剪結尾多餘斜線與前後空白，保留 http://、https:// 與自訂 port
OLLAMA_HOST_CLEAN=""
if [ -n "${OLLAMA_HOST}" ]; then
  OLLAMA_HOST_CLEAN="$(echo "${OLLAMA_HOST}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's:/*$::')"
  if ! echo "${OLLAMA_HOST_CLEAN}" | grep -qiE '^https?://'; then
    OLLAMA_HOST_CLEAN="http://${OLLAMA_HOST_CLEAN}"
  fi
fi

cat << EOF > /etc/dovecot/ollama.env
OLLAMA_HOST="${OLLAMA_HOST_CLEAN}"
OLLAMA_MODEL="${OLLAMA_MODEL}"
OLLAMA_TIMEOUT="${OLLAMA_TIMEOUT:-20}"
DEFAULT_LANG="${DEFAULT_LANG}"
TZ="${TZ}"
EOF
chmod 644 /etc/dovecot/ollama.env

# 導出環境變數供 Dovecot postlogin 與 quota 腳本讀取（Dovecot script-login 預設隔離環境變數）
cat << EOF > /etc/dovecot/postlogin.env
DOMAIN_NAME="${DOMAIN_NAME}"
HOST_NAME="${HOST_NAME}"
HOST_IP="${HOST_IP}"
SEARCH_BASE="${SEARCH_BASE}"
BIND_DN="${BIND_DN}"
BIND_PW="${BIND_PW}"
ENABLE_LDAPS="${ENABLE_LDAPS}"
SPAM_EMAIL="${SPAM_EMAIL}"
LOG_REPORT_MAX_MB="${LOG_REPORT_MAX_MB:-0}"
EOF
chown vmail:vmail /etc/dovecot/postlogin.env
chmod 640 /etc/dovecot/postlogin.env

# -------------------------------------------------------------
# 企業級雙層郵件收回 (Two-Tier Message Recall) 初始化
# -------------------------------------------------------------
RECALL_ENV="/etc/dovecot/recall.env"
if [ ! -f "$RECALL_ENV" ]; then
  cat << EOF > "$RECALL_ENV"
ENABLE_RECALL="yes"
RECALL_DELAY_SECONDS=10
RECALL_MAX_HOURS=2
EOF
  chmod 644 "$RECALL_ENV"
fi

if [ -f "$RECALL_ENV" ]; then
  # shellcheck source=/dev/null
  . "$RECALL_ENV"
fi

mkdir -p /etc/postfix
if [ "${ENABLE_RECALL}" = "yes" ] && [ "${RECALL_DELAY_SECONDS:-10}" -gt 0 ] 2>/dev/null; then
  echo "/^/ HOLD Delay buffer for message recall (${RECALL_DELAY_SECONDS}s)" > /etc/postfix/submission_hold
else
  echo "/^/ DUNNO" > /etc/postfix/submission_hold
fi
chmod 644 /etc/postfix/submission_hold

mkdir -p /var/spool/postfix/hold
chown postfix:postfix /var/spool/postfix/hold
chmod 700 /var/spool/postfix/hold

# -------------------------------------------------------------
# OpenLDAP 用戶端全域 TLS 憑證相容性配置 (支援 AD / NethServer 8 自簽憑證)
# -------------------------------------------------------------
mkdir -p /etc/openldap
if [ -f "/etc/openldap/ldap.conf" ]; then
  grep -q "TLS_REQCERT" /etc/openldap/ldap.conf || echo "TLS_REQCERT never" >> /etc/openldap/ldap.conf
else
  echo "TLS_REQCERT never" > /etc/openldap/ldap.conf
fi

if [ -n "$TZ" ] && [ -f "/usr/share/zoneinfo/$TZ" ]; then
  ln -snf "/usr/share/zoneinfo/$TZ" /etc/localtime
  echo "$TZ" > /etc/timezone
elif [ -n "$TZ" ]; then
  echo "$TZ" > /etc/timezone
fi
chown clamupdate:clamupdate /var/lib/clamav
chmod 755 /var/lib/clamav
mkdir -p /var/log/clamav
chown clamupdate:clamupdate /var/log/clamav
sudo mkdir -p /run/clamd.scan
sudo chown clamscan:clamscan /run/clamd.scan
# 背景執行 freshclam 更新病毒碼，避免對外網路異常或鏡像逾時卡住郵件伺服器啟動
freshclam > /var/log/clamav/freshclam_boot.log 2>&1 &
/usr/bin/supervisord -c /etc/supervisord.conf
