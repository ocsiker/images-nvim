-- :AlacrittyImage size / align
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

---@param value string? "auto", "60", "50%", "300px" hoặc "RỘNGxCAO"
function M.size(value, all)
  if value == "auto" then
    return apply({ width = false, height = false }, all)
  end
  local w, h = (value or ""):match("^([%d.]+[px%%]*)x([%d.]+[px%%]*)$")
  w = w or value
  if not w or not layout.valid_size(w) or (h and not layout.valid_size(h)) then
    return fail("kích thước phải có dạng 60, 50%, 300px, 60x20 hoặc auto")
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
