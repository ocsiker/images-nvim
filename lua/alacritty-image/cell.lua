-- Đo kích thước thật (pixel) của một ô chữ, để ảnh vẽ bằng ký tự khớp với ảnh thật.
local M = {}
local ffi = require("ffi")

pcall(ffi.cdef, "int ioctl(int, unsigned long, ...);")
pcall(ffi.cdef, "typedef struct { unsigned short row, col, xpixel, ypixel; } alacritty_image_winsize;")

local function from_tty()
  local ok, size = pcall(function()
    local ws = ffi.new("alacritty_image_winsize")
    local TIOCGWINSZ = vim.fn.has("linux") == 1 and 0x5413 or 0x40087468
    if ffi.C.ioctl(1, ffi.cast("unsigned long", TIOCGWINSZ), ws) == 0 and ws.xpixel > 0 and ws.ypixel > 0 then
      return { ws.xpixel / ws.col, ws.ypixel / ws.row }
    end
  end)
  return ok and size or nil
end

local function from_tmux()
  if not vim.env.TMUX then
    return
  end
  local out = vim.fn.system({ "tmux", "display-message", "-p", "#{client_cell_width} #{client_cell_height}" })
  local w, h = out:match("^(%d+) (%d+)")
  if w and tonumber(w) > 0 and tonumber(h) > 0 then
    return { tonumber(w), tonumber(h) }
  end
end

local measured ---@type {[1]:number, [2]:number}?

---@return number width, number height kích thước một ô chữ, tính bằng pixel
function M.size()
  measured = measured or from_tty() or from_tmux() or { 10, 20 }
  return measured[1], measured[2]
end

---@return number
function M.ratio()
  local configured = require("alacritty-image").config.chafa.font_ratio
  if configured ~= "auto" then
    return configured
  end
  local w, h = M.size()
  local ratio = w / h
  return (ratio > 0.2 and ratio < 1.5) and ratio or 0.5
end

---Đo lại ở lần gọi sau: cỡ chữ có thể vừa đổi.
function M.reset()
  measured = nil
end

return M
