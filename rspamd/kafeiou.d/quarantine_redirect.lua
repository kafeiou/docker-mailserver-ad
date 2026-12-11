-- /etc/rspamd/kafeiou.d/quarantine_redirect.lua
-- =========================================================================
-- Multi-domain zero-bounce quarantine postfilter (Postfix Milter native):
-- When Rspamd computes action == 'reject', uses Milter del_rcpt + add_rcpt
-- via task:set_milter_reply() to remove original recipients and deliver
-- exclusively to each hosted recipient domain's `spam@<domain>` mailbox
-- (falling back to primary SPAM_EMAIL if no hosted domain matches).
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

    -- 當 Rspamd 計算出的動作為 reject 時介入（零退信，僅送達對應網域 spam@<domain>）
    if action == 'reject' then
      local hosted = load_hosted_domains()
      local rcpts = task:get_recipients('smtp') or {}
      local seen_dom = {}
      local target_set = {}
      local targets = {}
      local orig_set = {}
      local orig_raws = {}

      for _, r in ipairs(rcpts) do
        local addr = (r and r.addr and r.addr:lower()) or ''
        local raw = (r and r.raw) or (addr ~= '' and ('<' .. addr .. '>') or '')
        if addr ~= '' then
          orig_set[addr] = true
          table.insert(orig_raws, { addr = addr, raw = raw })
        end
        local dom = (r and r.domain and r.domain:lower()) or ''
        if dom ~= '' and hosted[dom] and not seen_dom[dom] then
          seen_dom[dom] = true
          local q = 'spam@' .. dom
          target_set[q] = true
          table.insert(targets, q)
        end
      end

      if #targets == 0 then
        local fallback = DEFAULT_QUARANTINE_TARGET:lower()
        target_set[fallback] = true
        targets = { fallback }
      end

      local del_list = {}
      for _, item in ipairs(orig_raws) do
        if not target_set[item.addr] then
          table.insert(del_list, item.raw)
        end
      end

      local add_list = {}
      for _, t in ipairs(targets) do
        if not orig_set[t] then
          table.insert(add_list, '<' .. t .. '>')
        end
      end

      local reply = {
        add_headers = {
          ['X-Quarantine-Original-Action'] = 'reject',
          ['X-Quarantine-Reason'] = 'High spam score'
        }
      }
      if #del_list > 0 then
        reply.del_rcpt = del_list
      end
      if #add_list > 0 then
        reply.add_rcpt = add_list
      end

      -- 透過原生 Milter 協議改寫 Postfix 收件人並注入審計標頭
      task:set_milter_reply(reply)

      -- 將動作重設為 accept，避免向寄件端回傳 5xx 退信
      task:set_pre_result('accept', 'Message quarantined silently')
    end
  end
})
