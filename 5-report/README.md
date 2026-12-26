# 5-report — Báo cáo giữa kỳ (Topic 16: Proxmox Backup Server)

Báo cáo tiếng Anh theo template BKIC (pdfLaTeX, bảng mã T5 cho tiếng Việt):
*Centralized Backup and Recovery of an Alpine Linux Server with an SQLite Database Using Proxmox Backup Server*.

| Đường dẫn | Nội dung |
|---|---|
| [main.tex](main.tex) | Preamble, thông tin chung (`\studentOne`, `\supervisor`, …), thứ tự các phần, tài liệu tham khảo |
| `Chapter 1..7.tex` | Nội dung: giới thiệu, cách PBS hoạt động, so sánh, lab, tấn công và khôi phục, TCVN 11930:2017, hạn chế |
| `Cover page`, `Abbreviations`, `Duty roster`, `Assessment` `.tex` | Các phần phụ (đã bỏ Preface, Abstract, Appendix, trang đề tài) |
| `Figures/` | Hình dùng trong báo cáo (hiện có `logoBK.png`) |
| [agent.md](agent.md) | Hướng dẫn cho agent viết lại văn bản theo plain English (bỏ giọng AI) |
| [Dockerfile](Dockerfile), [Makefile](Makefile) | Build lặp lại được — không cài TeX lên máy host |

```bash
make image   # lần đầu: dựng image Docker (pdfLaTeX + texlive-lang-other cho T5)
make pdf     # build main.pdf (latexmk tự chạy lại để cập nhật mục lục)
make watch   # tự build lại mỗi khi lưu file
make clean   # xoá file trung gian (giữ main.pdf)
```

## Việc cần điền

Tìm các ô vàng `[... to be filled]` trong PDF, hoặc `grep -rn 'fillin\|figplaceholder' *.tex`:
tên người phụ trách trong Duty roster (`main.tex`, `Duty roster.tex`), và các ảnh chụp
`\figplaceholder{...}` trong các chương (thay bằng `\includegraphics[width=0.75\linewidth]{Figures/...}`).

Bằng chứng/số liệu lấy từ lab và `4-slides/NOTES.md`.
