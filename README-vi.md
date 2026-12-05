<p align="center">
  <img src="https://raw.githubusercontent.com/homielab/mountmate/main/docs/assets/icon.png" alt="Biểu tượng MountMate" width="128" height="128" />
</p>

<h1 align="center">MountMate</h1>

<p align="center">
  <b>Mount, unmount và eject ổ đĩa ngoài, network share ngay trên thanh menu macOS.</b>
</p>

<p align="center">
  <a href="https://github.com/homielab/mountmate/releases"><img src="https://img.shields.io/github/v/release/homielab/mountmate?label=release&style=flat-square" alt="Bản mới nhất" /></a>
  <a href="https://github.com/homielab/mountmate/releases"><img src="https://img.shields.io/github/downloads/homielab/mountmate/total?style=flat-square" alt="Lượt tải" /></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black?style=flat-square" alt="macOS 13+" />
  <a href="https://formulae.brew.sh/cask/mountmate"><img src="https://img.shields.io/badge/homebrew-mountmate-blue?style=flat-square" alt="Homebrew" /></a>
  <a href="https://github.com/homielab/mountmate/actions/workflows/release.yml"><img src="https://github.com/homielab/mountmate/actions/workflows/release.yml/badge.svg" alt="Release" /></a>
</p>

<p align="center">
  <a href="https://github.com/homielab/mountmate/releases">Tải về</a> ·
  <a href="FEATURES-vi.md">Tính năng</a> ·
  <a href="#xử-lý-sự-cố">Xử lý sự cố</a> ·
  <a href="README.md">English</a>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/homielab/mountmate/main/docs/screenshots/light.png" width="300" alt="MountMate giao diện sáng" />
  <img src="https://raw.githubusercontent.com/homielab/mountmate/main/docs/screenshots/dark.png" width="300" alt="MountMate giao diện tối" />
</p>

## Vì sao dùng MountMate

macOS tự mount ổ khi bạn cắm vào, nhưng không có cách dễ để mount lại sau khi đã unmount. Ổ HDD cắm thường trực còn bị đánh thức mỗi lần Finder hay Spotlight chạy, gây ồn, chậm máy và tốn điện.

MountMate giải quyết bằng một cú click trên thanh menu: không Terminal, không Disk Utility. Hợp với ổ sao lưu, ổ thỉnh thoảng mới dùng và network share hay rớt kết nối.

![Cài đặt và popover của MountMate](https://raw.githubusercontent.com/homielab/mountmate/main/docs/screenshots/light-full.png)

## Tính năng

- **Một cú click**: mount, unmount, mount chỉ đọc và ép eject mọi ổ ngoài.
- **Xem dung lượng trống** của ổ và network share đã mount.
- **Thao tác hàng loạt**: Unmount All, Mount All và Eject All External Disks bằng nút trong popover hoặc phím tắt toàn cục; Mount và Unmount All Network Shares có phím tắt riêng.
- **Tự unmount** khi máy ngủ, khi khoá màn hình hoặc khi ổ không dùng, và mount lại khi máy thức hoặc mở khoá.
- **Chặn tự mount** ổ USB khi cắm hoặc khi đăng nhập, tuỳ chọn chặn cả lúc khởi động (`/etc/fstab`).
- **Điểm mount tuỳ chọn** cho phân vùng và network share.
- **Ổ mã hoá**: mở khoá phân vùng APFS và ổ Mac OS Extended mã hoá, có thể lưu mật khẩu vào Keychain.
- **Network share**: tự mount SMB, NFS và WebDAV (Nextcloud, Synology) khi đăng nhập, Keep Alive nối lại khi bị rớt. Share AFP cũ vẫn dùng được, kèm nhãn không còn hỗ trợ.
- **Cảnh báo sức khoẻ ổ**: "Almost full" và SMART, cùng thông báo tuỳ chọn.
- **Danh sách theo ý bạn**: Ignore, Protect hoặc Pin phân vùng, hiện Apple RAID thành một ổ, chọn những gì popover hiển thị.
- **Tự động hoá**: 13 hành động Shortcuts (cả Spotlight, Siri, Automator), trả về điểm mount và trạng thái mount cho bước tiếp theo.
- **Native và nhẹ**: không Electron, 7 ngôn ngữ, hỗ trợ bàn phím và VoiceOver; phụ thuộc duy nhất là Sparkle để cập nhật.

Xem [FEATURES-vi.md](FEATURES-vi.md) để biết chi tiết từng mục.

## Cài đặt

Yêu cầu **macOS 13 Ventura** trở lên.

**Homebrew**

```bash
brew install mountmate
```

**Thủ công**: tải [`.dmg`](https://github.com/homielab/mountmate/releases) mới nhất, mở ra, kéo `MountMate.app` vào **Applications** rồi mở từ đó.

**Lần đầu chạy**

- Nếu macOS cảnh báo ứng dụng không rõ nguồn gốc, vào **System Settings → Privacy & Security → Open Anyway**.
- Giữ kết nối mạng để macOS xác minh ứng dụng. Các bản cập nhật sau do Sparkle cài (**Settings → About & Updates**).
- MountMate chỉ hỏi mật khẩu quản trị để sửa `/etc/fstab` (Also Block at Startup, điểm mount tuỳ chọn). Cấp **Full Disk Access** (System Settings → Privacy & Security) để ứng dụng đọc được ổ trong thư mục được bảo vệ.

## Quyền riêng tư

MountMate chạy hoàn toàn ngoại tuyến, dùng API và lệnh có sẵn của macOS.

- Không theo dõi, không thu thập dữ liệu.
- Không truy cập mạng, trừ khi Sparkle kiểm tra cập nhật.
- Không truy cập file của bạn.
- Không chạy với quyền root: chỉ xin quyền quản trị khi ghi `/etc/fstab`.

## Xử lý sự cố

### Lỗi network share

Khi một share SMB hoặc AFP không mount được, MountMate nêu nguyên nhân, điều cần kiểm tra và mã lỗi gốc (ví dụ `Error code: 80 (EAUTH)`). Hãy gửi kèm dòng này khi báo lỗi.

| Mã lỗi | Ý nghĩa | Cách xử lý |
| --- | --- | --- |
| `EAUTH` | Xác thực thất bại | Kiểm tra tên đăng nhập và mật khẩu. Với tài khoản domain Windows, nhập `DOMAIN\user` hoặc `user@domain` (`DOMAIN;user` cũng được). |
| `EACCES` | Bị từ chối truy cập | Server không cho tài khoản này dùng share. Kiểm tra quyền; nếu lỗi bắt đầu sau khi server cập nhật, hỏi quản trị viên xem server còn nhận SMB 2/3 với NTLMv2 không. |
| `ENETFSPWDNEEDSCHANGE`, `ENETFSPWDPOLICY`, `ENETFSACCOUNTRESTRICTED` | Mật khẩu hết hạn, vi phạm chính sách hoặc tài khoản bị hạn chế | Xử lý tài khoản phía server. |
| `ENETFSNOAUTHMECHSUPP`, `ENETFSNOPROTOVERSSUPP` | Không có cách đăng nhập hoặc phiên bản giao thức được hỗ trợ | Server phải cho phép NTLMv2/Kerberos và SMB 2 hoặc 3. |
| `ENOENT`, `ECONNREFUSED`, `EHOSTUNREACH` | Không thấy share, kết nối bị từ chối, không tới được server | Kiểm tra tên share, File Sharing đã bật chưa và mạng. |

### Gửi log khi báo lỗi

Làm lại thao tác bị lỗi, mở **Cài đặt → Chung → Nhật ký**, bấm **Sao chép chẩn đoán** rồi dán vào issue. Báo cáo gồm phiên bản MountMate và macOS, các cài đặt bật/tắt và nhật ký 1 giờ gần nhất của MountMate. Báo cáo không có mật khẩu, đường dẫn, tên ổ hay tên share, chỉ có số đếm (ổ theo kiểu kết nối và hệ thống file, ổ báo lỗi SMART, phân vùng sắp đầy).

<details>
<summary>Lấy log bằng Terminal</summary>

MountMate ghi vào unified log của macOS với subsystem `com.homielab.mountmate`, mỗi mảng một category (`drive`, `network`, `keepAlive`, `persistence`, `mounter`, `hotkey`, `shell`, `app`).

Lưu log 1 giờ gần nhất rồi đính kèm `mountmate.log` vào issue:

```bash
log show --predicate 'subsystem == "com.homielab.mountmate"' --last 1h --info > ~/Desktop/mountmate.log
```

Xem trực tiếp khi mount/unmount:

```bash
log stream --predicate 'subsystem == "com.homielab.mountmate"' --level info
```

Hoặc lọc theo subsystem này trong Console.app. Mật khẩu không bao giờ được ghi; tên share, tên ổ, đường dẫn và chi tiết lỗi hiện là `<private>`.

</details>

## Đóng góp

Báo lỗi và góp ý: [mở issue](https://github.com/homielab/mountmate/issues) (form hỏi mã lỗi và log). Pull request luôn được chào đón; xem [CONTRIBUTING.md](CONTRIBUTING.md) về quy ước và [DEVELOPMENT.md](DEVELOPMENT.md) (tiếng Anh) về build, test, kiến trúc và phát hành.

## Ủng hộ

Nếu MountMate giúp ích cho bạn, hãy ủng hộ phát triển:

[![Ủng hộ trên Ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/homielab)

## Giấy phép

[MIT](LICENSE) © HomieLab
