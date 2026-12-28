-- :Image size / align
local M = {}
local layout = require("alacritty-image.layout")

local function fail(msg)
  vim.notify("alacritty-image: " .. msg, vim.log.levels.ERROR)
end

---Áp dụng cho ảnh đang mở, cho link dưới con trỏ, hoặc (all) cho mọi ảnh trong phiên này.
---@param changes table<string, string|false>
---@param all boolean
local function apply(changes, all)
  local inline = require("alacritty-image.inline")
  if all then
    local cfg = require("alacritty-image").config
    for name, value in pairs(changes) do
      cfg.inline[name] = value or nil
      cfg.view[name] = value or nil
    end
    inline.redraw()
    return require("alacritty-image.view").redraw()
  end
  if require("alacritty-image.view").set_attrs(vim.api.nvim_get_current_buf(), changes) then
    return
  end
  local links = require("alacritty-image.links")
  local link = links.link_at_cursor()
  if not link then
    return fail("không có link ảnh trên dòng này (thêm ! để áp dụng cho mọi ảnh)")
  end
  if not vim.bo.modifiable then
    return fail("buffer này không sửa được")
  end
  -- số ô chữ chỉ có nghĩa trong terminal, nên ghi ra file bằng pixel
  local cell_w, cell_h = require("alacritty-image.cell").size()
  local written = {}
  for name, value in pairs(changes) do
    if value and value:match("^[%d.]+$") then
      value = ("%dpx"):format(tonumber(value) * (name == "width" and cell_w or cell_h) + 0.5)
    end
    written[name] = value
  end
  links.write_attrs(link, written)
  inline.redraw()
end

-- Phóng to/thu nhỏ từng nấc 10% bề rộng cửa sổ. Nấc tính từ cỡ đang hiện trên màn hình,
-- trừ khi ảnh chưa kịp vẽ lại sau lần bấm trước thì tính từ cỡ vừa đặt.
local function step(direction)
  local buf = vim.api.nvim_get_current_buf()
  local target = require("alacritty-image.view").width_percent(buf)
  if not target then
    local link = require("alacritty-image.links").link_at_cursor()
    if not link then
      return
    end
    local row = vim.api.nvim_win_get_cursor(0)[1] - 1
    target = require("alacritty-image.inline").width_percent(buf, row, link)
      or tonumber((tostring(link.attrs.width or ""):match("^([%d.]+)%%$")))
      or 50
  end
  -- ảnh làm tròn theo ô chữ nên lệch vài phần trăm so với nấc
  local TOLERANCE = 3
  local n = direction == "+" and math.floor((target + TOLERANCE) / 10) * 10 + 10
    or math.ceil((target - TOLERANCE) / 10) * 10 - 10
  return ("%d%%"):format(math.max(5, math.min(n, 100)))
end

---@param value string? "auto", "+", "-", "60", "50%", "300px" hoặc "RỘNGxCAO"
function M.size(value, all)
  if value == "+" or value == "-" then
    value = step(value)
    if not value then
      return fail("không có link ảnh trên dòng này")
    end
  end
  if value == "auto" then
    return apply({ width = false, height = false }, all)
  end
  local w, h = (value or ""):match("^([%d.]+[px%%]*)x([%d.]+[px%%]*)$")
  w = w or value
  if not w or not layout.valid_size(w) or (h and not layout.valid_size(h)) then
    return fail("kích thước phải có dạng 60, 50%, 300px, 60x20, +, - hoặc auto")
  end
  apply({ width = w, height = h or false }, all)
end

function M.align(value, all)
  if not layout.valid_align(value) then
    return fail("căn lề phải là left, center hoặc right")
  end
  apply({ align = value }, all)
end

return M
