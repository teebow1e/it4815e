# 4-slides — Topic 16: Proxmox Backup Server (Nhóm B, TCVN 11930:2017)

Bộ slide tiếng Anh (Beamer, theme HUST, XeLaTeX) và tài liệu thuyết trình bằng tiếng Việt.

| Đường dẫn | Nội dung |
|---|---|
| [main.tex](main.tex) / `main.pdf` | Slide (18 slide có đánh số + các trang chia phần) |
| [NOTES.md](NOTES.md) | **Sổ tay thuyết trình bằng tiếng Việt**: nguyên lý PBS, so sánh, giải thích lab, bảng TCVN, checklist bằng chứng, ngân hàng câu hỏi xoáy |
| [diagrams/](diagrams/) | Nguồn figure sửa được trong draw.io (`*.drawio`) và script sinh figure bằng Deno (`gen.ts`, `lib.ts`) |
| [figures/](figures/) | Ảnh PNG xuất từ draw.io, dùng trong slide |
| `source/`, `assets/` | Theme HUST (lấy từ `Supporter09/cilium-k8s-lab/slides`) |
| [Dockerfile](Dockerfile), [Makefile](Makefile) | Build lặp lại được — không cài gì lên máy host |

```bash
make image     # lần đầu: dựng image Docker chứa XeLaTeX
make figures   # sinh lại diagrams/*.drawio và figures/*.png (draw.io chạy trong Docker)
make pdf       # build main.pdf
```

## Việc cần làm trước khi thuyết trình

1. Điền tên và MSSV của 2 thành viên vào `\author{}` trong `main.tex`.
2. Chụp bằng chứng E1–E10 theo checklist ở mục 7 của `NOTES.md`.
3. Cập nhật cột *Status* ở 2 slide bảng TCVN (slide 12–13) cho khớp trạng thái lab thực tế.
