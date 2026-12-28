-- Tìm đường dẫn ảnh trong văn bản và đổi thành đường dẫn thật trên đĩa.
local M = {}

local patterns = {
  "!%[[^%]]*%]%(<([^>]+)>[^%)]*%)", -- ![alt](<a b.png>)
  "!%[[^%]]*%]%(([^%s<%)][^%s%)]*)[^%)]*%)", -- ![alt](a.png "title")
  "!%[%[([^%]|#]+)[^%]]*%]%]", -- ![[a.png|300]]
  "<img[^>]-src=[\"']([^\"']+)[\"']", -- <img src="a.png">
}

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

---@return {path:string, from:integer, to:integer}[]
function M.in_line(buf, line)
  local found = {}
  for _, pat in ipairs(patterns) do
    local pos = 1
    while true do
      local s, e, link = line:find(pat, pos)
      if not s then
        break
      end
      local path = M.resolve(buf, link)
      if path then
        found[#found + 1] = { path = path, from = s, to = e }
      end
      pos = e + 1
    end
  end
  table.sort(found, function(a, b)
    return a.from < b.from
  end)
  return found
end

---Ảnh dưới con trỏ; nếu không có thì ảnh đầu tiên trên dòng.
function M.at_cursor()
  local buf = vim.api.nvim_get_current_buf()
  local col = vim.api.nvim_win_get_cursor(0)[2] + 1
  local found = M.in_line(buf, vim.api.nvim_get_current_line())
  for _, item in ipairs(found) do
    if item.from <= col and col <= item.to then
      return item.path
    end
  end
  return M.resolve(buf, vim.fn.expand("<cfile>")) or (found[1] and found[1].path)
end

return M
