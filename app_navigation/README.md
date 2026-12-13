# KP Auto (app_navigation)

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
- **Ghi chú**: danh sách ghi chú đoạn đường (sắp theo khoảng cách). Khi có ghi chú ở phía trước ≤ 200 m, dòng 2 của *Đoạn đường hiện tại* đổi thành "📝 Hay có ổ gà · 150 m".
- **Cây xăng, Bãi đỗ xe, Trạm dừng nghỉ** (nhà hàng / cửa hàng chỉ có trên điện thoại vì nhóm POI của Android Auto dành cho đỗ xe, sạc, nhiên liệu).
- Bấm địa điểm → **Dẫn đường** mở app dẫn đường của xe (Google Maps...).

Khi Google Maps đang dẫn đường, màn hình xe là của Google Maps — muốn xem biển liên tục thì dùng **Chế độ lái xe** trên điện thoại.

## Biển báo hiển thị

Tốc độ tối đa / tối thiểu, cấm dừng đỗ / cấm đỗ / được đỗ, và nếu OpenStreetMap có: cấm vượt, cấm ô tô / xe tải (kể cả theo khung giờ) / mô tô / xe cơ giới, hạn chế tải trọng / chiều cao / chiều rộng, đường một chiều, đường thu phí, camera tốc độ phía trước (≤ 600 m, theo hướng đi).

**Biển chia làn** (R.411 / R.412 / R.415, tốc độ từng làn P.127): hướng đi, loại xe dành riêng và tốc độ tối đa của từng làn, từ thẻ OSM `turn:lanes`, `maxspeed:lanes`, `<xe>:lanes=designated` (theo chiều xe; đường hai chiều cần hậu tố `:forward` / `:backward`). Chỉ hiện khi các làn thật sự khác nhau (không hiện nếu mọi làn chỉ đi thẳng, cùng tốc độ).

### Sửa biển báo (Cài đặt → Sửa biển báo)

Thêm biển còn thiếu, sửa biển sai (vd tốc độ 50 → 60) hoặc **ẩn** biển OSM sai / đã dỡ. Mỗi biển áp cho *đoạn quanh một điểm* (bán kính 100 m – 2 km, một chiều hoặc hai chiều) hoặc *cả tuyến đường* cùng tên (trong 20 km). Vị trí lấy từ xe hoặc chọn trên bản đồ. Biển của người dùng thắng dữ liệu OSM, dùng được khi mất mạng, áp cả trên Android Auto (`CustomSignsStore.kt`) và đồng bộ theo tài khoản (bảng `navigation_signs`).

## Ghi chú đoạn đường

Tab **Ghi chú** (sau Yêu thích) trên màn hình chính, hoặc nói / gõ với trợ lý:
- "note / ghi chú giúp tôi đoạn đường này hay có ổ gà" → lưu "Hay có ổ gà" kèm vị trí, tên đường và hướng đi hiện tại. Câu lệnh được nhận ngay trên máy (không cần AI); câu nói tự do hơn thì AI tách nội dung.
- Trong tab: nút 🎤 (nói ngay), nút + (gõ tay); vuốt trái để xóa, nhấn giữ để sửa, bấm để mở bản đồ tới chỗ đó.
- Khi đi tới gần (≤ 200 m, cùng chiều lúc ghi): thanh thông tin đường hiện dải vàng; Chế độ lái xe hiện banner lớn và **đọc to** một lần; Android Auto hiện trong dòng *Đoạn đường hiện tại*.
- Chế độ lái xe có nút **Ghi chú** cỡ lớn: bấm rồi nói, tự lưu và đóng sau 2 giây.
- Ghi chú lưu trên điện thoại trước (dùng được khi mất mạng), đăng nhập thì đồng bộ lên máy chủ — xem *Tài khoản & đồng bộ*.

## Tài khoản & đồng bộ

- Mở app lần đầu: màn **đăng nhập / đăng ký** (tài khoản dùng chung `/api/auth` với Family Finance), hoặc **Dùng ngay, không đăng nhập** (chỉ lưu trên máy). Menu ⋮ → *Đăng nhập* / tài khoản / *Đăng xuất*.
- Yêu thích + ghi chú lưu trên máy trước rồi gửi lên `POST /api/navigation/sync` (cần token): sau mỗi thay đổi (gom 2 giây), khi mở / quay lại app, mất mạng thì thử lại mỗi phút. Bản sửa mới hơn thắng (`updated_at` do app ghi); xóa là xóa mềm để máy khác xóa theo.
- Đăng nhập trên máy đã có dữ liệu: dữ liệu đó được gộp lên tài khoản. Đăng xuất: đồng bộ lần cuối rồi xóa dữ liệu tài khoản khỏi máy (còn thay đổi chưa gửi thì hỏi trước).
- Bảng: `navigation_favorites`, `navigation_notes` (migration `2027_01_05_100000_create_navigation_sync_tables.php`).

## Cài đặt (nút ⚙ trên màn hình chính)

- **Tài khoản**: đăng nhập / đăng xuất, trạng thái đồng bộ.
- **Hiển thị & thông báo**: bật / tắt thanh thông tin đường, dòng chú thích nguồn dữ liệu, cảnh báo vượt tốc độ; **Biển báo hiển thị** — ẩn từng loại biển (tốc độ, dừng đỗ, được đỗ, camera, cấm vượt, một chiều, cấm theo loại xe, hạn chế kích thước, thu phí). Áp dụng cả Android Auto (khóa `flutter.set_hidden_signs`). Ẩn biển tốc độ tối đa vẫn giữ cảnh báo vượt tốc độ.
- **Ghi chú**: bật / tắt nhắc, đọc to, khoảng cách nhắc 100–500 m.
- **Ngoại tuyến**: bật / tắt tải trước dữ liệu đường, khoảng cách tải trước 2 / 5 / 10 / 20 km, tải sẵn cây xăng & trạm dừng nghỉ, *Tải ngay khu vực quanh tôi*, xem dung lượng / xóa dữ liệu đã tải.
- **Lái xe & bản đồ**: tự bật Chế độ lái xe khi kết nối Android Auto, app bản đồ mặc định.
- **Dịch vụ máy chủ** (`GET /api/navigation/status`): lượt dùng từng khóa Vietmap (tổng / tháng này), còn lại tháng này so với `VIETMAP_QUOTA` / `VIETMAP_QUOTA_2` (hạn mức mỗi tháng = cột Max Txn/Month trên console), khóa nào đang dùng / bị từ chối; trạng thái AI và Overpass. Vietmap không có API báo quota nên máy chủ tự đếm (lưu trong cache) — số chính xác xem trên console Vietmap.

## Nhiều khóa Vietmap

`VIETMAP_API_KEY_2` là khóa dự phòng: khóa đang dùng trả 401 / 423 (hết quota) thì gác 1 giờ, 429 thì gác 1 phút, và tự gọi lại bằng khóa kế tiếp ngay trong cùng request. Mọi khóa đều bị gác thì vẫn thử lại tất cả.

## Khi mất mạng / AI tắt

- **Chuyển online / offline tức thì**: mỗi lần GPS cập nhật (1 giây) app tra ngay trên dữ liệu đường đã tải (vài ms) và hiện luôn; kết quả máy chủ chỉ được ưu tiên khi còn đúng chỗ (≤ 25 m, < 15 giây). Gọi máy chủ chờ tối đa 4 giây; lỗi mạng thì không gọi lại trong 10 giây, nhưng bất kỳ request nào thành công là chuyển online ngay. Ô đã có trên máy (kể cả bản cũ) dùng ngay, làm mới qua mạng sau.
- **Máy chủ lưu dữ liệu đường lâu dài** (bảng `navigation_road_tiles`, làm mới sau 30 ngày): Overpass lỗi thì `road/area` vẫn trả bản đã lưu và `road` tra từ ô đã lưu (`source: saved`). `OVERPASS_URL` nhận nhiều máy chủ cách nhau dấu phẩy: máy lỗi / quá tải / trả trang HTML được bỏ qua 5 phút.
- **Vùng bản đồ đã lưu** (Cài đặt → Ngoại tuyến → Vùng bản đồ đã lưu, cần đăng nhập): chọn một vùng trên bản đồ (tối đa ~110 × 110 km) → máy chủ tải sẵn dữ liệu đường cả vùng chạy nền (lệnh `nav:road-regions`, scheduler mỗi phút, mỗi khối ~11 km một truy vấn) → *Tải về máy* để lưu vào `road_saved/` (không hết hạn, không bị dọn).
- **Thông tin đường**: app tải trước đường chính (motorway…tertiary, unclassified) theo ô ~2,2 km quanh xe và các ô phía trước 1 / 2,5 / 5 km theo hướng đi (`GET /api/navigation/road/area`), lưu file 7 ngày (tối đa 300 ô). Mất mạng (hầm, đèo) thì tự tra trên máy: tên đường, tốc độ, dừng đỗ, biển khác, camera; thanh thông tin ghi "Mất mạng — dùng dữ liệu đường đã tải trước". Android Auto đọc chung các file này (`RoadTiles.kt`).
- **Tìm quanh đây**: kết quả mỗi nhóm được lưu lại; mất mạng thì hiện kết quả đã lưu (khoảng cách tính lại). Khi đang ở Chế độ lái xe, cứ ~10 km app tải sẵn cây xăng (5 km) và trạm dừng nghỉ (50 km).
- **Trợ lý**: Ollama tắt / lỗi thì máy chủ hiểu câu theo từ khóa (`NavigationRuleParser`): "cây xăng gần nhất", "đi tới Hồ Gươm", "tìm nhà thuốc gần đây", "ghi chú …". Mất mạng hẳn thì app tự hiểu nhóm địa điểm và trả kết quả đã lưu; lệnh ghi chú luôn chạy trên máy.
- GPS thường mất trong hầm: app giữ thông tin đoạn đường cuối cùng cho tới khi có vị trí lại.

## Chế độ lái xe

Dùng khi **màn hình xe (Android Auto) chạy Google Maps dẫn đường** và điện thoại gắn trên giá đỡ mở app này:
- Toàn màn hình, nền tối. **Nội dung chính là danh sách địa điểm** của tab đang chọn (dòng cao ≥ 72 dp, tên + khoảng cách to, bấm là mở app bản đồ dẫn đường); khoảng cách tính lại liên tục, danh sách tự làm mới khi xe đi thêm ~1 km (trạm dừng nghỉ ~5 km); mất mạng thì dùng kết quả đã lưu.
- **Nút tab cỡ lớn, chỉ icon** (không chữ; nhấn giữ hiện tên): Yêu thích, Ghi chú, Cây xăng, Bãi đỗ, Nhà hàng, Cửa hàng, Dừng nghỉ + nút mic *Nói ghi chú* — màn dọc lưới 4×2, màn ngang một hàng (nút ≥ 48 dp). Nhớ tab dùng lần trước.
- **Nội dung phụ** (bấm để xem giải thích biển): tốc độ hiện tại (đỏ khi vượt tốc độ tối đa), tên đường, các biển — màn dọc là một khối gọn phía trên, màn ngang là cột bên trái.
- Giữ màn hình sáng, vị trí cập nhật mỗi giây, thông tin đường mỗi 30 m.
- Bật / tắt bằng tay: nút ô tô trên màn hình chính (hoặc menu ⋮), nút **Thoát** để tắt.
- Tự bật khi điện thoại kết nối Android Auto, tự đóng khi ngắt (chỉ khi do xe tự mở). Tắt tính năng tự bật trong menu ⋮ → *Tự bật khi kết nối Android Auto*.
- Luật giao thông cấm cầm / dùng điện thoại khi lái: chỉ để trên giá đỡ và liếc nhìn.

## Cấu hình máy chủ (`backend_tools/.env`)

```
VIETMAP_API_KEY=...            # khóa "services" từ maps.vietmap.vn
OVERPASS_URL=https://a,https://b   # nhiều máy chủ, cách nhau dấu phẩy; bỏ trống = danh sách công cộng mặc định
```

Sau đó chạy `php artisan migrate` (đăng ký app `navigation`, tạo bảng đồng bộ, dữ liệu đường, vùng, biển báo). Cần cron `* * * * * php artisan schedule:run` (đã dùng cho Finance) để tải vùng bản đồ.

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
