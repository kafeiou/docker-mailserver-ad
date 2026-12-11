-- /etc/rspamd/kafeiou.d/quarantine_redirect.lua
-- =========================================================================
-- Multi-domain zero-bounce quarantine postfilter:
-- When Rspamd computes action == 'reject', rewrites SMTP recipients to each
-- hosted recipient domain's dedicated `spam@<domain>` mailbox (deduplicated),
-- falling back to the primary SPAM_EMAIL if no hosted domain matches.
-- =========================================================================

local DEFAULT_QUARANTINE_TARGET = 'SPAM_EMAIL'
local DOMAINS_FILE = '/etc/postfix/domains'

local function load_hosted_domains()
  local domains = {}
  local f = io.open(DOMAINS_FILE, 'r')
  if not f then
    return domains
  end
  for line in f:lines() do
    local d = line:gsub('%s+', ''):lower()
    if d ~= '' and d ~= 'domain_name' and not d:match('^#') then
      domains[d] = true
    end
  end
  f:close()
  return domains
end

rspamd_config:register_symbol({
  name = 'QUARANTINE_REDIRECT',
  type = 'postfilter',
  priority = 10,
  callback = function(task)
    local action = task:get_metric_action()

    -- 當 Rspamd 計算出的動作為 reject 時介入
    if action == 'reject' then
      local hosted = load_hosted_domains()
      local rcpts = task:get_recipients('smtp') or {}
      local seen = {}
      local targets = {}

      for _, r in ipairs(rcpts) do
        local dom = r and r.domain and r.domain:lower() or ''
        if dom ~= '' and hosted[dom] and not seen[dom] then
          seen[dom] = true
          table.insert(targets, 'spam@' .. dom)
        end
      end

      if #targets == 0 then
        targets = { DEFAULT_QUARANTINE_TARGET }
      end

      -- 將 SMTP 信封收件人重寫為對應網域的隔離信箱（去重）
      task:set_recipients('smtp', targets, 'rewrite')

      -- 將動作重設為 accept，避免向 MTA 觸發 5xx 錯誤回應
      task:set_pre_result('accept', 'Message quarantined silently')

      -- 注入自訂標頭供後續審計
      task:set_milter_reply({
        add_headers = {
          ['X-Quarantine-Original-Action'] = 'reject',
          ['X-Quarantine-Reason'] = 'High spam score'
        }
      })
    end
  end
})
