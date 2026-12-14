-- =============================================================================
-- session.lua — how GUI apps are launched
--
-- Under uwsm the compositor runs in the systemd unit wayland-wm@….service.
-- Apps started as its children would share that unit (one cgroup for the
-- whole desktop: no per-app OOM handling, logs or clean stop). `uwsm app --`
-- puts each app in its own unit instead.
--
-- Detected once per config load from Hyprland's own cgroup. Exported as
-- DOTFILES_UWSM=1 (also to systemd/dbus) so scripts and QuickShell can do
-- the same: ${DOTFILES_UWSM:+uwsm app --} cmd
--
--   local app = require("session").app
--   hl.dsp.exec_cmd(app("kitty"))
-- =============================================================================

local M = {}

local function underUwsm()
    local f = io.open("/proc/self/cgroup", "r")
    if not f then return false end
    local cg = f:read("*a") or ""
    f:close()
    return cg:find("wayland%-wm@") ~= nil
end

M.uwsm = underUwsm()
hl.env("DOTFILES_UWSM", M.uwsm and "1" or "", true)

function M.app(cmd)
    return M.uwsm and ("uwsm app -- " .. cmd) or cmd
end

return M
