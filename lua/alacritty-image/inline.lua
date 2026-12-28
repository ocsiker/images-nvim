-- Ảnh trong markdown, vẽ thành virt_lines ngay dưới dòng chứa link.
-- Khi có ueberzugpp, ảnh thật được đặt đè lên đúng chỗ đó mỗi khi nó hiện trọn vẹn;
-- khi đó bản vẽ bằng ký tự được thay bằng dòng trống để không lộ ra quanh mép ảnh.
-- Lúc cuộn dở một phần hoặc bị cửa sổ nổi che thì bản vẽ bằng ký tự hiện trở lại.
local M = {}
local layout = require("alacritty-image.layout")
local ns = vim.api.nvim_create_namespace("alacritty-image.inline")
local MARGIN = 40 -- vẽ trước vài dòng ngoài màn hình để cuộn không bị giật
local generation = {} ---@type table<integer, integer>
local timers = {} ---@type table<integer, uv.uv_timer_t>
local drawn = {} ---@type table<integer, string>
local placed = {} ---@type table<integer, table<integer, {path:string, from:integer, spec:string?, left:integer, width:integer, height:integer, lines:table, hidden:boolean}>>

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
  local avail_w = info.width - info.textoff
  -- ảnh thật chỉ vẽ được khi hiện trọn vẹn, nên không để ảnh cao hơn cửa sổ
  local avail_h = math.max(1, info.height - 2)
  local first = math.max(0, info.topline - 1 - MARGIN)
  local last = info.botline + MARGIN
  local items, sig = {}, { avail_w, require("alacritty-image.cell").ratio() }
  for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, first, last, false)) do
    for _, link in ipairs(require("alacritty-image.links").in_line(buf, line)) do
      local row = first + i - 1
      link.path = link.path or require("alacritty-image.remote").get(link.url)
      local stat = link.path and vim.uv.fs_stat(link.path)
      local w, h, explicit = layout.box(link.attrs, cfg, avail_w, avail_h)
      local align = link.attrs.align or cfg.align
      if stat then
        items[#items + 1] =
          { row = row, path = link.path, width = w, height = h, explicit = explicit, align = align, link = link }
      end
      sig[#sig + 1] = table.concat({ row, link.path or link.url, stat and stat.mtime.sec or 0, w, h, tostring(explicit), align }, ":")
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
        local render, lines = results[i], results[i].lines
        local left = layout.left(item.align, avail_w, render.width)
        if left > 0 then
          lines = vim.tbl_map(function(chunks)
            return vim.list_extend({ { (" "):rep(left) } }, chunks)
          end, lines)
        end
        local id = vim.api.nvim_buf_set_extmark(buf, ns, item.row, 0, { virt_lines = lines })
        placed[buf][id] = {
          path = item.path,
          left = left,
          width = render.width,
          height = render.height,
          lines = lines,
          hidden = false,
          from = item.link.from,
          spec = item.link.attrs.width,
        }
      end
    end
  end
  if left == 0 then
    return finish()
  end
  for i, item in ipairs(items) do
    require("alacritty-image.chafa").render(item.path, item.width, item.height, item.explicit, function(render)
      results[i] = render
      left = left - 1
      if left == 0 then
        finish()
      end
    end)
  end
end

---@param link alacritty-image.Link
---@return number? phần trăm bề rộng cửa sổ; nil nếu bản đang hiện chưa theo kịp link
function M.width_percent(buf, row, link)
  local info = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1]
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, { row, 0 }, { row, -1 }, {})) do
    local item = (placed[buf] or {})[mark[1]]
    if item and item.from == link.from and item.spec == link.attrs.width then
      return item.width / (info.width - info.textoff) * 100
    end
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
          x = info.wincol - 1 + info.textoff + item.left,
          y = top - 1,
          width = item.width,
          height = item.height,
        }
      end
    end
  end
  return rects
end

---Ẩn bản vẽ bằng ký tự của những ảnh đã có ảnh thật đè lên ở mọi cửa sổ đang hiện nó.
---@param shown table<string, table>
function M.hide_covered(shown)
  for buf, items in pairs(placed) do
    if vim.api.nvim_buf_is_valid(buf) then
      local wins = vim.tbl_filter(function(win)
        return vim.api.nvim_win_get_buf(win) == buf
      end, vim.api.nvim_tabpage_list_wins(0))
      for id, item in pairs(items) do
        local mark = vim.api.nvim_buf_get_extmark_by_id(buf, ns, id, {})
        local seen, hidden = false, true
        for _, win in ipairs(wins) do
          local info = vim.fn.getwininfo(win)[1]
          if mark[1] and mark[1] + 1 <= info.botline and mark[1] + 1 >= info.topline - 1 then
            seen = true
            hidden = hidden and shown["inline-" .. win .. "-" .. id] ~= nil
          end
        end
        hidden = seen and hidden
        if mark[1] and hidden ~= item.hidden then
          item.hidden = hidden
          local lines = item.lines
          if hidden then
            lines = {}
            for i = 1, item.height do
              lines[i] = { { " " } }
            end
          end
          vim.api.nvim_buf_set_extmark(buf, ns, mark[1], mark[2], { id = id, virt_lines = lines })
          -- Neovim không vẽ lại virt_lines vừa đổi nếu chúng nằm sát đáy cửa sổ
          pcall(vim.api.nvim__redraw, { buf = buf, valid = false })
        end
      end
    end
  end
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
  M.redraw()
end

function M.redraw()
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
