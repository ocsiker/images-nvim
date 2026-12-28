-- Ảnh trong markdown, vẽ thành virt_lines ngay dưới dòng chứa link.
-- Khi có ueberzugpp, ảnh thật được đặt đè lên đúng chỗ đó mỗi khi nó hiện trọn vẹn;
-- lúc cuộn dở một phần hoặc bị cửa sổ nổi che thì bản vẽ bằng ký tự lộ ra thay thế.
local M = {}
local ns = vim.api.nvim_create_namespace("alacritty-image.inline")
local MARGIN = 40 -- vẽ trước vài dòng ngoài màn hình để cuộn không bị giật
local generation = {} ---@type table<integer, integer>
local timers = {} ---@type table<integer, uv.uv_timer_t>
local drawn = {} ---@type table<integer, string>
local placed = {} ---@type table<integer, table<integer, {path:string, width:integer, height:integer}[]>>

local function active(buf)
  local cfg = require("alacritty-image").config.inline
  return cfg.enabled and vim.api.nvim_buf_is_loaded(buf) and vim.tbl_contains(cfg.filetypes, vim.bo[buf].filetype)
end

local function update(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  if not active(buf) then
    drawn[buf], placed[buf] = nil, nil
    require("alacritty-image.view").sync()
    return vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  end
  local win = vim.fn.win_findbuf(buf)[1]
  if not win then
    return
  end
  local cfg = require("alacritty-image").config.inline
  local info = vim.fn.getwininfo(win)[1]
  local width = math.min(cfg.max_width, info.width - info.textoff)
  local first = math.max(0, info.topline - 1 - MARGIN)
  local last = info.botline + MARGIN
  local items, sig = {}, { width }
  for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, first, last, false)) do
    for _, link in ipairs(require("alacritty-image.links").in_line(buf, line)) do
      local row = first + i - 1
      local stat = vim.uv.fs_stat(link.path)
      items[#items + 1] = { row = row, path = link.path }
      sig[#sig + 1] = row .. link.path .. (stat and stat.mtime.sec or 0)
    end
  end
  local key = table.concat(sig, "\0")
  if drawn[buf] == key then
    return
  end
  drawn[buf] = key
  generation[buf] = (generation[buf] or 0) + 1
  local gen, left, results = generation[buf], #items, {}

  -- chờ đủ rồi mới thay, để chữ không nhảy từng ảnh một
  local function finish()
    if generation[buf] ~= gen or not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    placed[buf] = {}
    local count = vim.api.nvim_buf_line_count(buf)
    for i, item in ipairs(items) do
      if results[i] and item.row < count then
        local render = results[i]
        local id = vim.api.nvim_buf_set_extmark(buf, ns, item.row, 0, { virt_lines = render.lines })
        placed[buf][id] = { path = item.path, width = render.width, height = render.height }
      end
    end
  end
  if left == 0 then
    return finish()
  end
  for i, item in ipairs(items) do
    require("alacritty-image.chafa").render(item.path, width, cfg.max_height, function(render)
      results[i] = render
      left = left - 1
      if left == 0 then
        finish()
      end
    end)
  end
end

function M.any()
  return next(placed) ~= nil
end

---Vị trí trên màn hình của các ảnh đang hiện trọn vẹn trong cửa sổ.
---@return table<string, table>
function M.rects(win)
  local rects = {}
  local buf = vim.api.nvim_win_get_buf(win)
  if not placed[buf] then
    return rects
  end
  local info = vim.fn.getwininfo(win)[1]
  local bottom = info.winrow + info.winbar + info.height -- hàng đầu tiên nằm dưới cửa sổ
  local offset = {} -- nhiều ảnh trên cùng một dòng thì xếp chồng xuống dưới
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})) do
    local id, row = mark[1], mark[2]
    local item = placed[buf][id]
    if item and row + 1 >= info.topline and row + 1 <= info.botline then
      local folded = vim.api.nvim_win_call(win, function()
        return vim.fn.foldclosed(row + 1) ~= -1 or vim.fn.winsaveview().leftcol > 0
      end)
      local text = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
      local pos = vim.fn.screenpos(win, row + 1, math.max(#text, 1))
      local top = pos.row + 1 + (offset[row] or 0)
      offset[row] = (offset[row] or 0) + item.height
      if pos.row > 0 and not folded and top + item.height <= bottom then
        rects["inline-" .. win .. "-" .. id] = {
          path = item.path,
          x = info.wincol - 1 + info.textoff,
          y = top - 1,
          width = item.width,
          height = item.height,
        }
      end
    end
  end
  return rects
end

local function schedule(buf)
  if not active(buf) then
    return
  end
  timers[buf] = timers[buf] or assert(vim.uv.new_timer())
  timers[buf]:start(120, 0, vim.schedule_wrap(function()
    update(buf)
  end))
end

function M.toggle()
  local cfg = require("alacritty-image").config.inline
  cfg.enabled = not cfg.enabled
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    update(vim.api.nvim_win_get_buf(win))
  end
end

function M.setup(group)
  vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter", "TextChanged", "InsertLeave", "FocusGained" }, {
    group = group,
    callback = function(ev)
      schedule(ev.buf)
    end,
  })
  vim.api.nvim_create_autocmd({ "WinScrolled", "WinResized" }, {
    group = group,
    callback = function()
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        schedule(vim.api.nvim_win_get_buf(win))
      end
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(ev)
      if timers[ev.buf] then
        timers[ev.buf]:close()
      end
      timers[ev.buf], generation[ev.buf], drawn[ev.buf], placed[ev.buf] = nil, nil, nil, nil
    end,
  })
end

return M
