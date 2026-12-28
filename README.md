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
- `:Image hover`: ảnh dưới con trỏ, trong cửa sổ nổi.
- `:Image toggle`: hiện/ẩn mọi ảnh trên dòng của con trỏ. `:Image! toggle`: hiện/ẩn mọi ảnh trong văn bản.
  Muốn mở file mà ảnh ẩn sẵn: `opts = { inline = { enabled = false } }`.

### Ảnh từ internet

Viết link như ảnh trên máy:

```markdown
![mô tả](https://example.com/anh.jpg)
![mô tả](https://example.com/anh.jpg){width=50% align=center}
![mô tả](<https://example.com/anh (1).jpg>)
```

Ảnh được tải bằng `curl` khi sắp hiện ra và lưu trong `~/.cache/nvim/alacritty-image`, nên lần sau mở
không cần mạng. `:Image clear` xoá bộ nhớ đệm. Mặc định ảnh được giữ mãi; đặt `keep` để tự xoá:

```lua
opts = { remote = { keep = "session" } }, -- xoá khi thoát Neovim
opts = { remote = { keep = 7 } }, -- xoá ảnh đã tải quá 7 ngày, kiểm tra mỗi lần mở Neovim
```

Trang chứa ảnh sẽ biết bạn vừa mở file; tắt tự tải bằng
`opts = { remote = { enabled = false } }`, khi đó `:Image hover` vẫn tải ảnh dưới con trỏ.

### Phím tắt

Dùng trong markdown (đặt con trỏ trên dòng có ảnh) và khi mở thẳng file ảnh:

| Phím | Tác dụng |
| --- | --- |
| `<leader>il` / `ic` / `ir` | căn trái / giữa / phải |
| `<leader>i+` / `i-` | phóng to / thu nhỏ 10% bề rộng cửa sổ |
| `<leader>i0` | kích thước mặc định |
| `<leader>iv` | xem trong cửa sổ nổi |
| `<leader>t` (hoặc `it`) | hiện/ẩn mọi ảnh trên dòng của con trỏ, chỉ trong markdown |
| `<leader>T` (hoặc `iT`) | hiện/ẩn mọi ảnh trong văn bản |
| `<leader>i<space>` | giữ bảng phím mở để bấm liên tiếp, `Esc` để thoát |

Đổi phím bằng `opts = { keys = { prefix = "<leader>m", center = "m" } }`, tắt hết bằng `keys = false`.

### Kích thước và vị trí

| Lệnh | Tác dụng |
| --- | --- |
| `:Image size 50%` | rộng bằng nửa cửa sổ |
| `:Image size 60` | rộng 60 ô chữ |
| `:Image size 300px` | rộng 300 pixel |
| `:Image size 60x20` | nằm gọn trong khung 60 cột, 20 dòng |
| `:Image size +` / `-` | phóng to / thu nhỏ một nấc 10% |
| `:Image size auto` | về kích thước mặc định |
| `:Image align center` | căn `left`, `center` hoặc `right` |

Trong markdown, lệnh áp dụng cho ảnh trên dòng của con trỏ và ghi vào chính link đó, nên lần sau
mở lại vẫn giữ nguyên. Thêm `!` (`:Image! align center`) để áp dụng cho mọi ảnh trong
phiên này; ảnh có thuộc tính riêng vẫn giữ thuộc tính của nó.

Có thể viết thẳng vào link, số không kèm đơn vị là pixel:

```markdown
![alt](a.png){width=50% align=center}
![alt|300](a.png)
![[a.png|300x200]]
<img src="a.png" width="300" align="right">
```

Nhiều ảnh trên cùng một dòng được xếp cạnh nhau, hết chỗ thì xuống hàng. Không đặt kích thước thì
chúng chia đều chiều rộng; mỗi ảnh vẫn có thể đặt riêng:

```markdown
![](a.png) ![](b.png)
![](a.png){width=30%} ![](b.png){width=70%}
![](a.png){align=left} ![](b.png){align=right}
```

Đặt mặc định cho mọi ảnh trong cấu hình:

```lua
opts = {
  inline = { width = "50%", align = "center" }, -- ảnh trong markdown
  view = { align = "center" }, -- khi mở thẳng file ảnh
},
```

Ảnh luôn giữ tỉ lệ và không vượt quá cửa sổ.

Lệnh cũ `:AlacrittyImage` vẫn chạy.

Mọi tuỳ chọn và giá trị mặc định nằm ở đầu `lua/alacritty-image/init.lua`.

## Giới hạn

- Ảnh thật là cửa sổ riêng đè lên Alacritty nên luôn theo sau chữ một chút khi cuộn, trong tmux thì rõ hơn.
  Hiệu ứng cuộn mượt của LazyVim làm điều này dễ thấy hơn; tắt bằng `<leader>uS`, hoặc tắt hẳn bằng
  `vim.g.snacks_scroll = false` trong `lua/config/options.lua`.
- Ảnh trong markdown cuộn dở, hoặc bị cửa sổ nổi che, tạm hiện bằng ký tự màu.
- GIF trong bản vẽ chafa chỉ hiện khung đầu.
- Ảnh SVG từ internet (thường là huy hiệu trong README) không được hiện.
- Tỉ lệ ô chữ được đo tự động. Nếu ảnh ký tự vẫn méo, đặt `chafa.font_ratio` bằng một số.
