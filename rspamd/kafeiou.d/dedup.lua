-- /etc/rspamd/kafeiou.d/dedup.lua
local rspamd_logger = require "rspamd_logger"
local lua_redis = require "lua_redis"

-- ==========================================
-- 設定區（純 Lua 控制，免額外 .conf 檔）
-- ==========================================
local DEDUP_ENABLED = true   -- true = 開啟去重，false = 關閉去重
local DEDUP_TTL     = 86400  -- 相同 Message-ID 阻擋時間（秒，預設 24 小時）
-- ==========================================

if not DEDUP_ENABLED then
  return
end

local redis_params = lua_redis.parse_redis_server('dedup')

if redis_params then
  rspamd_config:register_symbol({
    name = 'DEDUP_MESSAGE_ID',
    type = 'prefilter',
    priority = 5,
    callback = function(task)
      -- 1. 排除已認證用戶與本機投遞（無 IP、127.0.0.1、::1）
      --    保護內部員工外寄、本機 sendmail 通知與郵件收回防呆重投遞，
      --    同時相容前端有區網 Mail Gateway / NAT 轉發進來的外部信件
      local ip = task:get_ip()
      local ip_str = (ip and ip:is_valid()) and ip:to_string() or ''
      if task:get_user() or ip_str == '' or ip_str == '127.0.0.1' or ip_str == '::1' then
        return
      end

      local mid = task:get_message_id()
      local rcpts = task:get_recipients('smtp')

      -- 2. 防呆：排除缺少 Message-ID（Rspamd 會回傳 'undef'），且僅在單一收件人時執行
      if not mid or mid == '' or mid == 'undef' or not rcpts or #rcpts ~= 1 then
        return
      end

      local first_rcpt = rcpts[1]
      local addr = first_rcpt and first_rcpt.addr and first_rcpt.addr:lower() or ''
      if addr == '' then
        return
      end

      local key = string.format('dedup:%s:%s', addr, mid)

      local function redis_cb(err, data)
        -- Redis / Valkey 斷線或逾時時自動放行（Fail-Open），確保不漏信
        if err then
          rspamd_logger.errx(task, 'dedup redis error (fail-open): %s', err)
          return
        end
        -- 若 24 小時內已收過相同 Message-ID，靜默丟棄（不產生退信）
        if data ~= 'OK' and data ~= true then
          rspamd_logger.infox(task, 'Duplicate email discarded for %s, Message-ID: %s', addr, mid)
          task:set_pre_result('discard', 'Duplicate Message-ID', 'DEDUP_MESSAGE_ID')
        end
      end

      lua_redis.redis_make_request(
        task,
        redis_params,
        key,
        true,
        redis_cb,
        'SET',
        {key, '1', 'NX', 'EX', tostring(DEDUP_TTL)}
      )
    end
  })
end
