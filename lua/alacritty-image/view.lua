-- Buffer ảnh: chiếm cả cửa sổ, tự vẽ lại khi đổi kích thước.
local M = {}
local layout = require("alacritty-image.layout")
local ns = vim.api.nvim_create_namespace("alacritty-image.view")

---@class alacritty-image.View
---@field src string
---@field size? string kích thước lần vẽ gần nhất
---@field attrs alacritty-image.Attrs
---@field drawing? boolean
---@field job integer chống kết quả cũ về sau kết quả mới
---@field area? {top:integer, left:integer, width:integer, height:integer}
local views = {} ---@type table<integer, alacritty-image.View>

local function set_lines(buf, lines)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
end

local function clean_window(win)
  local wo = vim.wo[win][0]
  wo.number, wo.relativenumber, wo.wrap, wo.list, wo.spell = false, false, false, false, false
  wo.cursorline, wo.cursorcolumn, wo.foldenable = false, false, false
  wo.signcolumn, wo.foldcolumn, wo.statuscolumn, wo.colorcolumn = "no", "0", "", ""
end

local function draw(buf, view, render, width, height)
  local align = view.attrs.align or require("alacritty-image").config.view.align
  local left = layout.left(align, width, render.width)
  local top = math.max(0, math.floor((height - render.height) / 2))
  local pixel = require("alacritty-image").backend() == "ueberzugpp"
  local pad = (" "):rep(left)
  local lines, marks = {}, {}
  for _ = 1, top do
    lines[#lines + 1] = ""
  end
  for _, chunks in ipairs(render.lines) do
    local col, parts = left, { pad }
    if not pixel then
      for _, c in ipairs(chunks) do
        if #c[2] > 0 then
          marks[#marks + 1] = { #lines, col, col + #c[1], c[2] }
        end
        parts[#parts + 1] = c[1]
        col = col + #c[1]
      end
    end
    lines[#lines + 1] = table.concat(parts)
  end
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  set_lines(buf, lines)
  for _, m in ipairs(marks) do
    vim.api.nvim_buf_set_extmark(buf, ns, m[1], m[2], { end_col = m[3], hl_group = m[4] })
  end
  view.area = { top = top, left = left, width = render.width, height = render.height }
end

function M.refresh(buf)
  local view = views[buf]
  if not view then
    return
  end
  -- nhiều cửa sổ cùng mở một ảnh: vẽ vừa cửa sổ nhỏ nhất
  local width, height
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    clean_window(win)
    local info = vim.fn.getwininfo(win)[1]
    width = math.min(width or math.huge, info.width - info.textoff)
    height = math.min(height or math.huge, info.height)
  end
  if not width or width < 1 or height < 1 then
    return
  end
  local stat = vim.uv.fs_stat(view.src)
  local box_w, box_h, explicit = layout.box(view.attrs, require("alacritty-image").config.view, width, height)
  local size = table.concat({ box_w, box_h, require("alacritty-image.cell").ratio(), width, height, stat and stat.mtime.sec or 0, stat and stat.size or 0 }, ":")
  if view.size == size then
    return
  end
  view.size = size
  view.job = view.job + 1
  local job = view.job
  view.drawing = true
  require("alacritty-image.chafa").render(view.src, box_w, box_h, explicit, function(render, err)
    if views[buf] ~= view or view.job ~= job or not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    view.drawing = false
    if render then
      draw(buf, view, render, width, height)
    else
      view.area = nil
      vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
      set_lines(buf, vim.split(err or "", "\n"))
    end
  end)
end

---@param buf integer
---@param src string
function M.attach(buf, src)
  src = vim.fs.normalize(vim.fn.fnamemodify(src, ":p"))
  if views[buf] and views[buf].src == src then
    views[buf].size = nil -- :e vẽ lại từ đầu
    return M.refresh(buf)
  end
  views[buf] = { src = src, job = 0, attrs = {} }
  vim.bo[buf].swapfile = false
  vim.bo[buf].undolevels = -1
  if vim.bo[buf].filetype ~= "image" then
    vim.bo[buf].filetype = "image"
  end
  vim.bo[buf].modifiable = false
  M.refresh(buf)
  vim.schedule(function() -- cửa sổ của picker/hover có thể xuất hiện sau attach
    M.refresh(buf)
  end)
end

---@param changes table<string, string|false>
---@return boolean buffer này có phải là ảnh không
function M.set_attrs(buf, changes)
  local view = views[buf]
  if not view then
    return false
  end
  for name, value in pairs(changes) do
    view.attrs[name] = value or nil
  end
  view.size = nil
  M.refresh(buf)
  return true
end

---@return number? phần trăm bề rộng cửa sổ mà ảnh đang chiếm; nil nếu không phải buffer ảnh
function M.width_percent(buf)
  local view = views[buf]
  if not view then
    return
  end
  local pending = tostring(view.attrs.width or ""):match("^([%d.]+)%%$")
  if view.drawing and pending then
    return tonumber(pending)
  end
  local info = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1]
  return view.area and view.area.width / (info.width - info.textoff) * 100 or 50
end

---Vẽ lại mọi ảnh, dùng khi đổi backend hoặc cấu hình giữa chừng.
function M.redraw()
  for buf, view in pairs(views) do
    view.size = nil
    M.refresh(buf)
  end
end

-- Ảnh của ueberzugpp luôn nằm trên cùng, nên phải ẩn khi có cửa sổ nổi che lên.
local function covered(win, rect)
  local z = vim.api.nvim_win_get_config(win).zindex or 0
  for _, other in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local cfg = vim.api.nvim_win_get_config(other)
    if other ~= win and cfg.relative ~= "" and not cfg.hide and (cfg.zindex or 50) > z then
      local pos = vim.api.nvim_win_get_position(other)
      local border = cfg.border and cfg.border ~= "none" and 2 or 0
      if
        pos[1] < rect.y + rect.height
        and rect.y < pos[1] + cfg.height + border
        and pos[2] < rect.x + rect.width
        and rect.x < pos[2] + cfg.width + border
      then
        return true
      end
    end
  end
  return false
end

function M.sync()
  if require("alacritty-image").backend() ~= "ueberzugpp" then
    return
  end
  local inline = require("alacritty-image.inline")
  local want = {}
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local view = views[vim.api.nvim_win_get_buf(win)]
    local area = view and view.area
    if area and vim.fn.line("w0", win) == 1 then
      local origin = vim.fn.screenpos(win, 1, 1)
      if origin.row > 0 then
        local rect = {
          path = view.src,
          x = origin.col - 1 + area.left,
          y = origin.row - 1 + area.top,
          width = area.width,
          height = area.height,
        }
        if not covered(win, rect) then
          want["nvim-" .. win] = rect
        end
      end
    end
    for id, rect in pairs(inline.rects(win)) do
      if not covered(win, rect) then
        want[id] = rect
      end
    end
  end
  local drawn = require("alacritty-image.ueberzug").sync(want)
  inline.hide_covered(drawn and want or {})
end

function M.setup(group)
  vim.api.nvim_create_autocmd("VimResized", {
    group = group,
    callback = function()
      require("alacritty-image.ueberzug").restart()
    end,
  })
  if vim.env.TMUX then
    vim.api.nvim_create_autocmd("FocusGained", {
      group = group,
      callback = function()
        require("alacritty-image.ueberzug").resend()
        vim.schedule(M.sync)
      end,
    })
  end
  vim.api.nvim_create_autocmd({ "BufWinEnter", "WinResized", "VimResized", "FocusGained" }, {
    group = group,
    callback = vim.schedule_wrap(function()
      for buf in pairs(views) do
        if vim.api.nvim_buf_is_valid(buf) then
          M.refresh(buf)
        end
      end
    end),
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(ev)
      views[ev.buf] = nil
      vim.schedule(M.sync)
    end,
  })
  vim.api.nvim_create_autocmd("VimSuspend", {
    group = group,
    callback = function()
      require("alacritty-image.ueberzug").sync({})
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      require("alacritty-image.ueberzug").stop()
    end,
  })

  -- Tính lại vị trí sau mỗi lần Neovim vẽ màn hình: bắt được cả cửa sổ nổi mở với noautocmd.
  local pending = false
  vim.api.nvim_set_decoration_provider(ns, {
    on_end = function()
      if not pending and (next(views) or require("alacritty-image.inline").any()) then
        pending = true
        vim.schedule(function()
          pending = false
          M.sync()
        end)
      end
    end,
  })
end

return M
