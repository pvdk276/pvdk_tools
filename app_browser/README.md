# KP Browser (app_browser)

Trình duyệt cho **Android TV, điện thoại Android, iOS, Windows và macOS** — một mã nguồn, một APK; app tự nhận biết TV.

- Android / Android TV: nhân **Chromium** (Android System WebView). iOS, macOS: WebKit.
  Windows: WebView2 (Chromium của Edge).
- TV: trang web toàn màn hình, không thanh công cụ. Remote: mũi tên = con trỏ, OK = chọn, Back = lùi,
  Menu = trang bắt đầu; video toàn màn hình: OK = phát / dừng, trái / phải = tua 10 giây.
- Điện thoại: trình duyệt nhiều tab + màn **Điều khiển TV** (vùng cảm ứng, bàn phím, mở trang, âm lượng).
- Máy tính bảng (cạnh ngắn từ 600dp): dải tab, thanh địa chỉ và nút điều hướng ở trên cùng, menu xổ xuống từ góc phải.
- Trackpad dùng được cả khi cầm dọc và xoay ngang.
- Ảnh nền trang bắt đầu: chọn, cắt, phóng to và xem trước, lưu cả khung dọc lẫn ngang; ảnh nền của TV đặt từ điện thoại (Tùy chọn TV).
- **Widget** ở trang bắt đầu (Cài đặt → Widget, riêng cho từng space hoặc theo space Chung): tin nhắn, AI (ChatGPT, Gemini…),
  một trang web, hoặc tắt (`lib/browser/home_widget.dart`). Màn hình lớn hiện trong khung ở cột trái; điện thoại là một thẻ,
  chạm để mở. AI và trang web dùng cookie của space đó. TV luôn hiện chat.
- Màu mặc định của app (space Chung) chọn trong Cài đặt → Giao diện. Windows, macOS: sau lớp kính mờ của hàng tab là ảnh nền (hoặc nền màu)
  của space đang mở, cả khi đang xem trang web. Cuộn xuống thì thu
  gọn còn tên trang, cuộn lên thì hiện đủ.
- Cài đặt, ảnh nền và trang yêu thích lưu ở backend_tools theo tài khoản (một bộ cho TV, một bộ cho điện thoại).
  TV chỉ nạp vào RAM; trên máy còn token đăng nhập, khóa điều khiển, mã khóa app và cookie / bộ nhớ đệm của trang web.
- **Gửi tệp** trực tiếp (WebRTC) giữa các máy cùng tài khoản đang mở app; không nối thẳng được
  (khác mạng) thì tự chuyển qua backend_tools: mã hóa đầu cuối, máy chủ chỉ giữ tạm từng khúc rồi xóa.
  TV nhận xong thì mở ảnh / video ngay trong app; xem lại ở trang bắt đầu → **Tệp đã nhận** (lưu trong app, không phải Download).
- Đăng nhập bằng tài khoản backend_tools. TV đăng nhập bằng mã 6 số nhập trên điện thoại.
- **Gia đình** (chung với Family Finance): chủ TV chia sẻ TV cho gia đình, mọi thành viên điều khiển được. Người mất
  quyền bị cắt khi TV đổi khóa. Điện thoại nhớ TV đã dùng 30 ngày và tự nối lại.
- **Tin nhắn** trong gia đình: cả nhà hoặc riêng từng người; gửi ảnh, video, tệp (tối đa 200 MB), vị trí hiện tại
  hoặc vị trí trực tiếp 15 / 60 phút (máy chủ chỉ giữ vị trí mới nhất; bản đồ OpenStreetMap). Lưu ở backend_tools, tự
  xóa sau 6 tháng. TV hiện chat ở cột trái trang bắt đầu, máy khác là widget mặc định; TV chỉ hiện tin cả nhà. Đang xem web thì tin
  mới hiện thành thông báo nổi (Pusher chỉ chở mã tin, không chở nội dung).
- **Chế độ riêng tư** (điện thoại Android): hỏi mã khóa mỗi lần vào, cookie tách khỏi tab thường, không lưu lịch sử,
  chặn chụp màn hình. Tệp tải về nằm trong bộ nhớ riêng của app (mục Tệp riêng tư). Yêu thích riêng tư đồng bộ qua
  `browser/private-bookmarks`, TV không tải. iOS chưa có vì plugin WebView không cho tách kho dữ liệu.
  Windows, macOS mở **cửa sổ riêng tư** riêng (`main` nhận `--private`), dữ liệu mất khi đóng hết các cửa sổ đó; cửa sổ
  này chỉ giữ cài đặt trong RAM, trừ vài mục dùng chung với cửa sổ chính (`lib/core/store.dart`).
- **Space** (tối đa 10 mỗi tài khoản, không tính space Chung): mỗi space có tab, lịch sử, yêu thích, mật khẩu, cookie, ảnh
  nền, biểu tượng và màu riêng (`lib/browser/spaces.dart`, `space_store.dart`). Yêu thích của space Chung thấy được từ mọi
  space; mật khẩu của space Chung chọn được trong menu nhưng không tự điền ở space khác. Danh sách space, ảnh nền, yêu thích
  đồng bộ qua `browser/spaces`, `browser/bookmarks`; mật khẩu theo kho mã hóa. Tab, lịch sử, cookie chỉ ở trên máy. Xóa space
  thì yêu thích, mật khẩu chuyển sang space Chung, trong thư mục mang tên space. Cần WebView có Multi-Profile, macOS 14 hoặc
  iOS 17. TV và cửa sổ riêng tư chỉ dùng space Chung.
- **Mật khẩu**: hỏi lưu sau khi đăng nhập một trang, tự điền khi mở lại đúng trang đó (`lib/browser/password_filler.dart`).
  Trên máy mã hóa AES-GCM, khóa nằm trong Keystore / Keychain / DPAPI. Đồng bộ là tùy chọn, mã hóa đầu cuối bằng một *mật
  khẩu đồng bộ* riêng (Argon2id): máy chủ không đọc được và không lấy lại giúp được. Tab riêng tư chỉ điền khi người dùng
  chọn, không hỏi lưu. TV không dùng. Chưa điền được form nằm trong khung nhúng từ trang khác.
- **Xem phim trên TV**: phim bắt đầu phát thì tự phóng toàn màn hình; điện thoại có thanh tua, tốc độ, phụ đề. Chạy được
  cả với trình phát nhúng từ trang khác (`lib/remote/tv_media_script.dart`). YouTube mở được bằng app riêng để xem 4K.
- **Chặn quảng cáo** 4 mức (tắt, nhẹ, vừa, mạnh), Android, Windows, macOS; TV mặc định Vừa, điện thoại mặc định Tắt. Danh sách máy chủ
  nằm trong `TvWeb.kt` (Android) và `ad_hosts.dart` (Windows, macOS).
- Lịch sử truy cập: điện thoại lưu trên máy, TV lưu ở backend_tools.
- Mã khóa 4 số riêng cho từng máy; mở khóa / đặt mã TV được từ điện thoại.

## Cài đặt máy chủ (backend_tools)

1. `.env`: `PUSHER_APP_KEY`, `PUSHER_APP_SECRET`, `PUSHER_APP_CLUSTER`.
2. dashboard.pusher.com → App Settings → bật **Enable client events** (bắt buộc).
3. nginx: `client_max_body_size` từ `1m` trở lên (mặc định đã đủ); cron `php artisan schedule:run` để dọn lượt gửi dở dang.
4. `php artisan migrate` (chạy lại mỗi khi cập nhật); nếu có cache cấu hình thì `php artisan config:cache`.

Tin nhắn cần thêm `PUSHER_APP_ID` và cron `php artisan schedule:run` (xóa tin quá 6 tháng).

### Thông báo khi đã đóng app (Firebase, tùy chọn)

1. console.firebase.google.com → tạo dự án → thêm app Android, package `vn.pvdk.browser`.
2. Tải `google-services.json` vào `android/app/` rồi build lại APK.
3. Project settings → Service accounts → Generate new private key; chép tệp JSON lên máy chủ (ngoài `public`, không commit)
   và đặt `FIREBASE_CREDENTIALS=/đường/dẫn/tệp.json` trong `.env`.
4. iOS: thêm `GoogleService-Info.plist`, khóa APNs và bật Push Notifications trong Xcode.

## Build

```
flutter build apk --release --split-per-abi --dart-define=API_URL=https://host/api
```

Nhiều TV box chỉ chạy bản `armeabi-v7a`. iOS cần build trên máy Mac.

### macOS

Chỉ build được trên máy Mac có Xcode (macOS 12 trở lên):

```
flutter build macos --release --dart-define=API_URL=https://host/api
```

Kết quả: `build/macos/Build/Products/Release/KP Browser.app`. Không có máy Mac thì vào GitHub → Actions →
**app_browser macOS** → Run workflow rồi tải tệp zip về. App chưa ký bằng chứng chỉ Apple nên lần đầu macOS sẽ chặn:
vào Cài đặt hệ thống → Quyền riêng tư & Bảo mật → **Vẫn mở**.

- Dùng giao diện màn hình lớn như Windows (cửa sổ hẹp hơn 600 thì về giao diện điện thoại). Cả hai không có thanh tiêu
  đề: hàng tab nằm cùng hàng nút cửa sổ (`lib/widgets/window_frame.dart`, `macos/Runner/WindowChrome.swift`).
- Cần Xcode 16 trở lên. Video toàn màn hình cần macOS 12.3 trở lên.
- `macos/Runner/WebTools.swift` làm phần webview_flutter còn thiếu: tải tệp, chọn tệp tải lên, video toàn màn hình, mở
  tab mới, chặn quảng cáo.
- Cửa sổ riêng tư: `macos/Runner/PrivateWindow.swift`.
- Chưa có: thông báo khi đã đóng app, chặn chụp màn hình ở cửa sổ riêng tư.

### Windows

Chỉ build được trên Windows (Flutter không build chéo). Cần Visual Studio có "Desktop development with C++":

```
flutter build windows --release --dart-define=API_URL=https://host/api
```

Kết quả nằm ở `build/windows/x64/runner/Release`: chép cả thư mục, chạy `KPBrowser.exe`. Không có máy Windows thì vào
GitHub → Actions → **app_browser Windows** → Run workflow rồi tải tệp zip về.

- Máy chạy cần WebView2 Runtime (Windows 11 có sẵn; Windows 10 thiếu thì app hiện nút cài).
- `lib/browser/windows_web.dart` nối API của webview_flutter sang `webview_all_windows`.
- Chưa có: thông báo khi đã đóng app, xem video ngay trong khung chat (tải về rồi mở), chặn chụp màn hình ở tab riêng tư.

## Cấu trúc

- `lib/browser`: tab, yêu thích, lịch sử. `lib/core`: API, tài khoản, mã khóa, cầu nối native.
- `lib/chat`: tin nhắn, thông báo nổi, Firebase.
- `lib/remote`: `pusher.dart` (giao thức), `link.dart` (gộp lô + mã hóa AES-GCM), `tv_controller.dart` (phía TV),
  `remote_client.dart` (phía điện thoại).
- `lib/share`: gửi tệp P2P (Pusher chỉ chở phần bắt tay), `relay.dart` chuyển qua máy chủ.
- `MainActivity.kt`: chạm / cuộn / phím thật vào WebView, chọn / lưu / tải tệp, nhận link từ app khác.
