local M = {}

local function open(path, name)
  local opts = require("alacritty-image").config.hover
  local width = math.min(opts.max_width, vim.o.columns - 4)
  local height = math.min(opts.max_height, vim.o.lines - 6)
  local origin = vim.api.nvim_get_current_win()
  require("alacritty-image.chafa").render(path, width, height, false, function(render, err)
    if not render then
      return vim.notify("alacritty-image: " .. err, vim.log.levels.ERROR)
    end
    if vim.api.nvim_get_current_win() ~= origin then
      return
    end
    local source = vim.api.nvim_get_current_buf()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    local win = vim.api.nvim_open_win(buf, false, {
      relative = "cursor",
      row = 1,
      col = 0,
      width = render.width,
      height = render.height,
      style = "minimal",
      border = opts.border,
      title = " " .. name .. " ",
      zindex = 60,
    })
    require("alacritty-image.view").attach(buf, path)

    local group = vim.api.nvim_create_augroup("alacritty-image.hover", { clear = true })
    vim.api.nvim_create_autocmd({ "CursorMoved", "InsertEnter", "BufLeave" }, {
      group = group,
      buffer = source,
      once = true,
      callback = function()
        pcall(vim.api.nvim_win_close, win, true)
      end,
    })
  end)
end

function M.show()
  local path, url = require("alacritty-image.links").at_cursor()
  if path then
    return open(path, vim.fs.basename(path))
  elseif not url then
    return vim.notify("alacritty-image: không có ảnh nào dưới con trỏ", vim.log.levels.WARN)
  end
  local win, cursor = vim.api.nvim_get_current_win(), vim.api.nvim_win_get_cursor(0)
  require("alacritty-image.remote").fetch(url, function(file, err)
    if not file then
      return vim.notify("alacritty-image: không tải được " .. url .. "\n" .. err, vim.log.levels.ERROR)
    end
    -- người dùng đã đi chỗ khác trong lúc chờ tải
    if vim.api.nvim_get_current_win() == win and vim.deep_equal(cursor, vim.api.nvim_win_get_cursor(win)) then
      open(file, vim.fs.basename((url:gsub("[?#].*", ""))))
    end
  end)
end

return M
