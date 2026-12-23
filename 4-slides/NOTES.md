# Sổ tay thuyết trình — Topic 16: Proxmox Backup Server (PBS), Nhóm B (TCVN 11930:2017)

Tài liệu này để **hiểu sâu đến mức trả lời được câu hỏi xoáy**. Slide (`main.tex`) cố ý ít chữ; mọi chi tiết nằm ở đây.

**Quy ước độ tin cậy** (rất quan trọng khi bị hỏi dồn — đừng khẳng định chắc nếu chưa kiểm):

| Ký hiệu | Nghĩa |
|---|---|
| ✅ | Đã đối chiếu trực tiếp với tài liệu chính thức (PBS docs 4.2.x, bản PDF TCVN 11930:2017) hoặc với code/script trong repo này |
| ⚠️ | Kiến thức nền/tổng quát, **chưa kiểm lại trong phiên soạn tài liệu** — kiểm lại (`--help`, docs) trước khi nói chắc |
| 🧪 | Việc **nhóm cần tự làm/chụp** trước buổi bảo vệ; slide hiện đánh trạng thái TODO/PARTIAL cho các mục này |

> Trước khi trình bày: điền tên + MSSV ở `main.tex` (`\author{...}`), chạy lại demo, chụp evidence E1–E10 (mục 7), rồi **cập nhật cột Status** ở 2 slide bảng TCVN cho khớp thực tế.

## Mục lục

1. [Bản đồ slide](#1-bản-đồ-slide)
2. [Khái niệm nền](#2-khái-niệm-nền)
3. [PBS: kiến trúc & nguyên lý](#3-pbs-kiến-trúc--nguyên-lý)
4. [So sánh: Bareos / script truyền thống / thương mại](#4-so-sánh)
5. [Lab của nhóm: từng file, từng lệnh](#5-lab-của-nhóm)
6. [TCVN 11930:2017 — đối chiếu điều khoản](#6-tcvn-119302017)
7. [Bảng bằng chứng E1–E10 (cách chụp)](#7-bảng-bằng-chứng)
8. [Hạn chế — thật thà](#8-hạn-chế)
9. [Kịch bản demo & phương án dự phòng](#9-kịch-bản-demo)
10. [Ngân hàng câu hỏi xoáy](#10-câu-hỏi-xoáy)
11. [Build slide / figure](#11-build)

---

## 1. Bản đồ slide

Số slide = số hiển thị ở chân trang (trang chia section không đánh số). Tổng cộng 16 slide.

| # | Slide | Ý chính phải nói được |
|---|---|---|
| 1 | Outline | 6 phần: Context → Architecture → So sánh → TCVN → Hạn chế → Lab (lab nằm cuối) |
| 2 | Backup is the last line of defence | RPO/RTO; kịch bản wiper; tại sao tập trung |
| 3 | PBS at a glance | AGPLv3, Rust, content-addressed, incremental, mã hoá, tape/sync/S3 |
| 4 | Architecture (fig1) | vzdump điều phối; QEMU (PBS client tích hợp) → HTTPS :8007 → datastore; dirty bitmap; jobs |
| 5 | Pipeline (fig2) | Chunk → SHA-256 → dedup → zstd/AES → store; ví dụ T1/T2 |
| 6 | Security model | Integrity / Confidentiality / Access control |
| 7 | Bareos vs PBS (fig4) | 4 daemon + catalog vs client–server |
| 8 | How PBS compares | Bảng so sánh dạng câu ngắn, cột PBS tô nền |
| 9 | Backup requirements grow with the level (fig8) | 5 cấp; số điều khoản = 4 + cấp; mốc Cấp 3 |
| 10–11 | How the lab meets TCVN Level 3 | Bảng điều khoản → cấu hình → bằng chứng |
| 12 | Limitations of PBS | 6 hạn chế + giảm thiểu |
| 13 | Lab gaps & roadmap | Thiếu gì so với Level 3 |
| 14 | Lab environment (fig5) | Sơ đồ lab: PVE + PBS + máy điều khiển Ansible + kẻ tấn công mô phỏng; VM 9251 không NIC |
| 15 | What we will mention | Cột trái: CVE-2023-54391. Cột phải: 8 việc sẽ trình bày/demo |
| 16 | References | |

> Đã **bỏ khỏi slide** (nội dung vẫn có trong notes để trả lời câu hỏi): slide *What we deliver*, slide *Datastore layout & GC* (`fig3_datastore_gc`, xem mục 3.3 và 3.6), `fig6_scenario` (6 bước demo), `fig7_resilience` (vì sao backup còn nguyên + 3-2-1). Các PNG vẫn nằm trong `figures/` để chiếu khi cần. Slide không còn dòng phụ đề (subtitle); footer chỉ có tên bài (căn trái), ngày build và số trang.

> Các figure `fig6_scenario` (6 bước demo) và `fig7_resilience` (vì sao backup còn nguyên + 3-2-1) **không còn trong slide** nhưng vẫn nằm trong `figures/` — dùng làm hình minh hoạ khi trả lời câu hỏi (mở file PNG hoặc chiếu thẳng).

Bộ figure: `diagrams/*.drawio` (nguồn sửa được trong draw.io) → `figures/*.png`.

---

## 2. Khái niệm nền

- **RPO** (Recovery Point Objective): mất tối đa bao nhiêu dữ liệu = khoảng thời gian từ bản backup cuối đến sự cố. Trong demo: dòng `post-backup` được ghi **sau** backup nên **biến mất** sau restore → minh hoạ trực quan RPO > 0.
- **RTO** (Recovery Time Objective): bao lâu để chạy lại. Demo: thời gian `qmrestore` + boot + health-check (script chờ tối đa ~2 phút). *Nhóm chưa đo RTO chính thức* — nếu thầy hỏi con số, đừng bịa; đo bằng `time ./restore-from-pbs.sh` 🧪.
- **Bối cảnh thị trường — hypervisor tự vận hành (self-hosted/on-prem) đang tăng** (slide 2): Broadcom hoàn tất mua VMware cuối 2023, chuyển sang **licence dạng subscription** (tính theo core), nhiều tổ chức cân nhắc/di chuyển sang giải pháp mã nguồn mở như **Proxmox VE** (AGPLv3, dùng miễn phí, trả phí chỉ khi cần hỗ trợ). ⚠️ Mức tăng giá và mức core tối thiểu khác nhau giữa các nguồn (phần lớn là blog nhà cung cấp/tư vấn migrate) — **không nêu con số cụ thể** trên slide; nếu bị hỏi, nói "xu hướng được nhiều nguồn ghi nhận, chi tiết giá cần xem thông báo chính thức của Broadcom". Hệ quả cho đề tài: hạ tầng tự vận hành cũng phải **tự lo backup** → PBS là lớp backup đi kèm Proxmox.
- **Lớp quản trị (management layer) của hypervisor cũng bị tấn công** (slide 2): ví dụ ESXiArgs (02/2023) khai thác **CVE-2021-21974** (OpenSLP trên ESXi chưa vá) để mã hoá VM hàng loạt — Rapid7 nhận định cách khôi phục hoàn toàn duy nhất là **backup vận hành** ✅; **CVE-2024-37085** (ESXi tích hợp AD: nhóm "ESX Admins" được cấp quyền admin mặc định không kiểm tra) bị nhóm ransomware (Akira, Black Basta) dùng để mã hoá ✅ (Microsoft 07/2024, Forescout); và **CVE-2023-54391** trên Proxmox VE (mục 5.6). Thông điệp: **chiếm lớp quản trị = chiếm mọi VM**, nên backup phải nằm ngoài tầm với của hypervisor.
- **Backup ≠ snapshot ≠ replication ≠ archive**
  - Snapshot (LVM/ZFS/qcow2): cùng thiết bị lưu trữ → chết theo disk. Không phải backup.
  - Replication: đồng bộ gần real-time → **xoá/mã hoá ở nguồn lan sang bản sao** (ransomware). Không bảo vệ khỏi lỗi logic.
  - Archive: lưu dài hạn dữ liệu ít đổi; khác mục tiêu.
  - Backup: bản sao độc lập, có thời điểm, có retention.
- **Full / Differential / Incremental** (mô hình truyền thống): Full = tất cả; Diff = thay đổi từ Full gần nhất; Incr = thay đổi từ lần backup trước. Restore Incr cần cả chuỗi (Full + n Incr) → chuỗi gãy = mất dữ liệu. PBS tránh vấn đề này: mỗi snapshot **tham chiếu đủ mọi chunk** nên restore độc lập, nhưng chỉ **upload chunk mới**. ✅
- **Crash-consistent vs application-consistent**: crash-consistent = như mất điện đột ngột (DB phải tự recovery khi lên); filesystem-consistent = đã freeze FS (QEMU Guest Agent `fs-freeze`) nên metadata FS sạch; application-consistent = DB đã flush/quiesce qua hook/VSS. Lab của nhóm dừng ở **filesystem-consistent** (xem mục 5.3 và 5.5; slide 15). ✅ (logic của `snapshot` mode + `agent enabled=1` trong `1-setup/tasks/alpine.yml`)
- **3-2-1**: 3 bản sao, 2 loại phương tiện, 1 bản off-site. PBS docs nhắc đúng quy tắc này và đề xuất sync job sang PBS từ xa + tape. ✅ Lab của nhóm **chỉ có 1 PBS** → *chưa* đạt 3-2-1 (nói thẳng).

---

## 3. PBS: kiến trúc & nguyên lý

### 3.1 Tổng quan ✅
- Giải pháp backup **client–server**, nhắm vào Proxmox VE (VM, container) và host Linux. Hỗ trợ dedup, nén, mã hoá có xác thực.
- **Giấy phép AGPL v3**, viết bằng **Rust** (trừ web UI). Không giới hạn nhân tạo về dung lượng/datastore.
- Mọi liên lạc client–server qua **TLS**; dữ liệu có thể **mã hoá phía client** trước khi gửi → server không tin cậy hoàn toàn vẫn dùng được.
- Một lần backup có thể gồm nhiều **archive** (mỗi disk VM là một archive; cấu hình VM là file riêng) → restore từng phần được.
- Phiên bản trong lab: PBS 4 (tài liệu hiện hành là nhánh 4.2.x) và PVE 8 (Debian 12). ⚠️ Chi tiết "PBS 4 dựa trên Debian 13" là kiến thức nền.

### 3.2 Tiến trình & công cụ ⚠️/✅
| Thành phần | Vai trò |
|---|---|
| `proxmox-backup-proxy` | Daemon HTTPS public, cổng **8007** (API + web UI) ✅ (mục Service Daemons trong docs; cổng 8007 là mặc định đã dùng ở slide) |
| `proxmox-backup` | Daemon API nội bộ, chạy quyền cao hơn (xử lý cấu hình/user) ⚠️ |
| `proxmox-backup-client` | CLI backup/restore file (pxar) & image, quản lý key |
| `proxmox-backup-manager` | CLI quản trị: datastore, user, token, ACL, job (Ansible của nhóm dùng công cụ này) ✅ |
| `proxmox-file-restore` | Duyệt/trích file từ backup VM ✅ (có trong danh sách docs) |
| `pxar` | Định dạng archive cho cây file (dùng cho CT/host) |
| `proxmox-tape`, `pmt`, `pmtx` | Tape |

### 3.3 Datastore & snapshot ✅
```
<datastore-root>/
  .chunks/0000 … ffff/     # 65 536 thư mục, tạo sẵn khi khởi tạo datastore
  vm/9251/<time>/          # một snapshot
      index.json.blob      # manifest (danh sách file + digest + crypt-mode...)
      drive-scsi0.img.fidx # fixed index: dãy digest chunk theo thứ tự
      qemu-server.conf.blob# cấu hình VM
      client.log.blob      # log phía client
  ct/<id>/…  host/<id>/…   # kiểu backup khác
```
- **Backup group** = `type/id` (ví dụ `vm/9251`); **snapshot** = group + thời gian; **namespace** = lớp tách biệt logic trong một datastore (dùng để phân quyền/ phân loại). ✅
- Tên file `.fidx` = **fixed index** (chunk cố định, dùng cho image VM); `.didx` = **dynamic index** (chunk biến thiên, dùng cho pxar). `.blob` = file nhỏ không chunk. ✅ (terminology)
- Một chunk nằm ở `.chunks/<4 hex đầu của SHA-256>/<64 hex>`. Ví dụ docs: digest `a342e815…` nằm trong `.chunks/a342/`. ✅

### 3.4 Chunk ✅
- Chunk = dữ liệu (có thể mã hoá) + **CRC-32** ở cuối + **type marker** ở đầu; **định danh = SHA-256 của nội dung**.
- Cùng nội dung ⇒ cùng digest ⇒ **một file duy nhất** ⇒ dedup xuyên snapshot, xuyên VM trong cùng datastore.
- **Fixed-size** (thường **4 MiB**) cho image block: vì FS guest thường cấp phát file liên tục, đổi file chỉ làm đổi block của file đó → các chunk còn lại giữ nguyên digest.
- **Dynamic-size** cho file: không dùng cố định vì file đổi kích thước làm **dịch** mọi byte phía sau → mọi chunk đổi → dedup kém. Thay vào đó PBS tạo archive **pxar** rồi chạy **rolling hash (biến thể Buzhash — cyclic polynomial)** để tìm ranh giới chunk; nếu phần lớn file không đổi thì ranh giới lặp lại → tái dùng chunk.
- Kích thước trung bình chunk động ~4 MiB, biên khoảng avg/4…avg×4 ⚠️ (kiểm lại trong source/docs nếu bị hỏi số cụ thể).
- **Chunk mã hoá**: digest được tính trên *plaintext ghép với khoá* (không phải trên ciphertext) → hai khoá khác nhau cho digest khác nhau (không va chạm), và client chỉ cần mã hoá chunk **thực sự phải upload**. Hệ quả: **không dedup xuyên khoá**; server **không thể xác minh nội dung plaintext** (verify job chỉ kiểm CRC/digest của dữ liệu đã lưu). ✅

### 3.5 Luồng backup (incremental thật sự) ✅/⚠️
1. Client tạo phiên backup (HTTPS, API token). ⚠️ chi tiết: kết nối được nâng lên HTTP/2 với giao thức backup riêng.
2. Nếu group đã có snapshot trước: client **tải danh sách chunk** của snapshot trước.
3. Client đọc dữ liệu nguồn → chia chunk → tính digest. Chunk đã có ⇒ **chỉ gửi digest**; chưa có ⇒ gửi dữ liệu + digest.
4. Client báo **finish**; nếu kết nối đóng trước khi finish, server **xoá snapshot dở** (không bao giờ có snapshot nửa vời).
5. Kết quả: mỗi snapshot "thấy" đủ toàn bộ chunk ⇒ **là bản full về mặt restore** nhưng **incremental về mặt truyền/ lưu**.

Trong PVE (fig2): **dirty bitmap** của QEMU theo dõi block đổi ⇒ chỉ đọc & upload block đổi, **không cần storage snapshot**; consistency lấy từ cơ chế snapshot nội bộ của QEMU. ✅ Lưu ý: bitmap mất khi VM tắt/khởi động lại ⇒ lần backup kế tiếp phải đọc lại toàn disk (nhưng vẫn **không upload lại** chunk trùng nhờ dedup) ⚠️.

### 3.6 Bảo trì: prune, GC, verify, sync ✅
- **Prune**: xoá *snapshot* theo retention (`keep-last/hourly/daily/weekly/monthly/yearly`). **Không giải phóng dung lượng ngay.**
- **Garbage collection** (theo datastore, 2 pha):
  1. **Mark**: đọc mọi index, cập nhật **atime** của các chunk được tham chiếu.
  2. **Sweep**: duyệt mọi chunk, xoá chunk có atime **cũ hơn mốc cutoff** = (backup writer cũ nhất đang chạy, nếu có) hoặc **24 giờ 5 phút trước lúc GC bắt đầu**.
  - *Vì sao 24h05?* Nhiều FS mount `relatime` → atime chỉ cập nhật nếu file được sửa từ lần truy cập trước hoặc lần truy cập cách >24h. Grace period đảm bảo chunk của backup đang chạy/mới tải không bị xoá nhầm. Chunk trong grace period hiện là *Pending removals* trong log GC.
  - *Vì sao không khoá datastore để kiểm tham chiếu khi xoá snapshot?* Sẽ chặn backup mới và quá chậm → dùng GC nền.
- **Verify job**: đọc lại chunk, tính lại SHA-256, so với digest ghi trong index; phát hiện bit-rot/giả mạo. Docs nói rõ: *ransomware đủ tinh vi có thể qua mặt cơ chế này* → chỉ là lớp bổ sung, không đủ một mình.
- **Sync job**: kéo (pull) — và ở bản mới còn **push** — snapshot sang PBS khác; chỉ chuyển delta. Có tuỳ chọn **không xoá snapshot đã biến mất ở nguồn** (kẻ chiếm nguồn không xoá được bản off-site).
- **Tape**: LTO, media pool, hỗ trợ WORM tape, mã hoá khoá riêng cho tape.
- **S3 backend**: datastore trên object store tương thích S3 (có phí request/egress; PBS không tự tạo bucket/ACL). Bản đầu xuất hiện ở dạng *technology preview* ⚠️ — kiểm trạng thái hiện hành trước khi nhắc.
- **Notifications**, **maintenance mode** (read-only/offline cho datastore) cũng có trong docs. ✅

### 3.7 Bảo mật ✅
- **Xác thực**: realm PAM, PBS built-in, LDAP, Active Directory (OpenID ⚠️); **2FA** (TOTP, WebAuthn, recovery keys…) cho tài khoản người dùng; **API token** cho tự động hoá (token *không* qua 2FA).
- **Phân quyền**: ACL = (path, user/token, role). Path dạng `/datastore/<store>[/<namespace>]`.
  - Privilege chính: `Datastore.Audit`, `Datastore.Backup`, `Datastore.Read`, `Datastore.Verify`, `Datastore.Modify`, `Datastore.Prune`…
  - **`Datastore.Backup`**: tạo snapshot mới, kèm quyền Read/Verify — **chỉ trên backup group do chính user/token đó sở hữu**. Docs: *"allows only to create, but not to delete or alter existing backups"*.
  - **`Datastore.Prune`**: xoá snapshot nhưng cũng đòi hỏi ownership.
  - Role: `DatastoreBackup` = "backup và restore **bản của mình**"; `DatastorePowerUser` = backup + restore + prune bản của mình.
  - Best practice (docs): mỗi host/cluster **một token riêng**, quyền tối thiểu trên **namespace hẹp**; **prune chạy trên PBS** bằng prune job chứ không cấp quyền xoá cho client.
- **TLS**: client pin **fingerprint SHA-256** của certificate PBS (Ansible của nhóm đọc fingerprint qua SSH rồi truyền vào `pvesm add pbs --fingerprint`).
- **Mã hoá phía client**: **AES-256-GCM**; key tạo bằng `proxmox-backup-client key create` (mặc định bảo vệ bằng password). Có thể thêm **master key RSA**: public key lưu cùng mỗi backup (file `rsa-encrypted.key`), private key giữ **offline** để khôi phục khi mất key. Docs cảnh báo: mất key = mất dữ liệu; **đừng để key trên chính hệ thống được backup**.
- **Section "Ransomware Protection & Recovery" của docs** (nên đọc trước buổi bảo vệ): built-in protection ("không ghi đè block đã có ⇒ host PVE bị chiếm không thể sửa/hỏng backup cũ"), 3-2-1, quyền tối thiểu, ransomware detection (verify job + restore thử định kỳ **sang VM mới**, đừng ghi đè VM đang chạy).

> ⚠️ **Điểm tinh tế khi bị hỏi "kẻ có root trên PVE làm được gì với PBS?"** — xem Q-S1 … Q-S4 ở mục 10.

---

## 4. So sánh

### 4.1 Bareos (đối chiếu tiêu biểu cho "giải pháp truyền thống mã nguồn mở")
- **Kiến trúc** ✅: *Director* (lên lịch, điều phối, cổng **9101**), *File Daemon* (agent trên client, **9102**), *Storage Daemon* (ghi lên volume disk/tape, **9103**), *Catalog* (PostgreSQL: index file, job, volume), giao diện *bconsole* và *WebUI*. Một job save/restore cần Director + FD + SD + DB đều chạy.
- **Luồng dữ liệu** ✅: Director ra lệnh cho FD (control), FD gửi **dữ liệu trực tiếp tới SD** (không đi qua Director), Director ghi metadata vào Catalog.
- **Khái niệm** ⚠️: Job, JobDefs, FileSet, Schedule, Pool, Volume, Storage, Client; level Full/Differential/Incremental; Always Incremental + Virtual Full; mã hoá TLS (có TLS-PSK); plugin (VMware, DB…); fork của Bacula (≈2010), AGPLv3.
- **Dedup** ✅/⚠️: lõi Bareos dựa trên file-level + chuỗi Full/Diff/Incr; gói `bareos-storage-dedupable` (định dạng volume thân thiện dedup) xuất hiện ở Bareos 25 nhưng *chưa kiểm chi tiết* → nếu thầy hỏi, nói "đang ở giai đoạn mới, không phải điểm mạnh cốt lõi".
- **Khi nào chọn Bareos thay PBS?** Hạ tầng hỗn hợp (nhiều OS, nhiều loại DB/ứng dụng cần plugin), cần tape library lâu đời, không dùng Proxmox.
- **Vì sao nhóm chọn PBS (một trong 2 lựa chọn của đề)?** Lab dùng Proxmox VE; PBS tích hợp sẵn (vzdump/UI), ít thành phần (2 vs 4+DB), dedup chunk-level, restore độc lập từng snapshot, chi phí vận hành thấp. Đổi lại: kém linh hoạt ngoài hệ sinh thái Proxmox/Linux.

### 4.2 "Truyền thống" (script)
`rsync`/`tar` + cron, LVM snapshot, `vzdump` ra thư mục/NFS (file `.vma.zst` full mỗi lần, không dedup, không index, không verify, không kiểm soát truy cập chi tiết). Ưu: đơn giản. Nhược: không catalog, không dedup, retention thủ công, khó chứng minh với kiểm toán.

### 4.3 Thương mại (Veeam-class, Commvault, Acronis…)
Ưu: phủ rộng (VMware/Hyper-V/M365/DB agent), application-aware processing, **immutable repository** (hardened Linux repo/object lock), **tự động kiểm thử restore**, hỗ trợ vendor, báo cáo tuân thủ. Nhược: licence theo workload/dung lượng, đóng nguồn. ⚠️ (tên tính năng cụ thể theo từng hãng — chỉ nêu ở mức chung).

### 4.4 Bảng so sánh (slide 8) — cách bảo vệ từng hàng
| Hàng | Lý lẽ |
|---|---|
| Setup: PBS "2 phần" | client (tích hợp sẵn trong PVE: QEMU upload dữ liệu VM, `vzdump` điều phối) + server; không có catalog DB riêng, metadata nằm trong index/manifest. Bareos cần Director + File + Storage daemon + PostgreSQL |
| Disk space: "mỗi chunk lưu một lần" | dedup chunk-level theo SHA-256, xuyên snapshot; Bareos dựa trên chuỗi Full + Incremental ở mức file |
| Restore: "mỗi snapshot tự restore được" | mỗi snapshot có index đầy đủ; Bareos dựng lại từ Full + các Incremental (catalog tự chọn volume, nhưng vẫn phụ thuộc chuỗi) |
| Works with: Bareos "nhiều hệ thống qua plugin" | đây là chỗ Bareos/thương mại **thắng** PBS — nói thẳng |
| Ransomware: PBS "token create-only, sync off-site" | không phải WORM thật; protected snapshot chặn xoá thủ công nhưng admin PBS vẫn xoá được (mục 8.1). Thương mại có hardened repo/object lock |
| Cost | PBS AGPLv3 miễn phí, subscription tuỳ chọn; Bareos lõi miễn phí + subscription; thương mại theo licence |


---

## 5. Lab của nhóm

### 5.1 Topology ✅ (từ `1-setup/`, `documentation.md`)
- **PVE 8** `192.168.15.174`, **PBS 4** `192.168.15.175` — cài **tay từ ISO** (Ansible không cài OS).
- Máy điều khiển chạy Ansible bằng `uvx --from ansible-core ansible-playbook -i inventory.ini site.yml -k` (SSH root, hỏi password).
- VM `9251 lab-ip-alpine`: Alpine cloud image, 512 MB, 1 core, disk `qcow2` trên storage `lab-ip-disks` (dir), `agent enabled=1`, serial console. **Sau lần boot đầu playbook gỡ NIC + ổ cloud-init**, VM chỉ truy cập qua **QEMU Guest Agent** và serial (`qm terminal 9251`, `root/labalpine`).
- *Vì sao cô lập VM?* Đề yêu cầu mọi kịch bản tấn công trong môi trường **lab cô lập**; gỡ NIC đảm bảo VM mục tiêu không chạm mạng nào.

### 5.2 Playbook — từng bước & lý do
`site.yml` chạy 2 playbook theo thứ tự:

**`00-setup-pbs.yml` (host `pbs`)**
1. Liệt kê datastore (`proxmox-backup-manager datastore list --output-format json`); **assert** không có datastore trùng tên khác đường dẫn (tránh cấp quyền nhầm).
2. Tạo thư mục `/var/lib/lab-ip/datastore` và `datastore create lab-ip …` (khởi tạo chunk store — tạo 65 536 thư mục).
3. Tạo user `lab-ip@pbs` (realm **pbs**, không phải PAM → không có shell).
4. Sinh API token `lab-ip@pbs!pve`; secret chỉ hiện **một lần** → ghi tạm `/root/.lab-ip-pve.token` (mode 0600) để playbook 01 dùng.
5. ACL: `acl update /datastore/lab-ip DatastoreBackup --auth-id <user>` cho **cả user lẫn token** (token là principal riêng, phải có ACL riêng).
- `rotate_token=true` mới thu hồi & cấp lại token (tránh vô tình đổi secret).

**`01-setup-pve.yml` + `tasks/pbs-storage.yml` + `tasks/alpine.yml` (host `pve`)**
1. Assert OS = Debian **bookworm** (PVE 8).
2. Tắt repo *enterprise*, bật *no-subscription*; đặt múi giờ `Asia/Ho_Chi_Minh` (liên quan log/ thời gian — điều khoản nhật ký 7.2.2.3).
3. Tạo thư mục lab (0700), đăng ký storage `lab-ip-disks`.
4. `pbs-storage.yml`: đọc **fingerprint** chứng chỉ PBS (`openssl x509 … -fingerprint`), đọc secret token, chạy `pvesm add pbs lab-pbs --server … --datastore lab-ip --username lab-ip@pbs!pve --fingerprint … --password` với **secret qua stdin** (`no_log`), rồi **xác minh** storage `active`, và **xoá file secret** trên PBS. → không copy-paste secret, không để secret lại trên đĩa.
5. `alpine.yml`: tải image, `qm create 9251 …`, cloud-init `files/guest.yml` cài `sqlite`, `qemu-guest-agent`, dựng dịch vụ HTTP :8080, seed dữ liệu; kiểm tra; **gỡ net0/ipconfig0/cicustom/ide2**; khởi động lại; kiểm qua guest agent.
- **Idempotent**: chạy lại → `changed=0` (mọi bước đều có điều kiện kiểm tra trước).

> *Vì sao Ansible mà không docker-compose?* Đề cho phép docker-compose **hoặc** Ansible. PVE/PBS là hệ điều hành/hypervisor cần KVM và đĩa thật, không phải dịch vụ container hoá hợp lý; Ansible cấu hình được host đã cài sẵn và lưu được toàn bộ cấu hình trong Git.

### 5.3 Ứng dụng mẫu trong VM (cho phần "CSDL") ✅ (`files/guest.yml`)
SQLite `/var/lib/lab-ip/app.db` có 3 bảng: `orders` (bảng điều khiển), `catalog`, `customers`. Công cụ `lab-ip-app`:
| Lệnh | Việc làm |
|---|---|
| `init` | tạo bảng + seed (có dòng `pre-backup` trong `orders`) |
| `checkpoint` | xoá `post-backup`, `.backup` ra `checkpoint.db` (bản sao logic) |
| `post-backup` | chèn dòng `post-backup` (mô phỏng giao dịch **sau** backup) |
| `inspect` | in Alpine release, `sha256sum app.conf`, các dòng `orders`, `PRAGMA integrity_check`, gọi `/cgi-bin/health` |
| `restore-db` | kiểm DB, rồi `.restore` từ `checkpoint.db` và kiểm lại (đường phục hồi **mức DB**, độc lập với PBS) |

`health` trả `LAB_IP_HTTP_OK` khi `orders.pre-backup = 'Alpine'`. Đây là chỗ "khôi phục thử CSDL" trong đề: **sau restore VM**, chạy `inspect` ⇒ `integrity_check = ok`, có `pre-backup`, **không** có `post-backup`.

### 5.4 Kịch bản tấn công `2-scripts/simulated-rans.sh` ✅
- Chặn an toàn: **bắt buộc `--confirm`**, phải là **root** trên node có `/etc/pve`, có `qm`.
- (1) `qm stop` mọi VM; (2) với mỗi disk (bỏ CD-ROM) lấy đường dẫn bằng `pvesm path` rồi `dd if=/dev/zero … bs=1M count=2 conv=notrunc` → **ghi 0 vào 2 MiB đầu** (header QCOW2 + bảng L1/refcount thường nằm gần đầu file ⇒ image không còn mở được); (3) chèn banner vào `/root/.bashrc` và `/etc/profile.d/zzz-lab-ip-pwned.sh`; (4) `README_RESTORE_YOUR_FILES.txt`.
- **Đây là wiper chứ không phải ransomware thật**: không mã hoá, không giữ khoá giải mã; liên hệ giả `evil@attacker.example`.
- *Vì sao chỉ 2 MiB?* Nhanh, xác định, đủ làm VM không boot, không cần ghi cả disk.
- Nó **không đụng PBS** — và với quyền của token `DatastoreBackup` thì **không thể** đụng tới snapshot cũ (xem Q-S1).

### 5.5 Khôi phục `3-reference/restore-from-pbs.sh` ✅
1. `pvesm list lab-pbs --vmid 9251 --content backup | sort | tail -1` → **snapshot mới nhất** (sắp theo tên có timestamp).
2. Nếu VM đang chạy → `qm stop`.
3. `qmrestore <volid> 9251 --storage lab-ip-disks --force 1` → ghi đè VM đã bị wipe.
4. Dọn host: xoá banner khỏi `.bashrc` (**theo marker**), xoá `/etc/profile.d/zzz-lab-ip-pwned.sh` và ransom note.
5. `qm start`, rồi lặp tối đa 60 lần × 2 s gọi `qm guest exec … lab-ip-app inspect` đến khi thấy `LAB_IP_HTTP_OK`.

**Lỗi đã biết trong repo (nói thẳng nếu được hỏi)** — theo `documentation.md`:
- `restore-from-pbs.sh` xoá banner theo marker `# >>> lab-ip-demo attacker banner >>>`, nhưng `simulated-rans.sh` **không ghi marker** ⇒ banner **còn lại** trong `/root/.bashrc` sau restore (xoá tay hoặc sửa 1 trong 2 script).
- `3-reference/backup-to-pbs.sh` gọi `/var/lib/lab-ip/lab.sh` (do script cũ `01-setup-pve.sh` tạo) → dùng `vzdump 9251 --storage lab-pbs --mode snapshot` trực tiếp.
- Header/thông báo trong `3-reference/*.sh` còn tên script cũ (`02-backup-to-pbs.sh`, `04-restore-from-pbs.sh`) — cosmetic.
- Script chọn "snapshot **mới nhất**", chưa xác minh "last known good" (xem hạn chế *poisoned restore points*).

### 5.6 CVE-2023-54391 — điểm xâm nhập (slide 15, cột trái)

**Nguồn đã đối chiếu** ✅: advisory chính thức của Proxmox **PSA-2026-00043-1** (đăng 2026-09-01 trong thread *Proxmox Virtual Environment – Security Advisories*), bản ghi **NVD** của CVE, và trang VulnCheck. *Chưa* đọc hết thread diễn đàn "Proxmox VE 7 is vulnerable to some type of 0day/RCE non auth" (trang 6) — các nội dung từ thread đó dưới đây chỉ ở mức tóm tắt từ kết quả tìm kiếm ⚠️.

| Mục | Nội dung |
|---|---|
| Bản chất | **Authentication bypass** (CWE-304: thiếu bước xác thực quan trọng) ở API đăng nhập `POST /api2/json/access/ticket` |
| Cơ chế | Tham số `tfa-challenge` bình thường chứa *ticket TFA đã ký* khi user có 2FA. Ở bản lỗi, tham số này **không được kiểm tra** với user *không cấu hình 2FA*, và **sự có mặt** của nó làm **bỏ qua hoàn toàn bước kiểm tra mật khẩu** ⇒ gửi giá trị bất kỳ là đăng nhập được |
| Hậu quả | Đăng nhập thành **bất kỳ user đang bật nào không có 2FA**, kể cả **`root@pam`** ⇒ toàn quyền web UI/API, mở **node Shell**, chạy lệnh trên host, dừng/xoá VM — đúng quyền mà `simulated-rans.sh` cần |
| Điều kiện | Truy cập được **cổng API 8006** (trực tiếp hoặc qua reverse proxy). Không cần tài khoản, không cần tương tác người dùng |
| Phiên bản ảnh hưởng | `libpve-access-control` ≥ 7.0-7 và < 8.0.4 ≈ **PVE 7.0 → 7.4** (EOL từ 07/2024) và **PVE 8.0 bản đầu** (EOL). Kiểm tra bằng **phiên bản gói**, không phải phiên bản PVE: `dpkg-query -W -f '${Version}\n' libpve-access-control` hoặc `pveversion -v` |
| Bản vá | **8.0.4, phát hành 2023-07-20**, nhưng chỉ là *tác dụng phụ* của một đợt refactor cấu hình TFA, **không** phải bản vá bảo mật; lỗi chưa ai biết nên **không backport** cho nhánh 7 |
| Điểm số | NVD ghi **CVSS 3.1 = 9.8** (AV:N/AC:L/PR:N/UI:N/C:H/I:H/A:H) và **CVSS 4.0 = 9.3**, **do VulnCheck chấm (nguồn phụ)**; bản ghi NVD đang ở trạng thái *Deferred* (NIST chưa tự chấm) |
| Công bố | CVE được gán năm 2023 nhưng công bố **2026-09-01** (NVD) cùng ngày advisory. Proxmox nói biết lỗi qua "nhiều báo cáo độc lập trong 2 ngày", kèm **khai thác ngoài thực tế**; có nhà nghiên cứu độc lập báo cáo (cả "various LLMs" theo advisory) |
| Giảm thiểu | (1) **nâng cấp** lên bản PVE được hỗ trợ — cách duy nhất bền vững; (2) user có **bất kỳ 2FA** thì **không bị ảnh hưởng**; (3) không để 8006 ra Internet / giới hạn mạng quản trị; (4) tạm thời: vá `AccessControl.pm` bằng lệnh `sed` trong advisory (thêm `verify_ticket($tfa_challenge, 0, $username)`), phải `grep` ra **3** dòng rồi `systemctl reload-or-restart pvedaemon pveproxy` |

**Về chữ "ransomware deployment" trong đề bài của nhóm:** CVE **không** chứa ransomware; nó chỉ cho **vào được hệ thống với quyền root**. Việc triển khai ransomware là hành động **sau khai thác** của kẻ tấn công. Advisory chính thức **không** nói về ransomware; các bài trên diễn đàn mô tả host PVE 7 bị ransomware, một số kể phải dựng lại node từ backup, nhưng **Proxmox chưa xác nhận liên hệ nhân quả** với CVE này và có người nghi vector khác (SSH) ⚠️. Khi trả lời nên nói: *"CVE cho phép root từ xa không cần mật khẩu; ransomware/wiper là bước tiếp theo — và đó là thứ backup phải chịu được."*

**Liên hệ với demo — nói cho chính xác (hay bị hỏi):**
- Lab **không khai thác** CVE: PVE 8 hiện hành **không bị ảnh hưởng** (advisory: *"No supported Proxmox VE release is affected"*). Chúng ta mô phỏng **từ điểm sau khai thác**: kẻ tấn công đã có root shell trên node ⇒ chạy `simulated-rans.sh --confirm`.
- Chưa kiểm tra phiên bản gói thật của PVE trong lab: 🧪 chạy `dpkg-query -W -f '${Version}\n' libpve-access-control` và chụp (chứng minh ≥ 8.0.4) — rất đáng làm, 1 lệnh.
- Nếu muốn **thêm bằng chứng phòng thủ** (TCVN 7.2.2.1/7.2.2.2): bật **2FA** cho `root@pam` và giới hạn 8006 bằng firewall PVE — vừa chặn CVE này (user có 2FA không bị ảnh hưởng) vừa là điều khoản "xác thực"/"giới hạn địa chỉ quản trị".
- **Đạo đức/pháp lý:** không chạy exploit thật, càng không nhắm host ngoài lab; mọi thứ chỉ trong lab cô lập đúng như đề.
- Ý nghĩa cho PBS: PVE bị chiếm **không** làm PBS mất dữ liệu cũ (token `DatastoreBackup`, chunk không bị ghi đè) — **nhưng** kẻ có root PVE lấy được token, key mã hoá lưu trên PVE, và có thể tạo backup rác (mục 8.3). Bài học thiết kế: **tách credential PVE ≠ PBS, bản off-site, restore thử định kỳ**.

---

## 6. TCVN 11930:2017

### 6.1 Văn bản ✅
- **TCVN 11930:2017** — *Công nghệ thông tin – Các kỹ thuật an toàn – Yêu cầu cơ bản về an toàn hệ thống thông tin theo cấp độ* (Information technology – Security techniques – Basic requirements for securing information system according to security levels). Xuất bản lần 1, Hà Nội 2017.
- Cấu trúc (đã đối chiếu với PDF): **Điều 5, 6, 7, 8, 9 = Cấp độ 1, 2, 3, 4, 5.** Trong mỗi điều: **x.1 = Yêu cầu quản lý**, **x.2 = Yêu cầu kỹ thuật**. ⇒ *số điều = 4 + cấp độ* (Cấp 3 → 7.x). Do đó "5.2.4.1" là Cấp 1, **không** phải "mục 5.1.4" (thường nhầm).
- Nhóm yêu cầu kỹ thuật (x.2): x.2.1 An toàn mạng; x.2.2 An toàn máy chủ; x.2.3 An toàn ứng dụng; x.2.4 **An toàn dữ liệu**. Yêu cầu quản lý (x.1): x.1.1 Chính sách; x.1.2 Tổ chức; x.1.3 Nhân sự; x.1.4 Thiết kế/xây dựng; x.1.5 **Quản lý vận hành** (trong đó x.1.5.3 *Quản lý an toàn dữ liệu*).
- Bối cảnh pháp lý ⚠️ (kiến thức nền, kiểm lại nếu trích dẫn): hệ thống thông tin được phân **5 cấp độ** theo Luật An toàn thông tin mạng 2015 và **Nghị định 85/2016/NĐ-CP**; TCVN 11930:2017 là bộ **yêu cầu cơ bản** tương ứng từng cấp. Mức độ ảnh hưởng tăng dần từ cấp 1 (quyền lợi hợp pháp cá nhân/tổ chức) đến cấp 5 (quốc phòng, an ninh quốc gia).

### 6.2 Yêu cầu sao lưu tăng dần theo cấp ✅ (trích từ PDF)

| Cấp | Điều khoản | Nội dung (nguyên văn rút gọn) |
|---|---|---|
| 1 | 5.1.5.3 / 5.2.4.1 | Có phương án sao lưu dự phòng thông tin, dữ liệu, cấu hình hệ thống. / Thực hiện sao lưu dự phòng các thông tin, dữ liệu quan trọng trên hệ thống. |
| 2 | 6.1.5.3 / 6.2.4.1 / 6.2.4.2 | Chính sách, quy trình dự phòng và khôi phục dữ liệu; định kỳ/khi đổi cấu hình thực hiện sao lưu: **tập tin cấu hình hệ thống, bản dự phòng hệ điều hành máy chủ, cơ sở dữ liệu; dữ liệu, thông tin nghiệp vụ**. / 6.2.4.1: lưu trữ **có mã hoá** dữ liệu không công khai. |
| 3 | 7.2.4.3 a–c | a) sao lưu cấu hình, OS máy chủ, CSDL, dữ liệu nghiệp vụ; b) **phân loại và quản lý dữ liệu theo nhóm thông tin được gán nhãn**; c) **hệ thống/phương tiện lưu trữ độc lập** để sao lưu. |
| 4 | 8.2.4.3 a–d | như cấp 3 + d) phương án sao lưu **có tính sẵn sàng cao, cho phép khôi phục dữ liệu "nóng"** khi một thành phần sự cố. |
| 5 | 9.2.4.3 a–e | như cấp 4 + đ) **lưu trữ dự phòng ở vị trí địa lý khác nhau**, môi trường bảo quản/quản lý giống hệ thống chính; e) **≥ 2 kết nối mạng** giữa hệ thống sao lưu chính và phụ. |

Các điều khoản "láng giềng" dùng trong bảng đối chiếu của nhóm (Cấp 3) ✅:
- **7.2.4.1 Nguyên vẹn dữ liệu**: lưu dữ liệu quan trọng **cùng mã kiểm tra tính nguyên vẹn**. (Cấp 4: 8.2.4.1 thêm *giám sát, cảnh báo khi dữ liệu đổi* và *khôi phục tính nguyên vẹn*.)
- **7.2.4.2 Bảo mật dữ liệu**: a) lưu trữ có mã hoá; b) dùng **phương pháp mã hoá mạnh** (chưa bị tổ chức quốc tế công bố điểm yếu). (Cấp 4+: quản lý/bảo vệ khoá, phân vùng lưu trữ mã hoá + phân quyền.)
- **7.2.2.1 Xác thực**, **7.2.2.2 Kiểm soát truy cập** (kết nối an toàn khi quản trị từ xa; timeout phiên; đổi cổng quản trị mặc định; giới hạn địa chỉ mạng quản trị; đổi/vô hiệu tài khoản mặc định; chính sách mật khẩu; khoá sau nhiều lần sai).
- **7.2.2.3 Nhật ký hệ thống**: ghi thông tin kết nối, đăng nhập, lỗi, thay đổi cấu hình; **đồng bộ thời gian**; đủ dung lượng; **lưu tập trung**; **lưu tối thiểu 03 tháng**.
- **7.2.1.1 b** (thiết kế hệ thống): nêu rõ **"Có phương án quản lý sao lưu dự phòng tập trung"** ← khớp 100% với tên đề tài "Sao lưu tập trung".
- **7.1.5.3 Quản lý an toàn dữ liệu** (chính sách/quy trình): a) xây dựng & thực thi chính sách, quy trình dự phòng và khôi phục; b) định kỳ hoặc khi đổi cấu hình thực hiện sao lưu. (Cấp 4–5 thêm: phương pháp mã hoá, quản lý khoá, tần suất/phương tiện/thời gian/nơi lưu, đồng bộ hệ thống chính–phụ.)
- **7.1.5.8 Quản lý sự cố**: … h) **định kỳ tổ chức diễn tập** phương án xử lý sự cố ← demo wiper→restore là một buổi diễn tập.
- **7.2.2.6 b**: sao lưu dữ liệu/OS **trước khi xoá** máy chủ khi chuyển giao (phụ).

### 6.3 Vì sao chọn "Cấp 3" làm mốc?
Đề không nêu cấp; hệ thống kiểu "máy chủ + CSDL nghiệp vụ" của doanh nghiệp/cơ quan vừa thường nằm ở cấp 2–3. Cấp 3 là mức đầu tiên đòi **lưu trữ độc lập + gán nhãn dữ liệu** — đúng chỗ PBS (server tách biệt, group/namespace) chứng minh được giá trị. Các điều khoản cấp 4–5 được liệt kê ở dòng "L4/L5" như **khoảng cách** (HA/hot restore, off-site, ≥2 kết nối). *Nếu thầy muốn cấp khác, bảng đổi tiền tố điều khoản (vd. cấp 2 → 6.x) và bỏ bớt dòng.*

### 6.4 Bảng đối chiếu & trạng thái thật (khớp slide 10–11)

| ID | Điều khoản | Cấu hình (repo/lab) | Trạng thái hiện tại | Việc cần làm để thành DONE |
|---|---|---|---|---|
| E1 | 7.2.4.3 a | `vzdump 9251 --storage lab-pbs --mode snapshot` (cả VM = OS + cấu hình + SQLite) | DONE | — |
| E2 | 7.2.4.3 c | PBS máy riêng `.175`, datastore `lab-ip`, storage `lab-pbs` (type pbs) | DONE | — |
| E3 | 7.2.4.3 b | group `vm/9251` đã có; chưa có **notes/namespace/nhãn** | PARTIAL | 🧪 tạo namespace (vd. `prod`), ghi comment/ nhãn phân loại (vd. "CSDL nghiệp vụ – quan trọng") |
| E4 | 7.2.4.1 | SHA-256 sẵn có; chưa có **verify job** | PARTIAL | 🧪 thêm verify job + chạy 1 lần chụp log |
| E5 | 7.2.4.2 | TLS đã có; **mã hoá client-side chưa bật** | TODO | 🧪 `pvesm set lab-pbs --encryption-key autogen` ⚠️ (kiểm `--help`), backup lại, chụp cột *Encrypted* |
| E6 | 7.2.2.1–2 | user+token riêng, ACL 1 path, HTTPS :8007; **chưa 2FA**, vẫn dùng `root@pam` quản trị | PARTIAL | 🧪 bật TOTP cho admin; tạo admin riêng thay vì `root@pam`; (tuỳ chọn) giới hạn IP |
| E7 | 7.2.2.3 | task log + journal; múi giờ do playbook đặt; **chưa chứng minh lưu ≥ 3 tháng/ lưu tập trung** | PARTIAL | 🧪 bật journald persistent, nêu chính sách lưu 3 tháng, (tuỳ chọn) chuyển syslog tập trung |
| E8 | 7.2.1.1 b | 1 datastore phục vụ mọi node PVE | DONE | — |
| E9 | 7.1.5.3 a–b | demo chạy `vzdump` tay; **chưa có lịch + prune** | TODO | 🧪 tạo backup job (Datacenter → Backup) + prune job trên PBS; thêm vào Ansible |
| E10 | 7.1.5.8 h | buổi diễn tập wiper → restore | DONE | giữ log chạy restore |
| — | 8.2.4.3 d / 9.2.4.3 đ–e | chưa làm | L4/L5 | PBS thứ 2 + sync job (≠ cùng site), tape/S3, live-restore |

**Quy tắc trả lời**: "DONE" chỉ khi có *evidence* kèm theo. Nếu chưa chụp, nói "đã cấu hình, đang thu thập bằng chứng" — đừng nói đã đạt.

---

## 7. Bảng bằng chứng

Đặt ảnh/log vào `4-slides/evidence/` (thư mục này chưa có — tạo khi chụp). Quy ước tên `E<nn>-<mô-tả>.png|txt`. Với mỗi ảnh: **đóng khung vùng cần xem, ghi giờ** (đồng hồ hệ thống) để chứng minh thời điểm.

| ID | Chụp gì | Lệnh / màn hình |
|---|---|---|
| E1 | Snapshot VM 9251 trên PBS | PBS UI → Datastore `lab-ip` → **Content**; PVE: `pvesm list lab-pbs --vmid 9251 --content backup` |
| E2 | Storage PBS active | PVE: `pvesm status` (thấy `lab-pbs  pbs  active`) |
| E3 | Phân loại/nhãn | PBS UI: Content → group/ snapshot → **Comment**, namespace |
| E4 | Verify OK | PBS UI → Datastore → **Verify Jobs** → Run now → *Tasks* log kết thúc `OK` (CLI: `proxmox-backup-manager verify-job --help` để lấy cú pháp ⚠️) |
| E5 | Mã hoá | PBS UI Content: cột **Encrypted** = Encrypted; (tuỳ chọn) manifest `crypt-mode` |
| E6 | ACL tối thiểu | PBS: `proxmox-backup-manager acl list` và `proxmox-backup-manager user list-tokens lab-ip@pbs` |
| E7 | Log & thời gian | PBS UI → **Administration → Tasks**; PBS: `timedatectl`, `journalctl -u proxmox-backup-proxy -n 50` |
| E8 | Quản lý tập trung | PBS **Dashboard** (nhiều node/ datastore) |
| E9 | Lịch backup + retention | PVE **Datacenter → Backup**; PBS **Prune Jobs** (`proxmox-backup-manager prune-job --help` ⚠️) |
| E10 | Diễn tập | Terminal ghi lại `./2-scripts/simulated-rans.sh --confirm` và `./3-reference/restore-from-pbs.sh` (dùng `script -q E10.log`) |

Bằng chứng bổ sung nên có cho phần demo: (a) ảnh VM không boot sau tấn công + banner; (b) `lab-ip-app inspect` trước & sau (diff); (c) ảnh PBS vẫn còn nguyên snapshot sau tấn công; (d) `dpkg-query -W -f '${Version}\n' libpve-access-control` trên PVE (≥ 8.0.4 ⇒ không dính CVE-2023-54391).

---

## 8. Hạn chế

### 8.1 Hạn chế của phần mềm (PBS)
1. **Không có immutability thật** trên datastore đĩa: bảo vệ dựa vào ACL + thiết kế "không ghi đè chunk". Admin PBS / root trên máy PBS xoá được tất cả (kể cả `rm -rf` datastore). *Protected snapshot* ✅ (`proxmox-backup-client snapshot protected update <snapshot> true`) chặn prune **và** xoá thủ công, nhưng người có đủ quyền vẫn bật/tắt lại được cờ này ⚠️ (kiểm quyền cần thiết) — nên không phải immutability thật. Giảm thiểu: sync **pull** sang PBS khác do tài khoản khác quản lý (không xoá bản biến mất), tape (có **WORM tape**), S3 object lock ⚠️, tách credential.
2. **Đặc thù hệ sinh thái**: mạnh nhất với PVE VM/CT và host Linux; Windows/ứng dụng khác cần cách riêng; không có agent native cho VMware/Hyper-V/SaaS.
3. **Không application-aware** mặc định: chỉ FS-consistent nhờ Guest Agent; DB bận cần hook/dump.
4. **Quản lý khoá là trách nhiệm người dùng**: mất khoá = mất dữ liệu; không dedup xuyên khoá; server không xác minh được plaintext.
5. **Hiệu năng restore**: nhiều chunk nhỏ ⇒ I/O ngẫu nhiên; datastore trên HDD chậm; docs khuyến nghị SSD/ZFS (đặc biệt cho GC/verify).
6. **Giải phóng dung lượng chậm**: prune không trả đĩa; phải GC và còn grace 24h05.
7. **Single point**: một PBS = một điểm lỗi nếu không có bản sao/sync.
8. **Tải CPU/I/O của verify/GC** trên datastore lớn.

### 8.2 Hạn chế của lab/ demo
- Chỉ 1 PBS, không off-site, không tape → chưa 3-2-1; chưa đạt cấp 4–5.
- Chưa bật mã hoá client-side, chưa có lịch backup/prune/verify/GC ⇒ nhiều mục TCVN còn PARTIAL/TODO.
- Dữ liệu demo rất nhỏ (Alpine + SQLite) ⇒ **không phản ánh hiệu năng, tỷ lệ dedup, RTO thật**. Chưa benchmark (có thể dùng `proxmox-backup-client benchmark` để lấy tốc độ TLS/SHA-256/nén/AES ✅ — docs có mục Benchmarking).
- Chưa có DB thật (MySQL/PostgreSQL) → chỉ chứng minh FS-consistent cho SQLite.
- Wiper là mô phỏng: không phải ransomware mã hoá, không thử kịch bản kẻ tấn công có credential PBS.
- Các lỗi nhỏ trong script (mục 5.5).
- Mọi kịch bản tấn công chạy trong lab cô lập; script có cơ chế `--confirm` và kiểm `/etc/pve`.

### 8.3 Các điểm tấn công thực tế cần biết (rất hay bị hỏi xoáy)
- **Kẻ có root trên PVE** thấy được token (PVE lưu secret trong `/etc/pve/priv/storage/<id>.pw` ⚠️) ⇒ dùng token đó để: (a) **tạo** backup mới (kể cả rác); (b) **đọc/restore bản do token đó sở hữu** (vì `Datastore.Backup` kèm Read/Verify trên group của chính nó) ⇒ **rủi ro lộ dữ liệu** nếu không mã hoá; (c) **không** xoá/sửa snapshot cũ. Nếu bật mã hoá client-side nhưng **key lưu trên PVE** (`/etc/pve/priv/storage/<id>.enc` ⚠️) thì root PVE cũng lấy được key ⇒ mã hoá chỉ bảo vệ khỏi người **chỉ có quyền truy cập PBS**, không bảo vệ khỏi kẻ chiếm PVE. Cần key offline/master key và quản trị tách.
- **Retention flooding**: tạo nhiều snapshot rác để prune (keep-last N) đẩy bản tốt ra khỏi retention → dùng retention theo ngày/tuần/tháng (không chỉ keep-last), *protected snapshots*, giới hạn tần suất, cảnh báo bất thường, bản off-site không prune theo nguồn.
- **Poisoned latest**: backup chạy *sau* khi bị wipe sẽ lưu VM hỏng; script "lấy bản mới nhất" sẽ khôi phục VM hỏng ⇒ quy trình thật phải chọn **last known good**, và restore thử sang VMID mới trước.

---

## 9. Kịch bản demo

Thời lượng gợi ý: demo 6–8 phút (đã chuẩn bị sẵn, chạy thật).

**Trước giờ:** chụp `dpkg-query -W -f '${Version}\n' libpve-access-control` trên PVE (chứng minh ≥ 8.0.4, không dính CVE-2023-54391); chạy `site.yml` lần 2 để chứng minh `changed=0`; kiểm `pvesm status`; kiểm `qm guest exec 9251 -- /usr/local/sbin/lab-ip-app inspect` ra `ok` + `LAB_IP_HTTP_OK`; chụp snapshot VM của lab (snapshot hạ tầng) để rollback nếu hỏng; mở sẵn 3 cửa sổ: PVE UI, PBS UI, shell PVE.

| Phút | Việc | Lời thoại ngắn |
|---|---|---|
| 0:00 | PVE UI: VM 9251 chạy; console: `orders`, `catalog`, `customers`, `health` | "Đây là hệ thống production giả lập: Alpine + SQLite." |
| 0:45 | `vzdump 9251 --storage lab-pbs --mode snapshot` → PBS UI Content thấy snapshot | "Backup incremental, dedup, TLS, token chỉ có quyền Backup." |
| 1:30 | (tuỳ chọn) `qm guest exec 9251 -- /usr/local/sbin/lab-ip-app post-backup` | "Ghi 1 giao dịch **sau** backup để minh hoạ RPO." |
| 2:00 | `./2-scripts/simulated-rans.sh --confirm` | "Giả định kẻ tấn công đã có root shell trên node (ví dụ qua lỗi như CVE-2023-54391 trên PVE 7 chưa vá, hoặc phishing admin)." |
| 3:00 | Thử start VM → lỗi; mở node Shell → banner | "Disk header bị xoá; VM không boot." |
| 3:45 | PBS UI: snapshot **vẫn còn** | "Token trên PVE không xoá/sửa được." |
| 4:15 | `./3-reference/restore-from-pbs.sh` | "Tự chọn snapshot mới nhất, restore, kiểm sức khoẻ." |
| 6:00 | `inspect`: `integrity_check=ok`, `pre-backup` có, `post-backup` **không** | "Đúng thời điểm backup — RPO." |
| 6:30 | Mở slide bảng TCVN, chỉ evidence | "Mỗi dòng có cấu hình + bằng chứng." |

**Sự cố thường gặp & cách xử lý**
| Triệu chứng | Nguyên nhân | Cách xử |
|---|---|---|
| `vzdump` lỗi 401/permission | token sai/hết quyền | `proxmox-backup-manager acl list` trên PBS; chạy lại `site.yml -e rotate_token=true` |
| storage `lab-pbs` inactive | PBS tắt / fingerprint đổi sau cài lại | `pvesm status`; chạy lại playbook (cập nhật fingerprint) |
| `qmrestore` báo VM đang chạy/locked | VM còn chạy hoặc lock | `qm stop 9251 --skiplock 1`; `qm unlock 9251` |
| Restore xong health không `OK` | VM chưa boot xong | chờ thêm; `qm terminal 9251` xem console |
| Banner còn trong `.bashrc` | lỗi marker đã biết | xoá tay khối `echo` cuối file |
| Disk PVE đầy | datastore + disk VM chung đĩa | dọn `/var/lib/lab-ip/cache` |

**Rollback tối hậu**: revert snapshot của VM PVE/PBS ở tầng hypervisor ngoài (dev box có snapshot) — nêu rõ khi demo nếu có sự cố, đừng cố sửa live.

---

## 10. Câu hỏi xoáy

Gợi ý cách trả lời: **kết luận 1 câu → lý do → thừa nhận giới hạn**.

### A. Kiến trúc & nguyên lý PBS
**Q-A1. Dedup của PBS hoạt động thế nào? Khác gì dedup của ZFS/ Bareos?**
Chunk 4 MiB (VM) / Buzhash (file) → SHA-256 → nếu server đã có thì chỉ gửi digest. Dedup **inline ở client, theo nội dung, xuyên snapshot/VM trong một datastore**. ZFS dedup ở tầng block của FS (tốn RAM cho DDT); Bareos lõi là file-level theo level Full/Diff/Incr.

**Q-A2. Tại sao chunk VM cố định 4 MiB mà file thì Buzhash?**
Image block: thay đổi cục bộ → chỉ vài chunk đổi, và dirty bitmap ánh xạ trực tiếp sang chunk. File: kích thước đổi làm **dịch** phần sau nên chunk cố định mất dedup; Buzhash chọn ranh giới theo **nội dung** nên đồng bộ lại sau điểm sửa.

**Q-A3. SHA-256 trùng (collision) thì sao?**
Xác suất va chạm SHA-256 thực tế bỏ qua được; PBS dựa vào đó để định danh. Ngoài ra chunk có CRC-32 và verify job tính lại SHA-256. Nếu có collision, hai dữ liệu khác nhau chia chung file — nhưng chưa có collision SHA-256 nào được biết.

**Q-A4. Backup "incremental" mà sao restore không cần chuỗi?**
Mỗi snapshot có **index đầy đủ** tham chiếu mọi chunk nó cần; "incremental" chỉ là *chunk nào cần upload*. Xoá snapshot cũ không làm hỏng snapshot mới vì chunk chỉ bị xoá khi **không** snapshot nào tham chiếu (GC).

**Q-A5. GC hoạt động thế nào? Vì sao 24h05?** → mục 3.6. Nhấn: mark cập nhật atime; sweep xoá chunk atime cũ hơn cutoff; grace vì `relatime`.

**Q-A6. Nếu mất điện giữa chừng backup?**
Snapshot chưa `finish` bị server xoá; snapshot cũ nguyên vẹn. Chunk đã upload dở sẽ bị GC dọn sau grace period.

**Q-A7. Hai backup chạy đồng thời cùng group?** Mỗi group có khoá; PBS không cho ghi đồng thời cùng group ⚠️ (kiểm trước khi khẳng định). Backup khác group chạy song song được.

**Q-A8. QEMU dirty bitmap là gì, khi nào mất?**
Bitmap theo dõi block đã ghi từ lần backup trước ⇒ chỉ đọc/upload block đổi. Mất khi VM tắt/di chuyển/ restore ⇒ lần sau đọc lại cả disk (vẫn không upload chunk trùng). ✅/⚠️

**Q-A9. Mã hoá làm gì với dedup?**
Digest tính trên plaintext+khoá ⇒ dedup chỉ trong cùng khoá; không dedup giữa 2 khoá. Giữ nén+dedup trong từng khoá.

**Q-A10. Verify job xác minh cái gì? Có phát hiện được ransomware không?**
Tính lại SHA-256/CRC của chunk so với index/manifest; phát hiện bit-rot/giả mạo. Docs: ransomware tinh vi có thể qua mặt (vd. sửa cả chunk lẫn index) ⇒ chỉ là lớp bổ sung. Cách tốt nhất: **restore thử định kỳ sang VM mới**.

**Q-A11. PBS khác `vzdump` ra file `.vma.zst` ở đâu?**
vzdump→file: mỗi lần là file full, không dedup, không index/verify, retention thủ công. PBS: dedup+incremental+verify+ACL+sync+tape.

**Q-A12. Live-restore / file-level restore?**
PVE hỗ trợ *live-restore* (VM chạy trong lúc dữ liệu còn đang được kéo về) ⚠️ và PBS/PVE cho **duyệt/khôi phục file lẻ** từ backup VM/CT (`proxmox-file-restore`) ✅ (tên công cụ có trong docs). Lab của nhóm **chưa demo** hai tính năng này.

**Q-A13. Namespace dùng để làm gì?**
Tách logic nhiều "tenant"/môi trường trong một datastore để **phân quyền ở path hẹp** (`/datastore/<store>/<ns>`) và gán nhãn. Chunk vẫn **dedup dùng chung** trong datastore (nên tenant tách quyền nhưng không tách vật lý hoàn toàn) ⚠️.

### B. Bảo mật
**Q-S1. Kẻ có root trên PVE có xoá được backup không?**
Với token `DatastoreBackup`: **không xoá/sửa** snapshot cũ (docs: Datastore.Backup chỉ tạo; PBS không ghi đè chunk đã có). Đó là lý do demo wiper không ảnh hưởng PBS. **Nhưng** nếu kẻ đó có **credential admin PBS** (ví dụ dùng chung password) hoặc root trên **máy PBS** thì xoá hết được — vì vậy tách credential, và có bản off-site.

**Q-S2. Kẻ có token đọc được dữ liệu backup không?**
Có thể đọc/restore **bản của chính token** (Datastore.Backup kèm Read/Verify cho group sở hữu). Muốn bảo mật nội dung trước kẻ chiếm PVE phải mã hoá client-side **và** giữ key ngoài PVE. (Hiện lab chưa bật mã hoá — nêu thẳng.)

**Q-S3. Retention flooding là gì?** → 8.3. Cách chặn: retention đa tầng, protected snapshots, prune job ở server, cảnh báo.

**Q-S4. Sao không cho PVE quyền prune?**
Quyền xoá cho client = kẻ chiếm client xoá được. Best practice của docs: **prune job chạy trên PBS**.

**Q-S5. TLS fingerprint pinning để làm gì?** Chống MITM với certificate tự ký: PVE chỉ tin certificate có fingerprint đã ghi.

**Q-S6. Mã hoá PBS dùng thuật toán gì, có "mạnh" theo TCVN 7.2.4.2 b không?**
AES-256-GCM (AEAD) — chưa có công bố điểm yếu thực tế; phù hợp tiêu chí "phương pháp mã hoá mạnh". Truyền tải TLS. (Cần bật thật mới có evidence.)

**Q-S7. Token khác user thế nào? Có 2FA không?**
Token là credential cho máy, có ACL riêng, không qua 2FA, có thể thu hồi riêng. User người dùng nên bật 2FA (TOTP/WebAuthn). Lab: chưa bật 2FA.

### C. So sánh & lựa chọn
**Q-C1. Vì sao không Bareos?** Lab là Proxmox ⇒ PBS tích hợp; ít thành phần; dedup chunk; restore độc lập. Bareos thắng ở hạ tầng hỗn hợp/plugin/tape lâu đời. (Đề cho phép chọn 1 trong 2 — nêu lý do.)
**Q-C2. Khi nào PBS *không* phù hợp?** Không dùng Proxmox/Linux; cần application-aware sâu cho DB Windows/SQL Server; cần immutability cứng có chứng nhận; cần hỗ trợ SLA 24/7 (mua subscription).
**Q-C3. So với Veeam?** Veeam rộng và có hardened repo/SureBackup, nhưng licence + đóng nguồn; PBS miễn phí/nguồn mở nhưng hẹp.
**Q-C4. Chi phí?** PBS miễn phí (AGPLv3); subscription Proxmox tuỳ chọn (repo enterprise + hỗ trợ). Lab dùng repo *no-subscription*.

### D. Lab & kỹ thuật triển khai
**Q-L1. Vì sao Ansible, không docker-compose?** → 5.2.
**Q-L2. Idempotent chứng minh thế nào?** Chạy lại → `changed=0`; mỗi task có điều kiện/`changed_when`.
**Q-L3. Secret token xử lý ra sao?** Hiện 1 lần → file 0600 tạm → đọc bằng `slurp` (`no_log`) → `pvesm … --password` qua **stdin** → xoá file sau khi kiểm storage active.
**Q-L4. Tại sao gỡ NIC của VM?** Cô lập mục tiêu tấn công; vẫn quản lý qua Guest Agent/serial.
**Q-L5. Sao chỉ ghi 0 vào 2 MiB đầu?** Đủ phá header qcow2 + metadata; nhanh; xác định.
**Q-L6. `snapshot` mode có downtime không?** Không dừng VM; QEMU làm snapshot nội bộ + (nếu có agent) freeze/thaw FS ngắn. Chế độ `suspend`/`stop` có downtime.
**Q-L7. RTO của bạn là bao nhiêu?** Chưa đo chính thức (dữ liệu nhỏ); đo bằng `time` rồi trả lời kèm lưu ý không ngoại suy.
**Q-L8. Script restore có an toàn không?** Có: `--force` ghi đè VM đích; chọn bản **mới nhất** không kiểm last-known-good ⇒ hạn chế đã nêu.
**Q-L9. Vì sao user là `lab-ip@pbs` (realm pbs)?** Không phải tài khoản Linux ⇒ không shell, không `sudo`, chỉ tồn tại trong PBS.

### E. TCVN 11930:2017
**Q-T1. Điều khoản nào về sao lưu? Cấp 3?** 7.2.4.3 a–c (+7.1.5.3, 7.2.4.1, 7.2.4.2, 7.2.1.1 b…) → mục 6.2.
**Q-T2. "Hệ thống/phương tiện lưu trữ độc lập" nghĩa là gì và bạn đáp ứng thế nào?** Bản sao lưu không chung thiết bị/ hệ thống lưu trữ với dữ liệu sản xuất: PBS là **máy riêng, datastore riêng**, truy cập qua token tối thiểu. Hạn chế: cùng site/ cùng mạng lab → chưa độc lập về địa lý (yêu cầu cấp 5).
**Q-T3. "Gán nhãn / phân loại" bạn làm gì?** Group `vm/<id>`, namespace, comment; hiện *PARTIAL* — cần đặt nhãn theo mức quan trọng.
**Q-T4. "Mã hoá mạnh" — bạn đã làm?** TLS có; at-rest client-side **chưa bật** (TODO) — nói thẳng.
**Q-T5. Vì sao điều 7.x chứ không 5.x?** Điều 5–9 = cấp 1–5 (4 + cấp).
**Q-T6. Phần nào của TCVN mà backup **không** giải quyết?** Mạng/ứng dụng/nhân sự; chỉ phủ chủ yếu x.2.4 (dữ liệu), x.1.5.3 (quy trình dữ liệu), vài điểm nhật ký/ truy cập/ diễn tập.
**Q-T7. Evidence nào chứng minh "khôi phục được"?** E10 + `inspect` trước/sau + (khuyến nghị) log restore thử sang VMID mới.
**Q-T8. Tiêu chuẩn này bắt buộc?** Là TCVN (khuyến nghị) nhưng được dùng làm căn cứ kỹ thuật theo Nghị định 85/2016/NĐ-CP cho hệ thống theo cấp độ ⚠️ — kiểm lại điều khoản pháp lý nếu trích.

### G. CVE-2023-54391 (slide 15)
**Q-V1. CVE này là gì, làm được gì?** Bypass xác thực ở `POST /access/ticket`: gửi `tfa-challenge` bất kỳ ⇒ bỏ qua kiểm tra mật khẩu ⇒ đăng nhập user không có 2FA (kể cả `root@pam`). Cần truy cập cổng 8006. CVSS 9.8 (v3.1) / 9.3 (v4.0) theo VulnCheck trên NVD. → mục 5.6.
**Q-V2. Có phải CVE này triển khai ransomware không?** Không. CVE chỉ cho **vào hệ thống**; ransomware là hành động sau khai thác. Báo cáo ransomware trên diễn đàn **chưa được Proxmox xác nhận** gắn với CVE.
**Q-V3. Lab của nhóm có dính lỗi không / bạn có khai thác thử không?** Không khai thác. PVE 8 hiện hành đã vá (≥ 8.0.4). Kẻ tấn công trong demo được **giả định đã có root shell**; wiper là script mô phỏng. (Nên chụp `dpkg-query … libpve-access-control` làm bằng chứng.)
**Q-V4. Vì sao lỗi "tồn tại" từ 2023 mà công bố 2026?** Mã lỗi bị loại bỏ vô tình ở 8.0.4 (07/2023) trong một đợt refactor; PVE 7 không được backport vì không ai biết là lỗi bảo mật; đến 09/2026 mới có nhiều báo cáo + khai thác nên Proxmox phát hành advisory cho các bản EOL.
**Q-V5. Cách phòng thủ?** Nâng cấp bản được hỗ trợ; bật 2FA (user có 2FA không bị ảnh hưởng); không public 8006; patch tạm bằng `sed`. Và **backup phải sống sót khi root PVE bị chiếm** — đó là lý do dùng PBS + token tối thiểu + off-site.
**Q-V6. Nếu kẻ tấn công vào qua CVE, backup còn an toàn không?** Với PBS: bản cũ **không bị xoá/sửa** bằng token `DatastoreBackup`, nhưng kẻ đó **đọc/restore được bản của token**, thấy key mã hoá lưu trên PVE, có thể tạo backup rác ⇒ cần credential tách biệt, mã hoá + key ngoài PVE, off-site (mục 8.3).
**Q-V7. Liên hệ TCVN?** 7.2.2.1–7.2.2.2 (xác thực, giới hạn địa chỉ quản trị), 7.1.5.8 (quản lý sự cố, diễn tập), 7.2.4.3 (sao lưu) — CVE chạm vào điều khoản truy cập; backup là lớp cuối.

### F. Câu "bẫy" tổng hợp
- *"Demo của bạn có chứng minh PBS chống ransomware không?"* → Chứng minh **một phần**: kẻ tấn công chỉ có quyền PVE không xoá được backup. **Không** chứng minh chống kẻ có quyền PBS, chống retention flooding, hay phát hiện ransomware mã hoá (chỉ có wiper mô phỏng).
- *"Backup của bạn có mã hoá không?"* → TLS khi truyền; at-rest client-side chưa bật.
- *"Bao lâu restore xong?"* → chưa đo chính thức; dữ liệu nhỏ.
- *"Nếu PBS chết?"* → mất tất cả bản sao lưu — vì lab chỉ 1 PBS; giải pháp: PBS thứ hai + sync/tape.
- *"Kiểm thử restore tự động chưa?"* → chưa; roadmap #4.

---

## 11. Build

```bash
cd 4-slides
make image      # build Docker image (XeLaTeX + fonts) — chỉ lần đầu (~1.2 GB)
make figures    # deno gen.ts → diagrams/*.drawio → figures/*.png (draw.io desktop trong Docker)
make pdf        # main.pdf (latexmk -xelatex -bibtex)
```
- Không cài TeX/draw.io lên host; mọi thứ chạy trong Docker (`--rm`).
- Sửa figure: chỉnh `diagrams/gen.ts` rồi `make figures`, **hoặc** mở `diagrams/*.drawio` bằng draw.io để sửa tay (nhớ export lại PNG: `File → Export as → PNG, scale 200%`). Nếu sửa tay, đừng chạy `make figures` (sẽ ghi đè `.drawio` bằng bản sinh từ code).
- Theme HUST (`source/`, `assets/`) copy từ workflow `Supporter09/cilium-k8s-lab/slides`. Cấu hình theme ở đầu `main.tex`; trang bìa/ outline/ section/ references/ closing dùng nguyên các môi trường của theme (`\titlepage`, `hustreferencesframe`, `hustdarkframe`).
- Quy tắc figure (theo `AGENTS.md` của repo tham khảo): chỉ dùng **shape draw.io** chuẩn (VM, database, user…), **không** tự vẽ icon giả; chữ tối thiểu; port biểu diễn bằng **badge** (`:8007`); caption đặt ở slide, không đặt tiêu đề trong ảnh.

## Nguồn
- PBS docs: https://pbs.proxmox.com/docs/ (technical-overview, maintenance, storage → *Ransomware Protection & Recovery*, user-management, backup-client, introduction)
- TCVN 11930:2017 (bản PDF đối chiếu số điều khoản)
- Bareos docs: https://docs.bareos.org/
- Repo lab: `1-setup/`, `2-scripts/`, `3-reference/`, `documentation.md`
