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
4. Thêm vào `alacritty.toml`. Nếu thiếu, ảnh có thể lệch tối đa nửa ô chữ, vì ueberzugpp
   giả định phần lề dư được chia đều hai bên:

   ```toml
   [window]
   dynamic_padding = true
   ```
5. Chạy `:checkhealth alacritty-image`.

Cần Neovim 0.11 trở lên.

## Cách dùng

- Mở file ảnh (`:e a.png`, explorer...) để xem ảnh trong buffer.
- Picker của LazyVim (`<leader><space>`) xem trước được ảnh.
- Markdown: ảnh hiện dưới dòng chứa `![](a.png)`, `![[a.png]]` hoặc `<img src="a.png">`.
- `:AlacrittyImage hover`: ảnh dưới con trỏ, trong cửa sổ nổi.
- `:AlacrittyImage toggle`: bật/tắt ảnh trong markdown.

### Kích thước và vị trí

| Lệnh | Tác dụng |
| --- | --- |
| `:AlacrittyImage size 50%` | rộng bằng nửa cửa sổ |
| `:AlacrittyImage size 60` | rộng 60 ô chữ |
| `:AlacrittyImage size 300px` | rộng 300 pixel |
| `:AlacrittyImage size 60x20` | nằm gọn trong khung 60 cột, 20 dòng |
| `:AlacrittyImage size auto` | về kích thước mặc định |
| `:AlacrittyImage align center` | căn `left`, `center` hoặc `right` |

Trong markdown, lệnh áp dụng cho ảnh trên dòng của con trỏ và ghi vào chính link đó, nên lần sau
mở lại vẫn giữ nguyên. Thêm `!` (`:AlacrittyImage! align center`) để áp dụng cho mọi ảnh trong
phiên này; ảnh có thuộc tính riêng vẫn giữ thuộc tính của nó.

Có thể viết thẳng vào link, số không kèm đơn vị là pixel:

```markdown
![alt](a.png){width=50% align=center}
![alt|300](a.png)
![[a.png|300x200]]
<img src="a.png" width="300" align="right">
```

Đặt mặc định cho mọi ảnh trong cấu hình:

```lua
opts = {
  inline = { width = "50%", align = "center" }, -- ảnh trong markdown
  view = { align = "center" }, -- khi mở thẳng file ảnh
},
```

Ảnh luôn giữ tỉ lệ và không vượt quá cửa sổ.

Mọi tuỳ chọn và giá trị mặc định nằm ở đầu `lua/alacritty-image/init.lua`.

## Giới hạn

- Ảnh trong markdown cuộn dở, hoặc bị cửa sổ nổi che, tạm hiện bằng ký tự màu.
- GIF trong bản vẽ chafa chỉ hiện khung đầu.
- Chưa tải ảnh từ URL.
- Tỉ lệ ô chữ được đo tự động. Nếu ảnh ký tự vẫn méo, đặt `chafa.font_ratio` bằng một số.
