-- /etc/rspamd/kafeiou.d/sbom_map.lua
-- =========================================================================
-- 【說明】：將系統 SBOM 快取檔 (/var/lib/rspamd/sbom-cache.json) 註冊為 Rspamd
--          唯讀 Map，讓 /sbom.html 透過 Rspamd 原生受密碼保護的 /maps 與 /getmap
--          API 讀取套件清單（不對外公開靜態 JSON，且完全不受 Rspamd 版本升級影響）。
-- 【載入方式】：由 /etc/rspamd/rspamd.local.lua 透過 pcall(dofile, ...) 安全載入。
-- =========================================================================

local rspamd_logger = require "rspamd_logger"

local sbom_path = "/var/lib/rspamd/sbom-cache.json"

local sbom_map = rspamd_config:add_map({
  type = "callback",
  url = "file://" .. sbom_path,
  description = "[SBOM] Runtime Software Bill of Materials (auto-generated JSON)",
  callback = function(_data)
    -- Data is served on demand via Rspamd Controller /getmap (password-protected)
  end,
})

if sbom_map then
  rspamd_logger.infox(rspamd_config, "sbom_map: registered %s for password-protected Web UI access", sbom_path)
else
  rspamd_logger.warnx(rspamd_config, "sbom_map: failed to register %s (file may not exist yet)", sbom_path)
end
