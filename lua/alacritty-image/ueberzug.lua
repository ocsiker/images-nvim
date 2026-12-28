-- Điều khiển một tiến trình ueberzugpp: nó đặt cửa sổ ảnh đè lên cửa sổ Alacritty.
local M = {}

local proc ---@type vim.SystemObj?
local shown = {} ---@type table<string, {key:string, name:string}>
local failed = false
local closing = 0 -- tiến trình đang tắt; bật cái mới quá sớm sẽ bị nó gỡ mất hook của tmux
local paused = false

-- Trong tmux, mỗi lần đặt ảnh ueberzugpp gọi `tmux` bốn lần (khoảng 20 ms). Gửi mọi bước cuộn thì
-- lệnh dồn lại và ảnh chạy theo chữ rất lâu, nên chờ nó làm xong rồi mới gửi vị trí mới nhất.
local TMUX_CALLS = 4
local place_ms = vim.env.TMUX and 25 or 0
local busy_until = 0
local retry ---@type uv.uv_timer_t?

local function measure_tmux()
  local start = vim.uv.hrtime()
  pcall(vim.system, { "sh", "-c", "tmux display -p ''" }, {}, function()
    local ms = (vim.uv.hrtime() - start) / 1e6
    place_ms = math.min(100, math.max(10, ms * TMUX_CALLS + 5))
  end)
end

---@return boolean, string reason
function M.supported()
  local env = vim.env
  if vim.fn.has("mac") == 1 then
    return false, "ueberzugpp không vẽ đè được lên Alacritty trên macOS"
  elseif env.SSH_CONNECTION or env.SSH_TTY then
    return false, "đang ở trong phiên SSH"
  elseif failed then
    return false, "ueberzugpp đã thoát vì lỗi"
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
    local ok, res
    ok, res = pcall(vim.system, { "ueberzugpp", "layer", "--silent" }, { stdin = true }, function()
      if closing > 0 and proc ~= res then
        closing = closing - 1
        vim.schedule(function()
          require("alacritty-image.view").sync()
        end)
      elseif proc == res then -- tự thoát chứ không phải do M.stop: quay về chafa
        proc, shown, failed = nil, {}, true
        vim.schedule(function()
          require("alacritty-image.inline").hide_covered({})
          require("alacritty-image.view").redraw()
        end)
      end
    end)
    if not ok then
      failed = true
      return
    end
    proc = res
    if vim.env.TMUX then
      measure_tmux()
    end
  end
  proc:write(vim.json.encode(msg) .. "\n")
end

---Đồng bộ các ảnh trên màn hình với danh sách mong muốn; chỉ gửi phần thay đổi.
---@param want table<string, {path:string, x:integer, y:integer, width:integer, height:integer}>
---@return boolean false khi ueberzugpp tạm thời chưa vẽ được
function M.sync(want)
  if paused or closing > 0 then
    return false
  end
  for id, old in pairs(shown) do
    if not want[id] then
      send({ action = "remove", identifier = old.name })
      shown[id] = nil
    end
  end
  local now, sent, waiting = vim.uv.hrtime() / 1e6, 0, false
  for id, p in pairs(want) do
    local key = table.concat({ p.path, p.x, p.y, p.width, p.height }, "\0")
    local old = shown[id]
    if old and old.key == key then
      -- đang ở đúng chỗ
    elseif now < busy_until then
      waiting = true
    else
      sent = sent + 1
      -- Dùng lại tên cũ thì ueberzugpp gỡ ảnh trước rồi mới vẽ, nên ảnh nháy khi cuộn.
      -- Vì vậy vẽ bản mới dưới tên khác rồi mới gỡ bản cũ.
      local name = id .. (old and old.name == id .. "-a" and "-b" or "-a")
      send({
        action = "add",
        identifier = name,
        path = p.path,
        x = p.x,
        y = p.y,
        max_width = p.width,
        max_height = p.height,
        scaler = "fit_contain",
      })
      shown[id] = { key = key, name = name }
      if old then
        send({ action = "remove", identifier = old.name })
      end
    end
  end
  if sent > 0 then
    busy_until = now + sent * place_ms
  elseif waiting then
    retry = retry or assert(vim.uv.new_timer())
    retry:start(math.ceil(busy_until - now), 0, vim.schedule_wrap(function()
      require("alacritty-image.view").sync()
    end))
  end
  return true
end

-- ueberzugpp chỉ đo cửa sổ một lần lúc khởi động, nên phải bật lại khi cửa sổ đổi cỡ.
local timer ---@type uv.uv_timer_t?
function M.restart()
  if not proc and not paused then
    return
  end
  paused = true
  M.stop()
  timer = timer or assert(vim.uv.new_timer())
  timer:start(150, 0, vim.schedule_wrap(function()
    paused = false
    require("alacritty-image.view").sync()
  end))
end

---Gửi lại mọi ảnh: tmux có thể đã làm ueberzugpp ẩn chúng khi bố cục pane đổi.
function M.resend()
  for _, old in pairs(shown) do
    old.key = ""
  end
end

function M.stop()
  local running = proc
  proc, shown = nil, {}
  if running then
    closing = closing + 1
    running:kill("sigterm")
  end
end

return M
