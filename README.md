# images-nvim

Xem ảnh trong Neovim/LazyVim trên Alacritty, có hoặc không có tmux.

![Ảnh trong LazyVim, Alacritty và tmux](assets/demo-tmux.png)

Alacritty không có giao thức ảnh, nên plugin dùng hai cách:

| Backend | Khi nào | Chất lượng |
| --- | --- | --- |
| [ueberzugpp](https://github.com/jstkdng/ueberzugpp) | X11, Sway, Hyprland; Niri và Wayfire khi không có tmux | đúng pixel |
| [chafa](https://hpjansson.org/chafa/) | mọi nơi còn lại, kể cả SSH và macOS | ký tự màu |

## Cài đặt (X11)

1. Cài `chafa` (bắt buộc) và `ueberzugpp`. ImageMagick là tuỳ chọn, để đọc BMP/HEIC.
   - Arch: `sudo pacman -S chafa ueberzugpp imagemagick`
   - Debian/Ubuntu/Fedora: `chafa` có trong kho của distro, `ueberzugpp` lấy ở
     [openSUSE Build Service](https://software.opensuse.org/download.html?project=home%3Ajustkidding&package=ueberzugpp)
2. Tạo `~/.config/nvim/lua/plugins/alacritty-image.lua`:

   ```lua
   return {
     {
       "ocsiker/images-nvim",
       main = "alacritty-image",
       lazy = false,
       opts = {},
       keys = {
         { "<leader>ci", "<cmd>AlacrittyImage hover<cr>", desc = "Xem ảnh dưới con trỏ" },
       },
     },
   }
   ```
3. Nếu dùng tmux, thêm vào `~/.tmux.conf` rồi detach và attach lại:

   ```tmux
   set -as terminal-features ",alacritty*:RGB,xterm-256color:RGB"
   set -g focus-events on
   ```
4. Chạy `:checkhealth alacritty-image`.

Cần Neovim 0.11 trở lên.

## Cách dùng

- Mở file ảnh (`:e a.png`, explorer...) để xem ảnh trong buffer.
- Picker của LazyVim (`<leader><space>`) xem trước được ảnh.
- Markdown: ảnh hiện dưới dòng chứa `![](a.png)`, `![[a.png]]` hoặc `<img src="a.png">`.
- `:AlacrittyImage hover`: ảnh dưới con trỏ, trong cửa sổ nổi.
- `:AlacrittyImage toggle`: bật/tắt ảnh trong markdown.

Mọi tuỳ chọn và giá trị mặc định nằm ở đầu `lua/alacritty-image/init.lua`.

## Giới hạn

- Ảnh trong markdown cuộn dở, hoặc bị cửa sổ nổi che, tạm hiện bằng ký tự màu.
- GIF trong bản vẽ chafa chỉ hiện khung đầu.
- Chưa tải ảnh từ URL.
- Nếu ảnh bị méo hoặc có viền thừa, chỉnh `chafa.font_ratio` (rộng/cao của một ô chữ).
