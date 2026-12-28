local M = {}

---@class alacritty-image.Config
M.config = {
  -- "auto": ueberzugpp (đúng pixel) nếu môi trường hỗ trợ, còn lại dùng chafa (ký tự màu)
  -- "ueberzugpp" | "chafa": ép dùng một backend
  backend = "auto",
  -- đuôi file được mở dưới dạng ảnh thay vì nội dung nhị phân
  formats = { "png", "jpg", "jpeg", "gif", "bmp", "webp", "tif", "tiff", "avif", "heic" },
  chafa = {
    symbols = "block+sextant+space", -- Alacritty < 0.13.2: dùng "block+space"
    font_ratio = 0.5, -- rộng / cao của một ô chữ; chỉnh nếu ảnh bị méo
    args = {},
  },
  -- ảnh nằm ngay dưới dòng chứa link; ảnh thật khi hiện trọn vẹn, ký tự màu khi cuộn dở
  inline = {
    enabled = true,
    filetypes = { "markdown", "markdown.mdx", "quarto", "rmd", "vimwiki" },
    max_width = 80,
    max_height = 20,
  },
  -- cửa sổ nổi khi gọi :AlacrittyImage hover
  hover = { max_width = 100, max_height = 30, border = "rounded" },
}

local did_setup = false

---@return "ueberzugpp"|"chafa", string reason
function M.backend()
  local want = M.config.backend
  if want ~= "auto" then
    return want, "đặt trong cấu hình"
  end
  local ok, reason = require("alacritty-image.ueberzug").supported()
  return ok and "ueberzugpp" or "chafa", reason
end

function M.supports(path)
  local ext = vim.fn.fnamemodify(path, ":e"):lower()
  return vim.tbl_contains(M.config.formats, ext)
end

-- LazyVim mở ảnh (buffer và khung xem trước của picker) qua Snacks.image.buf.attach,
-- vốn cần kitty graphics protocol. Thay đúng hàm đó là cả hai chỗ cùng chạy.
local function patch_snacks()
  local ok, buf = pcall(require, "snacks.image.buf")
  if not ok or buf._alacritty_image then
    return
  end
  local original = buf.attach
  buf._alacritty_image = true
  buf.attach = function(b, opts)
    local src = opts and opts.src or vim.api.nvim_buf_get_name(b)
    if M.supports(src) then
      return require("alacritty-image.view").attach(b, src)
    end
    return original(b, opts)
  end
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  if did_setup then
    return
  end
  did_setup = true

  local group = vim.api.nvim_create_augroup("alacritty-image", { clear = true })
  local pattern = vim.tbl_map(function(ext)
    -- khớp cả chữ hoa: *.PNG
    return "*." .. ext:gsub("%a", function(c)
      return "[" .. c:lower() .. c:upper() .. "]"
    end)
  end, M.config.formats)

  vim.api.nvim_create_autocmd("BufReadCmd", {
    group = group,
    pattern = pattern,
    callback = function(ev)
      require("alacritty-image.view").attach(ev.buf, vim.api.nvim_buf_get_name(ev.buf))
    end,
  })
  -- buffer chỉ chứa hình vẽ: không bao giờ ghi đè lên file ảnh gốc
  vim.api.nvim_create_autocmd("BufWriteCmd", {
    group = group,
    pattern = pattern,
    callback = function(ev)
      vim.bo[ev.buf].modified = false
      vim.notify("alacritty-image: ảnh chỉ để xem, không ghi file", vim.log.levels.WARN)
    end,
  })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      require("alacritty-image.chafa").restore_highlights()
    end,
  })

  require("alacritty-image.view").setup(group)
  require("alacritty-image.inline").setup(group)

  if package.loaded["snacks"] then
    patch_snacks()
  else
    vim.api.nvim_create_autocmd("VimEnter", { group = group, once = true, callback = patch_snacks })
  end

  vim.api.nvim_create_user_command("AlacrittyImage", function(args)
    local sub = args.fargs[1] or "hover"
    if sub == "hover" then
      require("alacritty-image.hover").show()
    elseif sub == "toggle" then
      require("alacritty-image.inline").toggle()
    elseif sub == "info" then
      vim.cmd("checkhealth alacritty-image")
    else
      vim.notify("alacritty-image: không có lệnh " .. sub, vim.log.levels.ERROR)
    end
  end, {
    nargs = "?",
    complete = function()
      return { "hover", "toggle", "info" }
    end,
    desc = "Xem ảnh trong Alacritty",
  })
end

return M
