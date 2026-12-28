-- Chạy chafa và đổi đầu ra ANSI thành các đoạn {text, {nhóm highlight}}.
local M = {}

---@alias alacritty-image.Chunk { [1]: string, [2]: string[] }
---@class alacritty-image.Render
---@field lines alacritty-image.Chunk[][]
---@field width integer
---@field height integer

local cache, cache_keys = {}, {} ---@type table<string, alacritty-image.Render>, string[]
local CACHE_MAX = 64
local groups, group_count = {}, 0
local has_probe ---@type boolean?

-- Neovim giới hạn khoảng 20000 nhóm highlight. Tách nhóm chữ và nhóm nền, giữ 5 bit
-- mỗi kênh màu, rồi giảm còn 4 bit (tối đa 8192 nhóm nữa) khi đã dùng nhiều.
local GROUP_SOFT_LIMIT = 8000

local function quantize(r, g, b)
  local step = group_count < GROUP_SOFT_LIMIT and 255 / 31 or 17
  local function q(v)
    return math.floor(math.floor(v / step + 0.5) * step + 0.5)
  end
  return ("%02x%02x%02x"):format(q(r), q(g), q(b))
end

local function group(kind, color)
  local name = "AlacrittyImage" .. kind .. color
  if not groups[name] then
    groups[name] = kind == "Fg" and { fg = "#" .. color } or { bg = "#" .. color }
    group_count = group_count + 1
    vim.api.nvim_set_hl(0, name, groups[name])
  end
  return name
end

function M.restore_highlights()
  for name, spec in pairs(groups) do
    vim.api.nvim_set_hl(0, name, spec)
  end
  vim.api.nvim_set_hl(0, "AlacrittyImageReverse", { reverse = true })
end
M.restore_highlights()

---@param out string
---@return alacritty-image.Render
function M.parse(out)
  local lines, width = {}, 0
  local fg, bg, reverse

  local function sgr(params)
    local p = vim.tbl_map(tonumber, vim.split(params == "" and "0" or params, ";"))
    local i = 1
    while i <= #p do
      local c = p[i]
      if c == 0 then
        fg, bg, reverse = nil, nil, nil
      elseif c == 7 then
        reverse = true
      elseif c == 27 then
        reverse = nil
      elseif c == 39 then
        fg = nil
      elseif c == 49 then
        bg = nil
      elseif (c == 38 or c == 48) and p[i + 1] == 2 and p[i + 4] then
        local color = quantize(p[i + 2], p[i + 3], p[i + 4])
        if c == 38 then
          fg = color
        else
          bg = color
        end
        i = i + 4
      end
      i = i + 1
    end
  end

  for _, raw in ipairs(vim.split(out, "\n", { plain = true })) do
    local chunks, pos, w = {}, 1, 0
    while pos <= #raw do
      local s, e, params, final = raw:find("\27%[([%d;?]*)(%a)", pos)
      local text = raw:sub(pos, (s or 0) - 1)
      if text ~= "" then
        local hl = {}
        if fg then
          hl[#hl + 1] = group("Fg", fg)
        end
        if bg then
          hl[#hl + 1] = group("Bg", bg)
        end
        if reverse then
          hl[#hl + 1] = "AlacrittyImageReverse"
        end
        chunks[#chunks + 1] = { text, hl }
        w = w + vim.api.nvim_strwidth(text)
      end
      if not s then
        break
      end
      if final == "m" then
        sgr(params)
      end
      pos = e + 1
    end
    if #chunks > 0 then
      lines[#lines + 1] = chunks
      width = math.max(width, w)
    end
  end
  return { lines = lines, width = width, height = #lines }
end

---@param path string
---@param width integer
---@param height integer
---@param stretch boolean phóng to ảnh nhỏ cho vừa khung
---@param cb fun(render?: alacritty-image.Render, err?: string)
function M.render(path, width, height, stretch, cb)
  local stat = vim.uv.fs_stat(path)
  if not stat then
    return cb(nil, "Không tìm thấy file: " .. path)
  end
  if vim.fn.executable("chafa") == 0 then
    return cb(nil, "Chưa cài chafa. Xem :checkhealth alacritty-image")
  end
  local opts = require("alacritty-image").config.chafa
  local ratio = require("alacritty-image.cell").ratio()
  local key = table.concat({ path, ratio, stat.mtime.sec, stat.mtime.nsec, stat.size, width, height, tostring(stretch) }, "\0")
  if cache[key] then
    return cb(cache[key])
  end
  if has_probe == nil then
    has_probe = (vim.system({ "chafa", "--help" }, { text = true }):wait().stdout or ""):find("--probe", 1, true) ~= nil
  end

  local cmd = { "chafa", "--format", "symbols", "--colors", "full", "--animate", "off", "--polite", "on" }
  if has_probe then
    vim.list_extend(cmd, { "--probe", "off" }) -- chafa mới hỏi terminal, sẽ lẫn vào phím gõ của Neovim
  end
  vim.list_extend(cmd, { "--symbols", opts.symbols, "--font-ratio", ("%.4f"):format(ratio) })
  vim.list_extend(cmd, { "--size", ("%dx%d"):format(math.max(width, 1), math.max(height, 1)) })
  if stretch then
    vim.list_extend(cmd, { "--scale", "max" })
  end
  vim.list_extend(cmd, opts.args)
  cmd[#cmd + 1] = "--"

  local function run(file, on_fail)
    vim.system(vim.list_extend({ unpack(cmd) }, { file }), { text = true, timeout = 15000 }, function(res)
      vim.schedule(function()
        if res.code ~= 0 or (res.stdout or "") == "" then
          return on_fail(vim.trim(res.stderr or ""))
        end
        local render = M.parse(res.stdout)
        if not cache[key] then
          cache_keys[#cache_keys + 1] = key
          if #cache_keys > CACHE_MAX then
            cache[table.remove(cache_keys, 1)] = nil
          end
        end
        cache[key] = render
        cb(render)
      end)
    end)
  end

  run(path, function(err)
    local fail = function()
      cb(nil, "chafa không đọc được ảnh: " .. err)
    end
    -- chafa không đọc được mọi định dạng (BMP, HEIC...): nhờ ImageMagick đổi sang PNG
    local magick = vim.fn.executable("magick") == 1 and "magick" or vim.fn.executable("convert") == 1 and "convert"
    if not magick then
      return fail()
    end
    local png = vim.fn.tempname() .. ".png"
    vim.system({ magick, path .. "[0]", png }, { timeout = 15000 }, function(res)
      vim.schedule(function()
        if res.code ~= 0 then
          return fail()
        end
        run(png, fail)
      end)
    end)
  end)
end

return M
