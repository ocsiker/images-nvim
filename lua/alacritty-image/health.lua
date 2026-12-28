local M = {}

function M.check()
  local h = vim.health
  h.start("alacritty-image")
  if vim.fn.has("nvim-0.11") == 1 then
    h.ok("Neovim >= 0.11")
  else
    h.error("Cần Neovim >= 0.11")
  end
  if vim.fn.executable("chafa") == 1 then
    h.ok("chafa: " .. vim.fn.systemlist({ "chafa", "--version" })[1])
  else
    h.error("Chưa cài chafa", { "Arch: pacman -S chafa", "Debian/Ubuntu: apt install chafa", "macOS: brew install chafa" })
  end
  if vim.fn.executable("curl") == 1 then
    h.ok("curl: tải được ảnh từ internet")
  else
    h.warn("Chưa cài curl nên không hiện được ảnh từ internet")
  end
  local backend, reason = require("alacritty-image").backend()
  h.info(("Backend đang dùng: %s (%s)"):format(backend, reason))
  if vim.o.termguicolors then
    h.ok("termguicolors đang bật")
  else
    h.error("termguicolors đang tắt nên ảnh sẽ không có màu", { "vim.opt.termguicolors = true" })
  end
  if vim.env.TMUX then
    local features = vim.fn.system({ "tmux", "display-message", "-p", "#{client_termfeatures}" })
    if features:find("RGB") then
      h.ok("tmux truyền đủ màu RGB")
    else
      h.warn("tmux đang giảm màu ảnh xuống 256 màu", {
        'Thêm vào ~/.tmux.conf: set -as terminal-features ",alacritty*:RGB,xterm-256color:RGB"',
        "Sau đó detach rồi attach lại",
      })
    end
  end
end

return M
