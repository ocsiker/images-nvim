-- Ảnh trong markdown, vẽ thành virt_lines ngay dưới dòng chứa link.
-- Khi có ueberzugpp, ảnh thật được đặt đè lên đúng chỗ đó mỗi khi nó hiện trọn vẹn;
-- khi đó bản vẽ bằng ký tự được thay bằng dòng trống để không lộ ra quanh mép ảnh.
-- Lúc cuộn dở một phần hoặc bị cửa sổ nổi che thì bản vẽ bằng ký tự hiện trở lại.
local M = {}
local layout = require("alacritty-image.layout")
local ns = vim.api.nvim_create_namespace("alacritty-image.inline")
local GAP = 2 -- số ô trống giữa hai ảnh cạnh nhau
local MARGIN = 40 -- vẽ trước vài dòng ngoài màn hình để cuộn không bị giật
local generation = {} ---@type table<integer, integer>
local timers = {} ---@type table<integer, uv.uv_timer_t>
local drawn = {} ---@type table<integer, string>

---@class alacritty-image.Placed
---@field path string
---@field link alacritty-image.Link
---@field left integer
---@field top integer số dòng tính từ ngay dưới dòng văn bản
---@field width integer
---@field height integer
---@field basis integer số ô tương ứng với 100% chiều rộng
---@field lines alacritty-image.Chunk[][]
---@field hidden boolean

---Mỗi dòng văn bản có ảnh ứng với một extmark chứa mọi ảnh của dòng đó.
local placed = {} ---@type table<integer, table<integer, {images:alacritty-image.Placed[], height:integer}>>

---Ghép bản vẽ của các ảnh trên cùng một dòng; ảnh đang ẩn chỉ để lại khoảng trống.
local function compose(group)
  local images = vim.list_slice(group.images)
  table.sort(images, function(a, b)
    return a.left < b.left
  end)
  local lines = {}
  for y = 1, group.height do
    local chunks, col = {}, 0
    for _, image in ipairs(images) do
      local source = not image.hidden and image.lines[y - image.top]
      if source then
        if image.left > col then
          chunks[#chunks + 1] = { (" "):rep(image.left - col) }
          col = image.left
        end
        for _, chunk in ipairs(source) do
          chunks[#chunks + 1] = chunk
          col = col + vim.api.nvim_strwidth(chunk[1])
        end
      end
    end
    lines[y] = #chunks > 0 and chunks or { { " " } }
  end
  return lines
end

local function rect_id(win, mark, index)
  return ("inline-%d-%d-%d"):format(win, mark, index)
end

-- Ảnh trong văn bản hiện hay ẩn: mỗi buffer có trạng thái chung, và một extmark đặt ở đầu link
-- nghĩa là riêng ảnh đó ngược với trạng thái chung. Dùng extmark để nó đi theo link khi sửa văn bản.
local flip_ns = vim.api.nvim_create_namespace("alacritty-image.flip")
local shown = {} ---@type table<integer, boolean>

local function all_shown(buf)
  if shown[buf] == nil then
    return require("alacritty-image").config.inline.enabled
  end
  return shown[buf]
end

local function is_shown(buf, row, link)
  local pos = { row, link.from - 1 }
  local flipped = #vim.api.nvim_buf_get_extmarks(buf, flip_ns, pos, pos, {}) > 0
  return all_shown(buf) ~= flipped
end

local function active(buf)
  local cfg = require("alacritty-image").config.inline
  return vim.api.nvim_buf_is_loaded(buf) and vim.tbl_contains(cfg.filetypes, vim.bo[buf].filetype)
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
    local row = first + i - 1
    local links = {}
    for _, link in ipairs(require("alacritty-image.links").in_line(buf, line)) do
      local visible = is_shown(buf, row, link)
      if visible and link.url then
        link.path = require("alacritty-image.remote").get(link.url)
      end
      local stat = visible and link.path and vim.uv.fs_stat(link.path)
      sig[#sig + 1] = table.concat({ row, link.from, link.path or link.url, tostring(visible), stat and stat.mtime.sec or 0 }, ":")
      if stat then
        links[#links + 1] = link
      end
    end
    -- nhiều ảnh trên một dòng: phần trăm tính trên chỗ còn lại sau khi trừ khoảng cách,
    -- và ảnh không đặt kích thước thì chia đều chiều rộng
    local basis = math.max(1, avail_w - GAP * (#links - 1))
    local share = setmetatable({
      max_width = math.min(cfg.max_width, math.max(1, math.floor(basis / math.max(1, #links)))),
    }, { __index = cfg })
    for _, link in ipairs(links) do
      local w, h, explicit = layout.box(link.attrs, share, basis, avail_h)
      local align = link.attrs.align or cfg.align
      items[#items + 1] = {
        row = row,
        path = link.path,
        width = w,
        height = h,
        explicit = explicit,
        align = align,
        link = link,
        basis = basis,
      }
      sig[#sig + 1] = table.concat({ w, h, tostring(explicit), align }, ":")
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
    -- giữ nguyên extmark của dòng vẫn còn ảnh, để ảnh thật ở đó không bị gỡ rồi vẽ lại
    local old, old_ids = placed[buf] or {}, {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})) do
      old_ids[mark[2]] = old_ids[mark[2]] or mark[1]
    end
    placed[buf] = {}
    local count = vim.api.nvim_buf_line_count(buf)
    local rows = {} ---@type table<integer, alacritty-image.Placed[]>
    for i, item in ipairs(items) do
      if results[i] and item.row < count then
        rows[item.row] = rows[item.row] or {}
        table.insert(rows[item.row], {
          path = item.path,
          link = item.link,
          align = item.align,
          width = results[i].width,
          height = results[i].height,
          basis = item.basis,
          lines = results[i].lines,
          hidden = false,
        })
      end
    end
    for row, images in pairs(rows) do
      local group = { images = images, height = layout.flow(images, avail_w, GAP) }
      local id = old_ids[row]
      for i, image in ipairs(images) do
        local before = id and old[id] and old[id].images[i]
        image.hidden = before ~= nil and before.path == image.path and before.hidden
      end
      id = vim.api.nvim_buf_set_extmark(buf, ns, row, 0, { id = id, virt_lines = compose(group) })
      placed[buf][id] = group
    end
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})) do
      if not placed[buf][mark[1]] then
        vim.api.nvim_buf_del_extmark(buf, ns, mark[1])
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
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, { row, 0 }, { row, -1 }, {})) do
    local group = (placed[buf] or {})[mark[1]]
    for _, image in ipairs(group and group.images or {}) do
      if image.link.from == link.from and image.link.attrs.width == link.attrs.width then
        return image.width / image.basis * 100
      end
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
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})) do
    local id, row = mark[1], mark[2]
    local group = placed[buf][id]
    if group and row + 1 >= info.topline and row + 1 <= info.botline then
      local skip = vim.api.nvim_win_call(win, function()
        return vim.fn.foldclosed(row + 1) ~= -1 or vim.fn.winsaveview().leftcol > 0
      end)
      local text = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
      local pos = vim.fn.screenpos(win, row + 1, math.max(#text, 1))
      for index, image in ipairs(group.images) do
        local top = pos.row + 1 + image.top
        if pos.row > 0 and not skip and top + image.height <= bottom then
          rects[rect_id(win, id, index)] = {
            path = image.path,
            x = info.wincol - 1 + info.textoff + image.left,
            y = top - 1,
            width = image.width,
            height = image.height,
          }
        end
      end
    end
  end
  return rects
end

---Ẩn bản vẽ bằng ký tự của những ảnh đã có ảnh thật đè lên ở mọi cửa sổ đang hiện nó.
---@param shown table<string, table>
function M.hide_covered(shown)
  for buf, groups in pairs(placed) do
    if vim.api.nvim_buf_is_valid(buf) then
      for id, group in pairs(groups) do
        local mark = vim.api.nvim_buf_get_extmark_by_id(buf, ns, id, {})
        local wins = vim.tbl_filter(function(win)
          local info = vim.fn.getwininfo(win)[1]
          return vim.api.nvim_win_get_buf(win) == buf
            and mark[1] ~= nil
            and mark[1] + 1 <= info.botline
            and mark[1] + 1 >= info.topline - 1
        end, vim.api.nvim_tabpage_list_wins(0))
        local changed = false
        for index, image in ipairs(group.images) do
          local hidden = #wins > 0
          for _, win in ipairs(wins) do
            hidden = hidden and shown[rect_id(win, id, index)] ~= nil
          end
          changed = changed or hidden ~= image.hidden
          image.hidden = hidden
        end
        if changed and mark[1] then
          vim.api.nvim_buf_set_extmark(buf, ns, mark[1], mark[2], { id = id, virt_lines = compose(group) })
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

---Hiện mọi ảnh trên dòng của con trỏ; nếu tất cả đang hiện thì ẩn hết.
function M.toggle()
  local buf = vim.api.nvim_get_current_buf()
  local links = require("alacritty-image.links").in_line(buf, vim.api.nvim_get_current_line())
  if not active(buf) or #links == 0 then
    return vim.notify("alacritty-image: không có link ảnh trên dòng này", vim.log.levels.WARN)
  end
  local row = vim.api.nvim_win_get_cursor(0)[1] - 1
  local show = vim.iter(links):any(function(link)
    return not is_shown(buf, row, link)
  end)
  vim.api.nvim_buf_clear_namespace(buf, flip_ns, row, row + 1)
  if show ~= all_shown(buf) then
    for _, link in ipairs(links) do
      vim.api.nvim_buf_set_extmark(buf, flip_ns, row, link.from - 1, {})
    end
  end
  update(buf)
end

---Hiện mọi ảnh trong văn bản; nếu tất cả đang hiện thì ẩn hết.
function M.toggle_all()
  local buf = vim.api.nvim_get_current_buf()
  local mixed = #vim.api.nvim_buf_get_extmarks(buf, flip_ns, 0, -1, { limit = 1 }) > 0
  shown[buf] = mixed or not all_shown(buf)
  vim.api.nvim_buf_clear_namespace(buf, flip_ns, 0, -1)
  update(buf)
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
      shown[ev.buf] = nil
    end,
  })
end

return M
