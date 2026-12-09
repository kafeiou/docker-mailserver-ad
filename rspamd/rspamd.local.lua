-- /etc/rspamd/rspamd.local.lua
-- =========================================================================
-- 【說明】：Rspamd 原生自訂 Lua 啟動載入點。
-- Rspamd 主行程啟動時會自動載入此檔案，在此載入 kafeiou.d 的客製過濾腳本。
-- =========================================================================

-- 載入進站重複郵件去重過濾器 (Prefilter)
pcall(dofile, "/etc/rspamd/kafeiou.d/dedup.lua")

-- 載入隔離重定向後處理過濾器 (Postfilter)
pcall(dofile, "/etc/rspamd/kafeiou.d/quarantine_redirect.lua")

-- 註冊系統 SBOM 唯讀 Map（供受密碼保護的 /sbom.html 查詢）
pcall(dofile, "/etc/rspamd/kafeiou.d/sbom_map.lua")
