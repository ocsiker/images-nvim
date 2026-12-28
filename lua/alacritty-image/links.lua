-- Tìm link ảnh trong văn bản, đọc/ghi kích thước và căn lề đi kèm link.
local M = {}
local remote = require("alacritty-image.remote")
local layout = require("alacritty-image.layout")

---@param buf integer
---@param link string
---@return string?
function M.resolve(buf, link)
  link = vim.trim(link)
  if link:match("^%a[%w+.-]+://") then
    if not link:match("^file://") then
      return
    end
    link = vim.uri_to_fname(link)
  end
  local dir = vim.fs.dirname(vim.api.nvim_buf_get_name(buf))
  for _, name in ipairs({ link, (vim.uri_decode(link)) }) do
    if require("alacritty-image").supports(name) or name:lower():match("%.svg$") then
      name = vim.fs.normalize(name)
      local tries = name:sub(1, 1) == "/" and { name, vim.fn.getcwd() .. name }
        or { dir .. "/" .. name, vim.fn.getcwd() .. "/" .. name }
      for _, path in ipairs(tries) do
        local stat = vim.uv.fs_stat(path)
        if stat and stat.type == "file" then
          return vim.fs.normalize(path)
        end
      end
    end
  end
end

-- Trong markdown và HTML, số không kèm đơn vị là pixel.
local function markup_size(value)
  if value and value:match("^[%d.]+$") then
    value = value .. "px"
  end
  return value and layout.valid_size(value) and value or nil
end

-- "|300" hoặc "|300x200" kiểu Obsidian
local function pipe_size(text)
  local w, h = text:match("|%s*(%d+)x(%d+)%s*$")
  w = w or text:match("|%s*(%d+)%s*$")
  return { width = markup_size(w), height = markup_size(h) }
end

local function named(text, name)
  return text:match("%f[%w]" .. name .. "%s*=%s*[\"']?([^\"'%s>}]+)")
end

local function named_attrs(text)
  local align = named(text, "align")
  return {
    width = markup_size(named(text, "width")),
    height = markup_size(named(text, "height")),
    align = align and layout.valid_align(align) and align or nil,
  }
end

---@class alacritty-image.Link
---@field path string? file trên máy
---@field url string? ảnh trên mạng
---@field from integer
---@field to integer
---@field kind "markdown"|"html"
---@field attrs alacritty-image.Attrs

local matchers = {
  { "!%[([^%]]*)%]%(<([^>]+)>[^%)]*%)", "markdown" }, -- ![alt](<a b.png>)
  { "!%[([^%]]*)%]%(([^%s<%)][^%s%)]*)[^%)]*%)", "markdown" }, -- ![alt](a.png "title")
  { "!%[%[([^%]|#]+)([^%]]*)%]%]", "wiki" }, -- ![[a.png|300]]
  { "<img%s[^>]*>", "html" }, -- <img src="a.png" width="300">
}

---@return alacritty-image.Link[]
function M.in_line(buf, line)
  local found = {}
  for _, matcher in ipairs(matchers) do
    local pos = 1
    while true do
      local s, e, a, b = line:find(matcher[1], pos)
      if not s then
        break
      end
      local link, attrs
      if matcher[2] == "html" then
        local tag = line:sub(s, e)
        link = tag:match('%ssrc%s*=%s*"([^"]+)"') or tag:match("%ssrc%s*=%s*'([^']+)'")
        attrs = named_attrs(tag)
      else
        local text
        if matcher[2] == "wiki" then
          link, text = a, b
        else
          text, link = a, b
        end
        attrs = pipe_size(text)
        local block = line:match("^%b{}", e + 1) -- ![](a.png){width=50% align=center}
        if block then
          e = e + #block
          attrs = vim.tbl_extend("force", attrs, named_attrs(block))
        end
      end
      link = link and vim.trim(link)
      local url = link and remote.is_url(link) and link or nil
      local path = link and not url and M.resolve(buf, link) or nil
      if path or url then
        found[#found + 1] =
          { path = path, url = url, from = s, to = e, attrs = attrs, kind = matcher[2] == "html" and "html" or "markdown" }
      end
      pos = e + 1
    end
  end
  table.sort(found, function(x, y)
    return x.from < y.from
  end)
  return found
end

---Link dưới con trỏ; nếu không có thì link đầu tiên trên dòng.
---@return alacritty-image.Link?
function M.link_at_cursor()
  local col = vim.api.nvim_win_get_cursor(0)[2] + 1
  local found = M.in_line(vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_line())
  for _, item in ipairs(found) do
    if item.from <= col and col <= item.to then
      return item
    end
  end
  return found[1]
end

---@return string? path, string? url
function M.at_cursor()
  local link = M.link_at_cursor()
  if link and link.url then
    return nil, link.url
  end
  local cfile = vim.fn.expand("<cfile>")
  if remote.is_url(cfile) and require("alacritty-image").supports((cfile:gsub("[?#].*", ""))) then
    return nil, cfile
  end
  return M.resolve(vim.api.nvim_get_current_buf(), cfile) or (link and link.path)
end

---Ghi thuộc tính vào chính link trong văn bản. `false` nghĩa là xoá thuộc tính đó.
---@param link alacritty-image.Link
---@param changes table<string, string|false>
function M.write_attrs(link, changes)
  local line = vim.api.nvim_get_current_line()
  local text = line:sub(link.from, link.to)
  local names = { "width", "height", "align" }
  if link.kind == "html" then
    local close = text:match("%s*/?>$")
    text = text:sub(1, #text - #close)
    for _, name in ipairs(names) do
      if changes[name] ~= nil then
        for _, value in ipairs({ '"[^"]*"', "'[^']*'", "[^%s\"'>]+" }) do
          text = text:gsub("%s+" .. name .. "%s*=%s*" .. value, "")
        end
        if changes[name] then
          text = ('%s %s="%s"'):format(text, name, (changes[name]:gsub("px$", "")))
        end
      end
    end
    text = text .. close
  else
    local block = text:match("%b{}$") or ""
    text = text:sub(1, #text - #block)
    block = block:sub(2, -2)
    if changes.width ~= nil then -- kích thước mới thay cho |300
      text = text:gsub("|%s*%d+x?%d*%s*(%]%]?)", "%1", 1)
    end
    for _, name in ipairs(names) do
      if changes[name] ~= nil then
        block = (" " .. block):gsub("%s+" .. name .. "%s*=%s*[^%s]+", "")
        if changes[name] then
          block = block .. " " .. name .. "=" .. changes[name]
        end
      end
    end
    block = vim.trim(block)
    text = text .. (block ~= "" and "{" .. block .. "}" or "")
  end
  -- Chỉ thay phần thực sự khác: thay cả link sẽ đẩy extmark ở đầu link (đánh dấu ảnh
  -- đang hiện/ẩn riêng) ra cuối link, và ảnh mất trạng thái đó.
  local old = line:sub(link.from, link.to)
  local same = 0
  while same < math.min(#old, #text) and old:byte(same + 1) == text:byte(same + 1) do
    same = same + 1
  end
  local row = vim.api.nvim_win_get_cursor(0)[1] - 1
  vim.api.nvim_buf_set_text(0, row, link.from - 1 + same, row, link.to, { text:sub(same + 1) })
end

return M
