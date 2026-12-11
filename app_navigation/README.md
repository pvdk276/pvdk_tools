# Dẫn Đường (app_navigation)

Tìm cây xăng, bãi đỗ xe, nhà hàng, cửa hàng, trạm dừng nghỉ quanh vị trí hiện tại; lưu **địa điểm yêu thích** (trên máy, không cần tài khoản). Bấm vào địa điểm thì mở **Google Maps** hoặc **Vietmap / app bản đồ khác** với tọa độ để dẫn đường. Có trợ lý AI hiểu tiếng Việt (gõ hoặc nói), thanh thông tin đường luôn hiển thị và phần chạy trên **Android Auto**.

## Kiến trúc

| Phần | Vị trí | Ghi chú |
|---|---|---|
| App điện thoại | `lib/` (Flutter) | Không cần đăng nhập |
| Android Auto | `android/app/src/main/kotlin/vn/pvdk/navigation/car/` | Car App Library, nhóm **POI** |
| API | `backend_tools` → `/api/navigation/*` | Proxy Vietmap (giấu khóa), trợ lý AI (Ollama), thông tin đường (OSM) |
| Chính sách quyền riêng tư | `backend_tools` → `/navigation/privacy` | Link khai báo trên Google Play |

Nguồn dữ liệu:
- **Tìm địa điểm**: Vietmap Search/Autocomplete/Place v4. Khóa nằm trên máy chủ (`VIETMAP_API_KEY`), vì Vietmap yêu cầu gọi API phía server.
- **Tên đường, tốc độ tối đa/tối thiểu, dừng đỗ**: OpenStreetMap qua Overpass. API Vietmap không cung cấp các thông tin này. Ở Việt Nam dữ liệu OSM còn thiếu nhiều, nên app chỉ hiện biển khi có dữ liệu và không tự suy ra.
- **Trợ lý AI**: Ollama, dùng chung cấu hình `OLLAMA_*` với finance.

## Android Auto

Màn đầu trên xe:
- **Đoạn đường hiện tại**: tên đường, biển quan trọng nhất làm ảnh, các biển còn lại chèn trong dòng chữ; tự làm mới mỗi 10 giây khi màn này đang hiện. Bấm vào để xem từng biển.
- **Yêu thích**: đọc chung danh sách đã lưu trên điện thoại.
- **Cây xăng, Bãi đỗ xe, Trạm dừng nghỉ** (nhà hàng / cửa hàng chỉ có trên điện thoại vì nhóm POI của Android Auto dành cho đỗ xe, sạc, nhiên liệu).
- Bấm địa điểm → **Dẫn đường** mở app dẫn đường của xe (Google Maps...).

Khi Google Maps đang dẫn đường, màn hình xe là của Google Maps — muốn xem biển liên tục thì dùng **Chế độ lái xe** trên điện thoại.

## Biển báo hiển thị

Tốc độ tối đa / tối thiểu, cấm dừng đỗ / cấm đỗ / được đỗ, và nếu OpenStreetMap có: cấm vượt, cấm ô tô / xe tải (kể cả theo khung giờ) / mô tô / xe cơ giới, hạn chế tải trọng / chiều cao / chiều rộng, đường một chiều, đường thu phí, camera tốc độ phía trước (≤ 600 m, theo hướng đi).

## Chế độ lái xe

Dùng khi **màn hình xe (Android Auto) chạy Google Maps dẫn đường** và điện thoại gắn trên giá đỡ mở app này:
- Toàn màn hình, nền tối, tốc độ hiện tại cỡ lớn (đỏ khi vượt tốc độ tối đa), tên đường, biển tốc độ tối đa / tối thiểu, dừng đỗ.
- Giữ màn hình sáng, vị trí cập nhật mỗi giây, thông tin đường mỗi 30 m.
- Bật / tắt bằng tay: nút ô tô trên màn hình chính (hoặc menu ⋮), nút **Thoát** để tắt.
- Tự bật khi điện thoại kết nối Android Auto, tự đóng khi ngắt (chỉ khi do xe tự mở). Tắt tính năng tự bật trong menu ⋮ → *Tự bật khi kết nối Android Auto*.
- Luật giao thông cấm cầm / dùng điện thoại khi lái: chỉ để trên giá đỡ và liếc nhìn.

## Cấu hình máy chủ (`backend_tools/.env`)

```
VIETMAP_API_KEY=...            # khóa "services" từ maps.vietmap.vn
OVERPASS_URL=https://...       # NÊN tự dựng Overpass (xem dưới)
```

Sau đó chạy `php artisan migrate` để đăng ký app `navigation`.

> **Overpass:** máy chủ công cộng `overpass-api.de` thường quá tải (502/504) và yêu cầu ứng dụng tự động phải tự dựng máy chủ riêng. Trước khi phát hành, hãy dựng Overpass với bản trích Việt Nam (Geofabrik `vietnam-latest.osm.pbf`, khoảng 300 MB), ví dụ bằng Docker image `wiktorn/overpass-api`. Nếu không làm, thanh thông tin đường sẽ thường xuyên báo "Không lấy được dữ liệu đường".

## Chạy / build

```bash
flutter run --dart-define=API_URL=http://<host>:8010/api
flutter build appbundle --release --dart-define=API_URL=https://<host>/api
```

`API_URL` được dùng cho cả phần Flutter lẫn phần Android Auto (gradle đọc từ dart-defines).

### Thử Android Auto trên máy tính
1. Cài **Desktop Head Unit (DHU)** từ Android SDK Manager (mục SDK Tools → Android Auto Desktop Head Unit Emulator).
2. Trên điện thoại: mở app Android Auto → bấm 10 lần vào *Phiên bản* để bật chế độ nhà phát triển → menu ⋮ → *Start head unit server*. Bật thêm *Nguồn không xác định* (Unknown sources) để app chưa cài từ Play vẫn hiện trên xe.
3. `adb forward tcp:5277 tcp:5277` rồi chạy `desktop-head-unit`.
4. Mở app trên điện thoại một lần để cấp quyền vị trí.

Bản debug cho phép mọi host (DHU). Bản release chỉ cho phép host chính thức của Google.

## Phát hành Google Play — checklist

1. **Khóa ký**: tạo keystore và `android/key.properties` (không commit):
   ```
   storePassword=...
   keyPassword=...
   keyAlias=upload
   storeFile=/đường/dẫn/upload-keystore.jks
   ```
   `keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`
2. **Application ID** `vn.pvdk.navigation`. Không đổi được sau lần phát hành đầu, nên đổi ngay bây giờ nếu muốn tên khác.
3. **Icon app**: ảnh gốc ở `assets/icon/` (nền + lớp hình cho adaptive icon). Sửa ảnh xong chạy `dart run flutter_launcher_icons`. Icon 512×512 cho Play Console: `assets/icon/play_store_512.png`; còn thiếu ảnh nổi bật (feature graphic) 1024×500.
4. **HTTPS**: nên đưa API lên HTTPS và bỏ `usesCleartextTraffic`.
5. **Play Console**:
   - Chính sách quyền riêng tư: `https://<host>/navigation/privacy` (sửa mục liên hệ thành email hỗ trợ thật).
   - *Data safety*: Vị trí chính xác (thu thập, không chia sẻ cho quảng cáo, chức năng app); Ghi âm (chỉ chuyển thành chữ trên máy); Nội dung do người dùng nhập (câu hỏi trợ lý).
   - Quyền vị trí chỉ khi đang dùng app, không cần khai báo vị trí nền.
6. **Android Auto**: Play Console → *Advanced settings → Form factors* → thêm **Android Auto** và đồng ý điều khoản. Bản Android Auto được duyệt riêng theo tiêu chí *Car app quality*. Trên xe chỉ hiện **cây xăng** và **bãi đỗ xe**, vì nhóm POI của Android Auto dành cho đỗ xe, sạc và nhiên liệu. Nhà hàng/cửa hàng có nguy cơ bị từ chối nên chỉ có trên điện thoại.
7. Tài khoản cá nhân mới tạo sau 11/2023 phải **thử nghiệm kín (closed testing) với ≥ 12 người trong 14 ngày** trước khi được phát hành chính thức.
