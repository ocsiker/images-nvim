-- Tải ảnh http(s) về bộ nhớ đệm; các phần khác chỉ làm việc với file trên đĩa.
local M = {}

local RETRY_AFTER = 60 -- giây
local waiting = {} ---@type table<string, fun(path?:string, err?:string)[]>
local failed = {} ---@type table<string, integer>
local used = {} ---@type table<string, true> ảnh mà phiên Neovim này đã tải hoặc hiện
local DAY = 24 * 60 * 60

function M.is_url(link)
  return link:match("^https?://") ~= nil
end

local function cache_path(url)
  return vim.fs.joinpath(vim.fn.stdpath("cache"), "alacritty-image", vim.fn.sha256(url))
end

---@return string? đường dẫn nếu ảnh đã tải về
function M.cached(url)
  local path = cache_path(url)
  if vim.uv.fs_stat(path) then
    used[path] = true
    return path
  end
end

---@param url string
---@param cb fun(path?:string, err?:string)
function M.fetch(url, cb)
  local path = M.cached(url)
  if path then
    return cb(path)
  elseif waiting[url] then
    table.insert(waiting[url], cb)
    return
  elseif vim.fn.executable("curl") == 0 then
    return cb(nil, "cần curl để tải ảnh")
  end
  waiting[url] = { cb }

  path = cache_path(url)
  local part = ("%s.%d.part"):format(path, vim.uv.os_getpid())
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local max_mb = require("alacritty-image").config.remote.max_mb
  -- link tới trang xem file của GitHub trả về HTML; ảnh nằm ở raw.githubusercontent.com
  local source = url:gsub("^https://github%.com/([^/]+/[^/]+)/blob/", "https://raw.githubusercontent.com/%1/")
  vim.system({
    "curl", "--silent", "--show-error", "--fail", "--location", "--globoff",
    "--proto", "=http,https", "--proto-redir", "=http,https",
    "--max-time", "30", "--max-filesize", tostring(max_mb * 1024 * 1024),
    "--write-out", "%{content_type}", "--output", part, "--", source,
  }, { text = true }, function(res)
    vim.schedule(function()
      local mime = (res.stdout or ""):lower()
      local err
      if res.code ~= 0 then
        err = vim.trim(res.stderr or "")
      elseif mime:match("^text/") or mime:match("svg") then
        err = "link trả về " .. mime .. ", không phải ảnh hỗ trợ được"
      elseif not vim.uv.fs_rename(part, path) then
        err = "không ghi được " .. path
      end
      if err then
        vim.uv.fs_unlink(part)
        failed[url] = os.time()
      else
        used[path] = true
      end
      local callbacks = waiting[url]
      waiting[url] = nil
      for _, callback in ipairs(callbacks) do
        callback(not err and path or nil, err)
      end
    end)
  end)
end

---Dùng khi vẽ ảnh trong văn bản: trả về ngay nếu có sẵn, nếu chưa thì tải ngầm rồi vẽ lại.
---@return string?
function M.get(url)
  local path = M.cached(url)
  if path or not require("alacritty-image").config.remote.enabled then
    return path
  end
  if waiting[url] or (failed[url] and os.time() - failed[url] < RETRY_AFTER) then
    return
  end
  M.fetch(url, function(done, err)
    if done then
      require("alacritty-image.inline").redraw()
    else
      vim.notify(("alacritty-image: không tải được %s\n%s"):format(url, err), vim.log.levels.WARN)
    end
  end)
end

function M.clear()
  failed = {}
  return vim.fn.delete(vim.fs.dirname(cache_path("")), "rf") == 0
end

---Xoá các file trong bộ nhớ đệm đã tải quá số giây cho trước.
local function purge(max_age)
  local dir = vim.fs.dirname(cache_path(""))
  for name, type in vim.fs.dir(dir) do
    local path = vim.fs.joinpath(dir, name)
    local stat = type == "file" and vim.uv.fs_stat(path)
    if stat and os.time() - stat.mtime.sec > max_age then
      vim.uv.fs_unlink(path)
    end
  end
end

function M.setup(group)
  local keep = require("alacritty-image").config.remote.keep
  if keep == "forever" then
    return
  elseif type(keep) == "number" and keep > 0 then
    return vim.schedule(function()
      purge(keep * DAY)
    end)
  elseif keep ~= "session" then
    return vim.notify('alacritty-image: remote.keep phải là "forever", "session" hoặc số ngày', vim.log.levels.ERROR)
  end
  vim.schedule(function()
    purge(DAY) -- ảnh sót lại từ phiên bị tắt đột ngột
  end)
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      for path in pairs(used) do
        vim.uv.fs_unlink(path)
      end
    end,
  })
end

return M
