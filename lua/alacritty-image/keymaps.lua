-- Phím tắt chỉnh ảnh, chỉ gắn vào buffer markdown và buffer ảnh.
local M = {}

local actions = {
  left = { "Image align left", "Căn trái" },
  center = { "Image align center", "Căn giữa" },
  right = { "Image align right", "Căn phải" },
  bigger = { "Image size +", "Phóng to" },
  smaller = { "Image size -", "Thu nhỏ" },
  reset = { "Image size auto", "Kích thước mặc định" },
  hover = { "Image hover", "Xem trong cửa sổ nổi" },
  toggle = { "Image toggle", "Hiện/ẩn ảnh trên dòng này" },
  toggle_all = { "Image! toggle", "Hiện/ẩn mọi ảnh trong văn bản" },
}

local function attach(buf, is_image)
  local keys = require("alacritty-image").config.keys
  for name, action in pairs(actions) do
    local list = type(keys[name]) == "table" and keys[name] or { keys[name] or nil }
    if not (is_image and name:match("^toggle")) then
      for _, key in ipairs(list) do
        local lhs = key:sub(1, 1) == "<" and key or keys.prefix .. key
        vim.keymap.set("n", lhs, "<cmd>" .. action[1] .. "<cr>", { buffer = buf, desc = action[2] })
      end
    end
  end
  local ok, wk = pcall(require, "which-key")
  if not ok then
    return
  end
  pcall(wk.add, { { keys.prefix, group = "image", buffer = buf } })
  if keys.repeat_mode then
    vim.keymap.set("n", keys.prefix .. keys.repeat_mode, function()
      wk.show({ keys = keys.prefix, loop = true })
    end, { buffer = buf, desc = "Chỉnh liên tiếp (Esc để thoát)" })
  end
end

function M.setup(group)
  local config = require("alacritty-image").config
  if not config.keys then
    return
  end
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    callback = function(ev)
      if ev.match == "image" or vim.tbl_contains(config.inline.filetypes, ev.match) then
        attach(ev.buf, ev.match == "image")
      end
    end,
  })
end

return M
