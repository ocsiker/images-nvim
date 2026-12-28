-- Kích thước và căn lề của ảnh.
local M = {}

---@class alacritty-image.Attrs
---@field width? number|string  số ô chữ, "50%" hoặc "300px"
---@field height? number|string
---@field align? "left"|"center"|"right"

local ALIGN = { left = 0, center = 0.5, right = 1 }

---@param value number|string|nil
---@param total integer số ô tương ứng với 100%
---@param cell_px number kích thước pixel của một ô theo chiều này
---@return number?
local function to_cells(value, total, cell_px)
  if value == nil then
    return
  end
  local n, unit = tostring(value):match("^([%d.]+)(%D*)$")
  n = tonumber(n)
  if not n or n <= 0 then
    return
  elseif unit == "" then
    return n
  elseif unit == "%" then
    return math.max(1, math.floor(total * n / 100)) -- làm tròn xuống để 50% + 50% vẫn vừa một hàng
  elseif unit == "px" then
    return n / cell_px
  end
end

---@param value string
function M.valid_size(value)
  return to_cells(value, 100, 10) ~= nil
end

function M.valid_align(value)
  return ALIGN[value] ~= nil
end

---Khung tối đa cho ảnh, tính bằng ô chữ. Ảnh luôn giữ tỉ lệ bên trong khung này.
---@param attrs alacritty-image.Attrs
---@param cfg {width?:number|string, height?:number|string, max_width?:integer, max_height?:integer}
---@param avail_w integer
---@param avail_h integer
---@return integer width, integer height, boolean explicit người dùng tự đặt kích thước
function M.box(attrs, cfg, avail_w, avail_h)
  local src = (attrs.width or attrs.height) and attrs or cfg
  local cell_w, cell_h = require("alacritty-image.cell").size()
  local w = to_cells(src.width, avail_w, cell_w)
  local h = to_cells(src.height, avail_h, cell_h)
  local explicit = w ~= nil or h ~= nil
  if not explicit then
    w, h = cfg.max_width, cfg.max_height
  end
  local function clamp(n, max)
    return math.max(1, math.min(math.floor((n or max) + 0.5), max))
  end
  return clamp(w, avail_w), clamp(h, avail_h), explicit
end

---Số ô trống bên trái ảnh.
---@param align string?
function M.left(align, avail, width)
  return math.max(0, math.floor((avail - width) * (ALIGN[align] or 0)))
end

---Xếp các ảnh của cùng một dòng văn bản thành hàng ngang, hết chỗ thì xuống hàng.
---Gán `left` và `top` cho từng ảnh; trong một hàng, ảnh cùng căn lề đứng sát nhau.
---@param images {width:integer, height:integer, align:string?, left?:integer, top?:integer}[]
---@param avail integer
---@param gap integer
---@return integer height tổng chiều cao
function M.flow(images, avail, gap)
  local rows, used = {}, 0
  for _, image in ipairs(images) do
    if #rows == 0 or used + gap + image.width > avail then
      rows[#rows + 1], used = {}, -gap
    end
    table.insert(rows[#rows], image)
    used = used + gap + image.width
  end

  local top = 0
  for _, row in ipairs(rows) do
    local groups, width = { left = {}, center = {}, right = {} }, { left = 0, center = 0, right = 0 }
    local height = 0
    for _, image in ipairs(row) do
      local align = ALIGN[image.align] and image.align or "left"
      table.insert(groups[align], image)
      width[align] = width[align] + image.width + gap
      height = math.max(height, image.height)
    end
    -- nhóm giữa nằm chính giữa nếu không chạm hai nhóm bên cạnh
    local center = math.floor((avail - (width.center - gap)) / 2)
    center = math.max(width.left, math.min(center, avail - width.right - width.center + gap))
    local start = { left = 0, center = center, right = avail - width.right + gap }
    for align, group in pairs(groups) do
      local x = start[align]
      for _, image in ipairs(group) do
        image.left, image.top = math.max(0, x), top
        x = x + image.width + gap
      end
    end
    top = top + height
  end
  return top
end

return M
