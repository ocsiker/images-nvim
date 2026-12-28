-- Tải ảnh http(s) về bộ nhớ đệm; các phần khác chỉ làm việc với file trên đĩa.
local M = {}

local RETRY_AFTER = 60 -- giây
local waiting = {} ---@type table<string, fun(path?:string, err?:string)[]>
local failed = {} ---@type table<string, integer>

function M.is_url(link)
  return link:match("^https?://") ~= nil
end

local function cache_path(url)
  return vim.fs.joinpath(vim.fn.stdpath("cache"), "alacritty-image", vim.fn.sha256(url))
end

---@return string? đường dẫn nếu ảnh đã tải về
function M.cached(url)
  local path = cache_path(url)
  return vim.uv.fs_stat(path) and path or nil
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

return M
