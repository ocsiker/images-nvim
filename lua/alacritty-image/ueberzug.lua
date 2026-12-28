-- Điều khiển một tiến trình ueberzugpp: nó đặt cửa sổ ảnh đè lên cửa sổ Alacritty.
local M = {}

local proc ---@type vim.SystemObj?
local shown = {} ---@type table<string, string>

---@return boolean, string reason
function M.supported()
  local env = vim.env
  if vim.fn.has("mac") == 1 then
    return false, "ueberzugpp không vẽ đè được lên Alacritty trên macOS"
  elseif env.SSH_CONNECTION or env.SSH_TTY then
    return false, "đang ở trong phiên SSH"
  elseif vim.fn.executable("ueberzugpp") == 0 then
    return false, "chưa cài ueberzugpp"
  end
  if env.WAYLAND_DISPLAY then
    if env.SWAYSOCK or env.HYPRLAND_INSTANCE_SIGNATURE then
      return true, "Wayland (Sway/Hyprland)"
    elseif env.NIRI_SOCKET or env.WAYFIRE_SOCKET then
      if env.TMUX then
        return false, "ueberzugpp chưa hỗ trợ tmux trên Niri/Wayfire"
      end
      return true, "Wayland (Niri/Wayfire)"
    end
    return false, "ueberzugpp không hỗ trợ compositor Wayland này"
  elseif env.DISPLAY then
    return true, "X11"
  end
  return false, "không có phiên đồ hoạ (DISPLAY/WAYLAND_DISPLAY)"
end

local function send(msg)
  if not proc then
    local ok, res = pcall(vim.system, { "ueberzugpp", "layer", "--silent" }, { stdin = true }, function()
      proc, shown = nil, {}
    end)
    if not ok then
      return
    end
    proc = res
  end
  proc:write(vim.json.encode(msg) .. "\n")
end

---Đồng bộ các ảnh trên màn hình với danh sách mong muốn; chỉ gửi phần thay đổi.
---@param want table<string, {path:string, x:integer, y:integer, width:integer, height:integer}>
function M.sync(want)
  for id in pairs(shown) do
    if not want[id] then
      send({ action = "remove", identifier = id })
      shown[id] = nil
    end
  end
  for id, p in pairs(want) do
    local key = table.concat({ p.path, p.x, p.y, p.width, p.height }, "\0")
    if shown[id] ~= key then
      send({
        action = "add",
        identifier = id,
        path = p.path,
        x = p.x,
        y = p.y,
        max_width = p.width,
        max_height = p.height,
        scaler = "fit_contain",
      })
      shown[id] = key
    end
  end
end

function M.stop()
  if proc then
    proc:kill("sigterm")
  end
  proc, shown = nil, {}
end

return M
