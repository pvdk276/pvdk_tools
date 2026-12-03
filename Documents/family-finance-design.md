# Family Finance -- Thiết kế ứng dụng quản lý tài chính gia đình

-   **Phiên bản:** 1.0
-   **Ngày:** 02/12/2026
-   **Mục đích:** Tài liệu yêu cầu và thiết kế sơ bộ dành cho
    Developer/BA.
-   **Định hướng công nghệ:** Laravel, MySQL, Blade + Livewire 3,
    Tailwind CSS, Ollama Vision.
-   **Nền tảng đề xuất:** Web Responsive + PWA; có thể mở rộng ứng dụng
    mobile sau.

------------------------------------------------------------------------

## 1. Mục tiêu sản phẩm

Xây dựng ứng dụng quản lý tài chính gia đình, cho phép theo dõi:

1.  Thu nhập theo ngân sách dự kiến và số thực tế.
2.  Chi tiêu theo ngân sách dự kiến và giao dịch thực tế.
3.  Tài sản/tích lũy và biến động giá trị, lãi/lỗ.
4.  Các khoản còn lại do người dùng tự nhập, không bắt buộc tính bằng
    thu trừ chi.
5.  Thẻ tín dụng, sao kê, khoản nợ và thanh toán.
6.  Các khoản vay/nợ khác (ví dụ vay mua nhà, vay mua xe).
7.  Dòng tiền thực tế (tiền mặt, tài khoản ngân hàng).
8.  Đọc hóa đơn/biên lai bằng AI để đề xuất giao dịch.

Ứng dụng cần phân biệt rõ **chi tiêu**, **dòng tiền thanh toán** và **nợ
phải trả** để không ghi nhận chi phí hai lần.

## 2. Nguyên tắc nghiệp vụ cốt lõi

### 2.1. Dự kiến và thực tế

-   Dự kiến là ngân sách/kế hoạch do người dùng nhập.
-   Thực tế của Thu và Chi được tổng hợp từ các giao dịch đã xác nhận,
    hoặc nhập trực tiếp nếu người dùng chọn chế độ đơn giản.
-   Cần quy định rõ nguồn dữ liệu của từng chỉ tiêu để tránh vừa nhập
    tổng thực tế vừa cộng giao dịch chi tiết.
-   Mỗi dữ liệu tài chính phải gắn với kỳ (tháng/năm) và gia đình.

### 2.2. Còn lại là dữ liệu độc lập

-   Người dùng tự tạo các mục còn lại.
-   Mỗi mục có giá trị dự kiến và thực tế theo kỳ.
-   Không tự động ép công thức `Còn lại = Thu - Chi`.
-   Có thể hiển thị thêm số tham khảo `Thu - Chi`, nhưng phải phân biệt
    với giá trị còn lại do người dùng nhập.

### 2.3. Thẻ tín dụng

Khi mua hàng bằng thẻ tín dụng: - Ghi nhận chi tiêu tại ngày giao
dịch. - Tăng dư nợ thẻ. - Không ghi nhận dòng tiền ra khỏi tài khoản
ngân hàng tại thời điểm mua.

Khi thanh toán thẻ: - Ghi nhận dòng tiền ra khỏi tài khoản/ngăn tiền
tương ứng. - Giảm dư nợ thẻ hoặc thanh toán sao kê. - Không tạo thêm chi
phí tiêu dùng lần thứ hai.

### 2.4. Tài sản và khoản nợ

-   Tài sản/tích lũy thể hiện giá trị sở hữu.
-   Khoản nợ thể hiện nghĩa vụ phải trả.
-   Giá trị tài sản ròng tham khảo = Tổng tài sản hiện tại - Tổng dư nợ
    hiện tại.
-   Không cộng hạn mức thẻ tín dụng vào tài sản.
-   Cần phân biệt dư nợ thẻ hiện tại và số tiền sao kê đến hạn.

### 2.5. Lịch sử và kiểm toán

-   Giao dịch đã xác nhận không nên bị xóa cứng; ưu tiên trạng thái
    hủy/đảo giao dịch.
-   Lưu người tạo, người sửa, thời điểm tạo/sửa.
-   Lưu ảnh/PDF hóa đơn gốc nếu có.
-   Các lần AI nhận diện cần lưu kết quả và trạng thái xác nhận.

------------------------------------------------------------------------

## 3. Phạm vi chức năng

### 3.1. Dashboard -- Tổng quan

Hiển thị theo tháng được chọn:

-   Tổng thu: dự kiến, thực tế.
-   Tổng chi: dự kiến, thực tế.
-   Còn lại: dự kiến, thực tế (dữ liệu nhập độc lập).
-   Tổng giá trị tài sản/tích lũy.
-   Tổng dư nợ.
-   Tổng khoản phải trả đến hạn.
-   Dòng tiền vào/ra.
-   Cảnh báo chi vượt ngân sách.
-   Cảnh báo thẻ/khoản vay sắp đến hạn.
-   Biểu đồ thu chi theo tháng và so sánh các tháng.

Dashboard cần ghi rõ phạm vi số liệu. Ví dụ: "Chi tiêu thực tế" không
đồng nghĩa với "Tiền đã thanh toán".

### 3.2. Quản lý Chi

Thông tin ngân sách chi theo kỳ:

-   Danh mục chi.
-   Số tiền dự kiến.
-   Số tiền thực tế (tổng hợp).
-   Ghi chú.

Danh mục mặc định gợi ý: - Ăn uống - Điện - Nước - Internet - Học phí -
Nhà cửa - Vay ngân hàng - Xăng xe - Bảo hiểm - Y tế - Giải trí - Mua
sắm - Chi tiêu - Khác

Danh mục phải cho phép thêm/sửa/ẩn. Không xóa danh mục đã được giao dịch
sử dụng.

#### Giao dịch chi tiết

Các trường tối thiểu: - Ngày giao dịch - Danh mục - Nội dung - Số tiền -
Phương thức thanh toán: tiền mặt, tài khoản ngân hàng, thẻ tín dụng,
phương thức khác - Tài khoản/thẻ liên quan - Người thực hiện (nếu bật
nhiều thành viên) - Hóa đơn đính kèm - Ghi chú - Trạng thái: nháp, đã
xác nhận, đã hủy

Có thể nhập giao dịch riêng lẻ hoặc nhập nhiều dòng.

**Lưu ý:** Nếu bật tính năng giao dịch chi tiết, số thực tế của danh mục
nên được tổng hợp từ các giao dịch đã xác nhận. Không cộng thêm một số
thực tế nhập tay vào cùng tổng giao dịch, trừ khi có cơ chế điều chỉnh
riêng.

### 3.3. Quản lý Thu

Thông tin ngân sách thu theo kỳ: - Danh mục thu - Dự kiến - Thực tế -
Ghi chú

Danh mục gợi ý: - Lương chính - Lương phụ/thu nhập freelance - Kinh
doanh - Lãi tiền gửi/đầu tư - Thu khác

Giao dịch thu có ngày, danh mục, nội dung, số tiền, tài khoản nhận và
trạng thái xác nhận.

### 3.4. Quản lý Tích lũy/Tài sản

Mỗi tài sản có: - Tên tài sản - Loại tài sản: tiền gửi, vàng, ngoại tệ,
cổ phiếu, bất động sản, tài sản khác - Đơn vị tính - Số lượng - Đơn giá
gốc - Đơn giá hiện tại - Ngày mua/ghi nhận - Ghi chú

Công thức: - Giá trị gốc = Số lượng × Đơn giá gốc. - Giá trị hiện tại =
Số lượng × Đơn giá hiện tại. - Lãi/lỗ = Giá trị hiện tại - Giá trị
gốc. - Tỷ suất lãi/lỗ (%) = Lãi/lỗ ÷ Giá trị gốc × 100 (chỉ tính khi giá
trị gốc \> 0).

Yêu cầu: - Lưu lịch sử định giá theo ngày/tháng, không chỉ ghi đè giá
hiện tại. - Cho phép cập nhật giá thủ công ở phiên bản đầu. - Đơn vị
tiền tệ mặc định VND; thiết kế có thể mở rộng ngoại tệ. - Cần xác định
rõ tiền gửi ngân hàng là tài sản hay tài khoản dòng tiền để tránh cộng
trùng khi tính tổng tài sản.

### 3.5. Quản lý Còn lại

Người dùng tự tạo mục, ví dụ: - Tiền còn lại - Quỹ dự phòng - Khoản để
dành - Mục khác

Mỗi mục theo kỳ có: - Tên mục - Dự kiến - Thực tế - Ghi chú

Không tự động tính hoặc ghi đè bằng Thu - Chi. Có thể hiển thị chỉ số
Thu - Chi ở khu vực tham khảo riêng.

### 3.6. Quản lý tài khoản tiền và dòng tiền

Nên có danh sách nguồn tiền: - Tiền mặt - Tài khoản ngân hàng - Ví điện
tử (nếu cần)

Mỗi tài khoản: - Tên tài khoản - Loại tài khoản - Số dư đầu kỳ - Số dư
hiện tại (tính từ số dư đầu kỳ và giao dịch) - Trạng thái

Dòng tiền: - Thu tiền làm tăng số dư tài khoản nhận. - Chi trả bằng tiền
mặt/ngân hàng làm giảm số dư tài khoản trả. - Mua bằng thẻ tín dụng
không làm giảm tài khoản tiền. - Thanh toán thẻ làm giảm tài khoản tiền
và giảm nợ thẻ.

Chuyển tiền giữa hai tài khoản của cùng gia đình là giao dịch chuyển
khoản nội bộ, không phải thu nhập hoặc chi tiêu.

------------------------------------------------------------------------

## 4. Quản lý thẻ tín dụng

### 4.1. Thông tin thẻ

Các trường: - Tên thẻ - Ngân hàng phát hành - Loại thẻ/mạng lưới (Visa,
Mastercard, JCB...) - Hạn mức - Ngày chốt sao kê - Ngày đến hạn thanh
toán hoặc quy tắc ngày đến hạn - Lãi suất (nếu muốn theo dõi) - Trạng
thái: đang sử dụng/ngừng sử dụng - Ghi chú

Không lưu số thẻ đầy đủ, CVV, PIN hoặc thông tin xác thực ngân hàng. Nếu
cần nhận diện thẻ, chỉ lưu 4 số cuối.

### 4.2. Giao dịch sử dụng thẻ

Khi người dùng mua hàng bằng thẻ: 1. Tạo giao dịch chi tiêu. 2. Tạo giao
dịch tăng dư nợ thẻ tương ứng. 3. Không tạo dòng tiền ra khỏi tài khoản
ngân hàng. 4. Giao dịch được gắn với thẻ và kỳ sao kê phù hợp.

Ví dụ: - Mua hàng ngày 02/12: 2.000.000 VND bằng thẻ. - Chi tiêu tháng
12 tăng 2.000.000 VND. - Dư nợ thẻ tăng 2.000.000 VND. - Tiền ngân hàng
chưa giảm.

### 4.3. Sao kê

Mỗi sao kê có: - Thẻ - Ngày bắt đầu kỳ - Ngày kết thúc kỳ - Ngày chốt
sao kê - Ngày đến hạn thanh toán - Tổng tiền sao kê - Số tiền tối thiểu
(nếu có) - Số đã thanh toán - Số còn phải trả - Trạng thái

Trạng thái: - Chưa đến ngày chốt - Đã chốt - Thanh toán một phần - Đã
thanh toán - Quá hạn

Cần hỗ trợ giao dịch sau ngày chốt thuộc kỳ sao kê tiếp theo. Quy tắc
xác định kỳ sao kê nên được cấu hình theo từng thẻ/ngân hàng, không
hardcode một quy tắc cho tất cả.

### 4.4. Thanh toán thẻ

Khi thanh toán: - Người dùng chọn sao kê/thẻ. - Chọn tài khoản tiền dùng
để thanh toán. - Nhập ngày và số tiền thanh toán. - Ghi nhận dòng tiền
ra. - Giảm dư nợ thẻ. - Cập nhật số đã thanh toán và số còn phải trả của
sao kê.

Thanh toán một phần phải được hỗ trợ. Không ghi nhận khoản thanh toán
thẻ thành chi tiêu tiêu dùng mới.

Phí thường niên, phí rút tiền, phí chuyển đổi ngoại tệ và lãi thẻ (nếu
phát sinh) là các khoản chi phí riêng, cần ghi nhận là chi tiêu/chi phí
tài chính và đồng thời tăng dư nợ thẻ nếu được tính vào thẻ.

### 4.5. Màn hình thẻ tín dụng

Hiển thị: - Hạn mức - Dư nợ hiện tại - Hạn mức còn lại - Sao kê gần
nhất - Số tiền cần thanh toán - Ngày đến hạn - Lịch sử giao dịch - Lịch
sử thanh toán

Công thức tham khảo: - Hạn mức còn lại = Hạn mức - Dư nợ tính hạn mức
(theo dữ liệu ngân hàng). - Còn phải trả sao kê = Tổng tiền sao kê -
Tổng thanh toán được phân bổ vào sao kê. - Dư nợ hiện tại = Tổng giao
dịch ghi nợ thẻ - Tổng thanh toán/điều chỉnh giảm + phí/lãi phát sinh,
theo trạng thái giao dịch.

Cần phân biệt `dư nợ hiện tại` với `số tiền sao kê đến hạn`; hai số này
có thể khác nhau.

------------------------------------------------------------------------

## 5. Quản lý khoản vay và nợ khác

Thiết kế chung để hỗ trợ vay mua nhà, vay mua xe và khoản vay cá nhân.

Thông tin khoản vay: - Tên khoản vay - Ngân hàng/bên cho vay - Số tiền
vay ban đầu - Dư nợ gốc hiện tại - Ngày bắt đầu - Ngày kết thúc dự
kiến - Lãi suất - Phương pháp tính lãi - Chu kỳ trả nợ - Ngày thanh toán
hàng tháng - Kỳ hạn - Trạng thái

Lịch trả nợ theo kỳ: - Kỳ thanh toán - Gốc dự kiến - Lãi dự kiến - Tổng
phải trả dự kiến - Gốc thực tế - Lãi thực tế - Tổng đã trả thực tế -
Ngày thanh toán - Số dư gốc sau thanh toán - Trạng thái

Công thức: - Tổng phải trả dự kiến = Gốc dự kiến + Lãi dự kiến + Phí
(nếu có). - Còn phải trả kỳ = Tổng phải trả dự kiến - Tổng đã trả thực
tế. - Dư nợ gốc mới = Dư nợ gốc trước kỳ - Gốc thực tế đã trả.

Lãi suất cố định/thả nổi và phương pháp tính lãi cần cấu hình được.
Không mặc định mọi khoản vay đều có lịch trả gốc bằng nhau. Cho phép
nhập lịch ngân hàng cung cấp hoặc tạo lịch dự kiến theo cấu hình.

Khoản trả nợ: - Phần gốc là giảm nợ, không phải chi phí tiêu dùng. -
Phần lãi và phí là chi phí tài chính. - Toàn bộ số tiền thanh toán làm
giảm tiền trong tài khoản. - Dashboard phải tránh cộng phần gốc vào chi
tiêu tiêu dùng nếu mục tiêu báo cáo là chi phí sinh hoạt. Có thể hiển
thị riêng "Trả nợ gốc" trong báo cáo dòng tiền.

------------------------------------------------------------------------

## 6. Quy tắc hạch toán và chống ghi nhận trùng

  -----------------------------------------------------------------------
  Sự kiện           Chi tiêu          Dòng tiền         Nợ
  ----------------- ----------------- ----------------- -----------------
  Mua hàng tiền mặt Tăng              Tiền mặt giảm     Không đổi

  Mua hàng bằng     Tăng              Ngân hàng giảm    Không đổi
  ngân hàng                                             

  Mua hàng bằng thẻ Tăng              Không đổi         Nợ thẻ tăng
  tín dụng                                              

  Thanh toán thẻ    Không tăng chi    Ngân hàng giảm    Nợ thẻ giảm
                    tiêu tiêu dùng                      

  Trả gốc vay       Không tăng chi    Ngân hàng giảm    Nợ vay giảm
                    phí tiêu dùng                       

  Trả lãi vay       Chi phí tài chính Ngân hàng giảm    Có thể giảm khoản
                    tăng                                lãi phải trả

  Nhận khoản vay    Không phải thu    Tài khoản nhận    Nợ vay tăng
                    nhập              tăng              

  Chuyển tiền nội   Không đổi         Tài khoản nguồn   Không đổi
  bộ                                  giảm, đích tăng   
  -----------------------------------------------------------------------

Các nghiệp vụ phải được thực hiện trong database transaction để tránh
cập nhật lệch giữa giao dịch chi, số dư tài khoản và dư nợ.

------------------------------------------------------------------------

## 7. AI đọc hóa đơn bằng Ollama

### 7.1. Mục tiêu

Cho phép người dùng: - Chụp ảnh hóa đơn bằng camera điện thoại. - Upload
ảnh từ thiết bị. - Dán ảnh từ clipboard. - Upload PDF. - Nhập/dán nội
dung văn bản. - Đọc biên lai chuyển khoản, hóa đơn mua sắm, hóa đơn
điện/nước và chứng từ thanh toán.

### 7.2. Quy trình

1.  Người dùng tải chứng từ lên.
2.  Laravel lưu file gốc ở vùng lưu trữ riêng tư.
3.  Tạo job xử lý nền.
4.  Laravel gửi ảnh và prompt đến Ollama Vision.
5.  AI trả về dữ liệu có cấu trúc JSON.
6.  Backend validate dữ liệu và tính toán lại các tổng tiền khi có thể.
7.  Hiển thị màn hình xem trước để người dùng sửa/xác nhận.
8.  Chỉ sau khi xác nhận mới tạo giao dịch tài chính.
9.  Liên kết giao dịch với chứng từ gốc và lưu kết quả AI.

### 7.3. Dữ liệu AI cần trích xuất

-   Loại chứng từ
-   Tên cửa hàng/người nhận
-   Mã giao dịch hoặc số hóa đơn
-   Ngày giờ
-   Tổng tiền
-   Thuế/phí/giảm giá nếu có
-   Danh sách mặt hàng (nếu đọc được)
-   Số lượng, đơn giá, thành tiền
-   Phương thức thanh toán
-   Tài khoản/thẻ liên quan nếu có thể xác định
-   Danh mục chi đề xuất
-   Mức độ tin cậy hoặc cảnh báo trường không đọc rõ

Ví dụ JSON:

``` json
{
  "document_type": "expense_receipt",
  "merchant": "Example Store",
  "transaction_date": "2026-12-02",
  "currency": "VND",
  "total_amount": 1250000,
  "payment_method": "credit_card",
  "items": [
    {
      "name": "Thực phẩm",
      "quantity": 1,
      "unit_price": 250000,
      "amount": 250000,
      "suggested_category": "Ăn uống"
    }
  ],
  "suggested_category": "Chi tiêu",
  "warnings": []
}
```

Đây chỉ là cấu trúc minh họa. Model không được tự suy đoán dữ liệu bị
mờ; trường không đọc được phải trả `null` hoặc cảnh báo.

### 7.4. Kiến trúc AI

-   Laravel là nơi quản lý nghiệp vụ, xác thực và lưu dữ liệu.
-   Ollama là dịch vụ inference nội bộ.
-   Giao tiếp qua API nội bộ, không expose Ollama trực tiếp ra Internet.
-   Dùng queue để xử lý ảnh/PDF không đồng bộ.
-   Có timeout, retry giới hạn và trạng thái lỗi.
-   Có thể dùng OCR chuyên dụng kết hợp Vision model nếu kết quả hóa đơn
    tiếng Việt chưa đủ chính xác.
-   Model gợi ý ban đầu: Qwen2.5-VL 7B quantized hoặc model Vision tương
    thích Ollama; cần benchmark trên hóa đơn thực tế và phần cứng triển
    khai trước khi chốt.

### 7.5. Chống trùng

Có thể kiểm tra trùng dựa trên: - Mã hóa đơn/mã giao dịch - Nhà cung
cấp - Ngày giao dịch - Tổng tiền - Hash file

Không tự động loại bỏ giao dịch chỉ vì trùng số tiền/ngày; cần cảnh báo
để người dùng xác nhận.

------------------------------------------------------------------------

## 8. Database schema đề xuất

Đây là schema logic ban đầu; Developer cần chuẩn hóa kiểu dữ liệu,
index, foreign key và migration trước khi triển khai.

### 8.1. Bảng nền tảng

  Table               Mục đích              Trường chính gợi ý
  ------------------- --------------------- --------------------------------
  `families`          Nhóm gia đình         id, name, base_currency
  `users`             Người dùng            Laravel users
  `family_members`    Thành viên gia đình   family_id, user_id, role
  `finance_periods`   Kỳ tài chính          family_id, year, month, status

### 8.2. Danh mục và ngân sách

  Table                  Mục đích
  ---------------------- ------------------------------------
  `expense_categories`   Danh mục chi
  `income_categories`    Danh mục thu
  `expense_budgets`      Dự kiến chi theo danh mục/kỳ
  `income_budgets`       Dự kiến thu theo danh mục/kỳ
  `remaining_items`      Danh mục còn lại do người dùng tạo
  `remaining_records`    Dự kiến/thực tế còn lại theo kỳ

Trường ngân sách gợi ý: - id - family_id - finance_period_id -
category_id - planned_amount - adjustment_amount (nếu cần) - note -
created_by

Thực tế nên được tổng hợp từ giao dịch đã xác nhận. Nếu cần điều chỉnh
thực tế thủ công, tạo bảng adjustment riêng và hiển thị rõ phần điều
chỉnh.

### 8.3. Giao dịch và tài khoản

  Table                     Mục đích
  ------------------------- -----------------------------------
  `financial_accounts`      Tiền mặt, ngân hàng, ví điện tử
  `expense_transactions`    Giao dịch chi
  `income_transactions`     Giao dịch thu
  `account_transactions`    Sổ cái biến động số dư tài khoản
  `transaction_transfers`   Chuyển tiền nội bộ (nếu cần tách)

Gợi ý `expense_transactions`: - id, family_id, expense_category_id -
transaction_date - description - amount, currency - payment_method -
financial_account_id (nullable) - credit_card_id (nullable) -
document_id (nullable) - status - created_by, confirmed_at

Gợi ý `income_transactions`: - id, family_id, income_category_id -
transaction_date - description - amount, currency -
financial_account_id - status - created_by, confirmed_at

Nên có một cơ chế ledger nhất quán để cập nhật số dư. Không nên vừa cập
nhật số dư trực tiếp vừa cộng ledger theo cách có thể làm tăng/giảm hai
lần.

### 8.4. Tài sản

  Table                  Mục đích
  ---------------------- --------------------------------------
  `assets`               Danh mục tài sản
  `asset_valuations`     Lịch sử định giá
  `asset_transactions`   Mua/bán/tăng/giảm số lượng (nếu cần)

`assets` gợi ý: - id, family_id, name, asset_type - unit - quantity -
original_unit_price - current_unit_price - currency - acquired_at -
status

`asset_valuations` gợi ý: - asset_id - valuation_date - quantity -
unit_price - total_value - note

### 8.5. Thẻ tín dụng

  Table                           Mục đích
  ------------------------------- ----------------------------------
  `credit_cards`                  Thông tin thẻ
  `credit_card_transactions`      Giao dịch tăng/giảm dư nợ
  `credit_card_statements`        Sao kê
  `credit_card_statement_items`   Giao dịch thuộc sao kê (nếu cần)
  `credit_card_payments`          Thanh toán sao kê/thẻ

`credit_cards`: - id, family_id, bank_name, card_name - network,
last_four_digits - credit_limit - statement_day - due_day hoặc
due_rule - interest_rate - status

`credit_card_transactions`: - id, credit_card_id, expense_transaction_id
(nullable) - transaction_date, description - transaction_type (purchase,
fee, interest, refund, adjustment, payment) - amount - status -
external_reference

`credit_card_statements`: - id, credit_card_id - period_start,
period_end - statement_date, due_date - statement_amount, minimum_due -
status

`credit_card_payments`: - id, credit_card_id, statement_id (nullable) -
financial_account_id - payment_date, amount - status, note

Nếu cho phép một khoản thanh toán phân bổ cho nhiều sao kê, nên dùng
bảng liên kết `credit_card_payment_allocations` thay vì gắn cứng một
`statement_id` vào payment.

### 8.6. Khoản vay và nghĩa vụ phải trả

  Table                             Mục đích
  --------------------------------- ----------------------------
  `liabilities`                     Khoản vay/nghĩa vụ nợ
  `liability_schedules`             Lịch trả nợ dự kiến
  `liability_payments`              Thanh toán thực tế
  `liability_payment_allocations`   Phân bổ gốc/lãi/phí cho kỳ

`liabilities`: - id, family_id, name, lender - original_principal,
outstanding_principal - annual_interest_rate - interest_type -
repayment_method - start_date, end_date - payment_day - status

`liability_schedules`: - id, liability_id - due_date -
planned_principal - planned_interest - planned_fee - planned_total -
status

`liability_payments`: - id, liability_id, financial_account_id -
payment_date - principal_paid - interest_paid - fee_paid - total_paid -
note

Không nên lưu một trường "thực tế" duy nhất nếu cần theo dõi chính xác
phần gốc/lãi/phí.

### 8.7. Chứng từ và AI

  ---------------------------------------------------------------------
  Table                              Mục đích
  ---------------------------------- ----------------------------------
  `documents`                        File hóa đơn/biên lai

  `ai_extractions`                   Kết quả nhận diện AI

  `document_transaction_links`       Liên kết chứng từ với giao dịch
                                     (nếu một chứng từ có nhiều giao
                                     dịch)
  ---------------------------------------------------------------------

`documents`: - id, family_id, storage_path - original_filename,
mime_type, file_size - file_hash - uploaded_by - status

`ai_extractions`: - id, document_id - model_name, prompt_version -
extracted_json - confidence/warnings (nếu model hoặc backend cung cấp) -
status (pending, processing, review, confirmed, failed) - reviewed_by,
reviewed_at

Lưu ý bảo mật: đường dẫn file không được public; chỉ tải qua route đã
xác thực quyền thành viên gia đình.

------------------------------------------------------------------------

## 9. Báo cáo và công thức

### 9.1. Báo cáo thu chi

-   Thu thực tế = Tổng giao dịch thu đã xác nhận trong kỳ.
-   Chi thực tế = Tổng giao dịch chi đã xác nhận trong kỳ.
-   Chênh lệch ngân sách chi = Chi thực tế - Chi dự kiến.
-   Chênh lệch ngân sách thu = Thu thực tế - Thu dự kiến.

Cần tách báo cáo: - Chi phí tiêu dùng. - Chi phí tài chính (lãi, phí). -
Trả nợ gốc. - Dòng tiền ra. - Thanh toán thẻ tín dụng.

### 9.2. Báo cáo dòng tiền

-   Dòng tiền vào = Tổng khoản tiền thực nhận vào tài khoản.
-   Dòng tiền ra = Tổng khoản tiền thực chi từ tài khoản.
-   Dòng tiền thuần = Dòng tiền vào - Dòng tiền ra.

Không tính giao dịch mua bằng thẻ là dòng tiền ra tại thời điểm mua.
Dòng tiền ra xảy ra khi thanh toán thẻ.

### 9.3. Báo cáo tài sản ròng

-   Tổng tài sản = Tổng giá trị các tài sản được đưa vào phạm vi báo
    cáo.
-   Tổng nợ = Dư nợ thẻ + dư nợ khoản vay + các nghĩa vụ nợ khác.
-   Tài sản ròng = Tổng tài sản - Tổng nợ.

Cần tránh cộng trùng số dư tài khoản ngân hàng vừa là
`financial_accounts` vừa là một tài sản tiền gửi. Chọn một nguồn dữ liệu
chuẩn và quy định cách tổng hợp.

------------------------------------------------------------------------

## 10. Màn hình đề xuất

1.  Đăng nhập và chọn gia đình.
2.  Dashboard theo tháng.
3.  Danh sách/chi tiết giao dịch chi.
4.  Ngân sách chi theo danh mục.
5.  Danh sách/chi tiết giao dịch thu.
6.  Ngân sách thu theo danh mục.
7.  Danh sách tài sản và lịch sử định giá.
8.  Danh sách mục còn lại và nhập dự kiến/thực tế.
9.  Danh sách tài khoản tiền và lịch sử dòng tiền.
10. Danh sách thẻ tín dụng.
11. Chi tiết thẻ, giao dịch và sao kê.
12. Ghi nhận thanh toán thẻ.
13. Danh sách khoản vay.
14. Chi tiết khoản vay và lịch trả nợ.
15. Upload chứng từ và màn hình AI review.
16. Báo cáo tháng/năm.
17. Quản lý danh mục và thành viên.

### UX quan trọng

-   Ưu tiên thao tác nhập giao dịch nhanh trên điện thoại.
-   Có nút thêm giao dịch nổi bật.
-   Cho phép chụp hóa đơn ngay từ màn hình thêm chi.
-   Hiển thị rõ phương thức thanh toán.
-   Khi chọn thẻ tín dụng, giải thích "Chi tiêu được ghi nhận ngay; tiền
    tài khoản chưa bị trừ".
-   Khi thanh toán thẻ, cảnh báo đây là thanh toán nợ, không phải chi
    tiêu mới.
-   Có bộ lọc theo tháng, danh mục, tài khoản, thẻ và trạng thái.
-   Các giá trị tiền tệ hiển thị theo định dạng Việt Nam; lưu database
    bằng DECIMAL, không dùng FLOAT.

------------------------------------------------------------------------

## 11. Công nghệ và kiến trúc triển khai

### Backend

-   Laravel.
-   MySQL.
-   Laravel Queue cho tác vụ AI và xử lý file.
-   Scheduler cho nhắc hạn thanh toán và tác vụ định kỳ.
-   Policy/Gate để kiểm soát quyền truy cập theo gia đình.

### Frontend

-   Blade + Livewire 3.
-   Tailwind CSS.
-   Chart.js cho biểu đồ.
-   Responsive/PWA.

### AI

-   Ollama chạy trên máy chủ nội bộ.
-   Model Vision được benchmark trước khi chọn chính thức.
-   Laravel gọi Ollama qua HTTP API nội bộ.
-   Không public Ollama port ra Internet.
-   Ảnh và chứng từ được lưu private.

### Bảo mật

-   Mọi dữ liệu truy vấn phải scope theo `family_id`.
-   Kiểm tra quyền ở backend, không chỉ ẩn nút trên frontend.
-   Validate MIME type, dung lượng và nội dung file.
-   Không thực thi file upload.
-   Không lưu CVV/PIN/mật khẩu ngân hàng/số thẻ đầy đủ.
-   Sao lưu database và file chứng từ.
-   Ghi log các thao tác tài chính quan trọng.
-   Dùng HTTPS khi truy cập từ Internet.

------------------------------------------------------------------------

## 12. Lộ trình phát triển đề xuất

### Phase 1 -- Nền tảng tài chính

-   Đăng nhập, gia đình, thành viên.
-   Kỳ tài chính.
-   Danh mục thu/chi.
-   Ngân sách dự kiến.
-   Giao dịch thu/chi.
-   Mục còn lại nhập độc lập.
-   Dashboard cơ bản.

### Phase 2 -- Tài khoản, thẻ và khoản vay

-   Tài khoản tiền và ledger.
-   Thẻ tín dụng.
-   Sao kê và thanh toán một phần/toàn bộ.
-   Khoản vay và lịch trả nợ.
-   Báo cáo dòng tiền và nợ.

### Phase 3 -- Tài sản và báo cáo nâng cao

-   Tài sản/tích lũy.
-   Lịch sử định giá.
-   Lãi/lỗ.
-   Tài sản ròng.
-   So sánh tháng/năm.

### Phase 4 -- AI hóa đơn

-   Upload/chụp ảnh/PDF.
-   Queue xử lý.
-   Ollama Vision.
-   Màn hình kiểm tra kết quả.
-   Xác nhận tạo giao dịch.
-   Chống trùng và theo dõi lỗi.

Có thể triển khai AI sớm hơn nếu đây là chức năng ưu tiên, nhưng không
nên để AI làm chậm việc hoàn thiện quy tắc hạch toán tài chính.

------------------------------------------------------------------------

## 13. Tiêu chí nghiệm thu quan trọng

1.  Một giao dịch mua bằng thẻ tín dụng làm tăng chi tiêu và dư nợ thẻ,
    nhưng không làm giảm số dư ngân hàng.
2.  Thanh toán thẻ làm giảm số dư tài khoản và dư nợ thẻ, không làm tăng
    chi tiêu tiêu dùng lần thứ hai.
3.  Thanh toán một phần sao kê cập nhật chính xác số còn phải trả.
4.  Giao dịch sau ngày chốt sao kê được đưa vào đúng kỳ tiếp theo theo
    quy tắc của thẻ.
5.  Trả gốc vay làm giảm dư nợ gốc và dòng tiền; không bị tính nhầm
    thành chi phí tiêu dùng.
6.  Tiền lãi/phí vay được ghi nhận là chi phí tài chính.
7.  Còn lại dự kiến/thực tế có thể nhập độc lập và không bị hệ thống tự
    ghi đè.
8.  Chi/Thu thực tế không bị cộng trùng giữa tổng nhập tay và giao dịch
    chi tiết.
9.  AI chỉ tạo giao dịch sau khi người dùng xác nhận.
10. Một chứng từ hoặc giao dịch có dấu hiệu trùng phải được cảnh báo.
11. Người dùng gia đình A không thể truy cập dữ liệu gia đình B.
12. Số dư, dư nợ và các nghiệp vụ liên quan được cập nhật nhất quán
    trong database transaction.

------------------------------------------------------------------------

## 14. Các quyết định cần xác nhận trước khi code

Các điểm sau cần BA/Product Owner xác nhận:

1.  **Người dùng:** Một tài khoản chung hay mỗi thành viên có tài khoản
    riêng?
2.  **Chi tiêu:** Số thực tế được tổng hợp hoàn toàn từ giao dịch hay có
    cho phép điều chỉnh thủ công?
3.  **Tài khoản tiền:** Có cần quản lý số dư tiền mặt và từng tài khoản
    ngân hàng không?
4.  **Thẻ tín dụng:** Có cần tự động tạo sao kê theo ngày chốt hay người
    dùng nhập sao kê thủ công ở phiên bản đầu?
5.  **Khoản vay:** Nhập lịch trả nợ từ ngân hàng hay hệ thống tự tính
    lịch?
6.  **Tài sản:** Có cần theo dõi giao dịch mua/bán và số lượng hay chỉ
    cần nhập giá trị hiện tại?
7.  **AI:** Có cần đọc chi tiết từng sản phẩm trên hóa đơn hay chỉ cần
    nhận diện nhà cung cấp, ngày và tổng tiền ở MVP?

------------------------------------------------------------------------

## 15. Ghi chú cho Developer

-   Đây là tài liệu yêu cầu và thiết kế logic ban đầu, chưa phải
    migration cuối cùng.
-   Trước khi code, cần thống nhất các quyết định ở mục 14.
-   Ưu tiên xây dựng nghiệp vụ ledger và quy tắc chống ghi nhận trùng
    trước khi làm dashboard.
-   Dùng `DECIMAL(18,2)` hoặc precision phù hợp cho số tiền; không dùng
    kiểu floating point.
-   Lưu timestamp theo chuẩn thống nhất; hiển thị theo múi giờ
    `Asia/Ho_Chi_Minh`.
-   Các giao dịch tài chính cần hỗ trợ trạng thái, soft delete hoặc
    reversal phù hợp.
-   Tất cả thao tác cập nhật nhiều bảng liên quan phải dùng database
    transaction.
-   Các báo cáo phải xác định rõ đang hiển thị chi phí, dòng tiền, dư nợ
    hay tài sản; không gộp các khái niệm này thành một con số không có
    định nghĩa.

------------------------------------------------------------------------

## 16. Bổ sung chi tiết: Quản lý khoản vay ngân hàng và kế hoạch trả nợ

### 16.1. Mục tiêu

Module khoản vay ngân hàng cần quản lý được toàn bộ vòng đời khoản vay,
bao gồm: - Thông tin hợp đồng vay. - Dư nợ gốc và lãi suất. - Kế hoạch
trả nợ theo từng kỳ. - Số tiền gốc/lãi dự kiến và thực tế. - Thanh toán
đúng hạn, thanh toán thiếu hoặc thanh toán thừa. - Tất toán trước hạn
một phần. - Tất toán toàn bộ trước hạn. - Chỉnh sửa thủ công các thông
số/kỳ trả nợ. - Nút **"Tính toán lại"** để hệ thống tính lại kế hoạch
trả nợ dựa trên thông tin mới. - Xem trước kết quả thay đổi trước khi
lưu chính thức.

### 16.2. Thông tin khoản vay

Các trường cần có:

  -----------------------------------------------------------------------
  Trường                              Mô tả
  ----------------------------------- -----------------------------------
  Tên khoản vay                       Ví dụ: Vay mua nhà, vay mua xe

  Ngân hàng                           Tên ngân hàng cho vay

  Mã hợp đồng                         Không bắt buộc; cần bảo vệ dữ liệu

  Ngày giải ngân                      Ngày nhận khoản vay

  Số tiền vay ban đầu                 Số tiền gốc ban đầu

  Dư nợ gốc hiện tại                  Dư nợ gốc tại ngày cập nhật

  Ngày bắt đầu trả nợ                 Ngày bắt đầu kỳ trả đầu tiên

  Ngày kết thúc dự kiến               Ngày kết thúc khoản vay theo kế
                                      hoạch hiện tại

  Lãi suất                            Lãi suất hiện hành

  Loại lãi suất                       Cố định hoặc thả nổi

  Phương pháp tính lãi                Dư nợ giảm dần, dư nợ ban đầu hoặc
                                      phương pháp khác

  Phương thức trả gốc                 Gốc đều, tổng gốc+lãi đều
                                      (annuity), lịch tùy chỉnh

  Chu kỳ trả nợ                       Hàng tháng hoặc chu kỳ khác

  Ngày thanh toán                     Ngày đến hạn hàng kỳ

  Phí trả nợ trước hạn                Tỷ lệ hoặc số tiền, có thể thay đổi
                                      theo thời gian

  Trạng thái                          Đang vay, đã tất toán, tạm ngừng,
                                      đã đóng
  -----------------------------------------------------------------------

Không giả định mọi ngân hàng đều dùng cùng một công thức. Cho phép nhập
lịch trả nợ chính thức từ ngân hàng để làm nguồn dữ liệu chuẩn nếu công
thức thực tế khác cách tính của hệ thống.

### 16.3. Phương thức tính lịch trả nợ

Hỗ trợ tối thiểu các phương thức:

1.  **Gốc trả đều, lãi tính trên dư nợ giảm dần**
    -   Gốc dự kiến mỗi kỳ = Dư nợ gốc tại đầu lịch / số kỳ còn lại (có
        điều chỉnh kỳ cuối do làm tròn).
    -   Lãi kỳ = Dư nợ gốc thực tế đầu kỳ × lãi suất áp dụng × số ngày
        tính lãi / cơ sở ngày của hợp đồng.
    -   Tổng trả kỳ = Gốc + Lãi + Phí.
2.  **Trả tổng gốc và lãi đều (annuity)**
    -   Khoản thanh toán định kỳ được tính theo lãi suất/kỳ và số kỳ còn
        lại.
    -   Phần gốc = Khoản trả định kỳ - phần lãi kỳ.
    -   Cần quy định rõ cách xử lý kỳ đầu/kỳ cuối và quy tắc làm tròn.
3.  **Lịch trả nợ tùy chỉnh**
    -   Người dùng nhập gốc/lãi dự kiến cho từng kỳ.
    -   Dùng khi ngân hàng cung cấp bảng lịch trả nợ riêng hoặc khoản
        vay có điều kiện đặc biệt.
4.  **Nhập lịch từ ngân hàng**
    -   Cho phép nhập thủ công hoặc import CSV/XLSX ở giai đoạn sau.
    -   Lịch ngân hàng có thể được đánh dấu là nguồn chính thức.
    -   Khi người dùng nhấn tính toán lại, cần cảnh báo nếu thao tác sẽ
        thay thế lịch nhập từ ngân hàng.

Công thức lãi phải cấu hình được: - Actual/365, Actual/360 hoặc quy tắc
khác. - Lãi suất năm hoặc lãi suất kỳ. - Ngày bắt đầu/kết thúc tính
lãi. - Lãi suất thay đổi theo từng giai đoạn. - Quy tắc tính ngày của
ngân hàng.

Nếu chưa biết quy tắc hợp đồng, ứng dụng phải hiển thị đây là số dự kiến
và cho phép người dùng sửa theo sao kê/lịch ngân hàng; không khẳng định
số tính toán là số tiền ngân hàng chắc chắn thu.

### 16.4. Kế hoạch trả nợ theo tháng

Mỗi khoản vay có màn hình lịch trả nợ dạng bảng:

  --------------------------------------------------------------------------------
  Kỳ        Ngày đến hạn    Gốc dự    Lãi dự   Tổng dự  Gốc thực  Lãi thực Trạng
                              kiến      kiến      kiến        tế        tế thái
  --------- ------------ --------- --------- --------- --------- --------- -------
  01/2027   16/01/2027         ...       ...       ...       ...       ... Chưa
                                                                           trả

  02/2027   16/02/2027         ...       ...       ...       ...       ... Chưa
                                                                           trả
  --------------------------------------------------------------------------------

Thông tin bổ sung trong chi tiết từng kỳ: - Dư nợ gốc đầu kỳ. - Lãi suất
kỳ. - Số ngày tính lãi. - Gốc dự kiến. - Lãi dự kiến. - Phí dự kiến. -
Tổng dự kiến. - Gốc thực tế. - Lãi thực tế. - Phí thực tế. - Ngày thanh
toán thực tế. - Dư nợ gốc cuối kỳ. - Ghi chú và chứng từ thanh toán.

Cho phép mở một kỳ để chỉnh sửa thủ công, đánh dấu đã thanh toán hoặc
ghi nhận thanh toán một phần.

### 16.5. Tất toán trước hạn một phần

Đây là nghiệp vụ riêng, không được xem như khoản trả góp định kỳ thông
thường.

Khi người dùng chọn **"Tất toán trước hạn một phần"**, hiển thị form
gồm:

-   Khoản vay.
-   Ngày trả trước.
-   Số tiền trả trước.
-   Tài khoản dùng để thanh toán.
-   Phí trả nợ trước hạn.
-   Ghi chú/chứng từ.
-   Cách áp dụng số tiền trả trước:
    -   **Giảm số tiền trả hàng tháng, giữ nguyên thời hạn vay.**
    -   **Giữ số tiền trả hàng tháng, rút ngắn thời hạn vay.**
    -   **Tùy chỉnh lịch trả nợ thủ công.**

Quy tắc xử lý: 1. Xác định dư nợ gốc tại ngày trả trước, sau khi áp dụng
các khoản thanh toán đã xác nhận đến ngày đó. 2. Số tiền trả trước được
phân bổ vào gốc theo quy tắc hợp đồng. 3. Không mặc định toàn bộ số tiền
người dùng chuyển cho ngân hàng đều giảm gốc; cần tách phí, lãi còn phải
trả và phần thực sự được ngân hàng ghi giảm gốc. 4. Dư nợ gốc mới = Dư
nợ gốc trước trả trước - phần gốc trả trước. 5. Tính phí trả nợ trước
hạn theo cấu hình hoặc nhập số thực tế từ ngân hàng. 6. Tạo sự kiện trả
nợ trước hạn và lưu lịch sử. 7. Tạo bản xem trước lịch trả nợ mới. 8.
Chỉ cập nhật lịch mới khi người dùng xác nhận.

Ví dụ minh họa: - Dư nợ gốc trước trả trước: 800.000.000 VND. - Số tiền
ngân hàng xác nhận giảm gốc: 100.000.000 VND. - Dư nợ gốc sau trả trước:
700.000.000 VND. - Phí trả trước: 1.000.000 VND. - Tổng dòng tiền thanh
toán: 101.000.000 VND (chưa tính khoản lãi đến ngày thanh toán nếu có).

Ví dụ này chỉ minh họa cách phân tách gốc và phí; số thực tế phải theo
xác nhận của ngân hàng.

#### Phương án A -- Giảm số tiền trả hàng tháng

-   Giữ nguyên ngày kết thúc/kỳ hạn còn lại.
-   Tính lại gốc/lãi của các kỳ tương lai theo dư nợ gốc mới.
-   Mức trả hàng tháng dự kiến giảm.
-   Không thay đổi các kỳ đã thanh toán hoặc kỳ đã khóa.

#### Phương án B -- Rút ngắn thời hạn vay

-   Giữ mức thanh toán định kỳ theo lựa chọn người dùng hoặc theo quy
    tắc ngân hàng.
-   Tính lại lịch gốc/lãi từ dư nợ mới.
-   Số kỳ còn lại giảm hoặc ngày kết thúc được đẩy sớm hơn.
-   Kỳ cuối có thể có số tiền khác các kỳ trước.

#### Phương án C -- Tùy chỉnh

-   Cho phép người dùng chỉnh sửa thủ công gốc/lãi hoặc ngày đến hạn
    từng kỳ sau khi hệ thống tạo lịch.
-   Phải đánh dấu lịch là "Tùy chỉnh".
-   Khi tính lại tự động, phải cảnh báo các giá trị tùy chỉnh sẽ bị thay
    thế hoặc yêu cầu người dùng chọn giữ lại.

### 16.6. Nút "Tính toán lại"

Màn hình chi tiết khoản vay cần có nút **"Tính toán lại"**.

Nút này dùng sau khi người dùng thay đổi một hoặc nhiều thông tin: - Dư
nợ gốc hiện tại. - Lãi suất. - Ngày bắt đầu tính lại. - Số kỳ còn lại. -
Ngày kết thúc. - Phương thức trả nợ. - Số tiền tất toán trước hạn một
phần. - Lựa chọn giảm tiền trả hàng tháng hoặc rút ngắn thời hạn.

Quy trình UX:

1.  Người dùng sửa thông tin khoản vay hoặc nhập sự kiện trả trước.
2.  Nhấn **"Tính toán lại"**.
3.  Backend kiểm tra dữ liệu đầu vào.
4.  Hệ thống tạo lịch trả nợ mới ở chế độ preview, chưa ghi đè lịch đang
    áp dụng.
5.  Hiển thị so sánh lịch cũ và lịch mới.
6.  Người dùng kiểm tra tổng gốc, tổng lãi, khoản thanh toán từng kỳ,
    ngày kết thúc và phí.
7.  Người dùng nhấn **"Xác nhận áp dụng"** để lưu lịch mới.
8.  Hệ thống lưu phiên bản lịch cũ vào lịch sử và áp dụng phiên bản mới.

Không được tự động ghi đè lịch trả nợ đang sử dụng ngay khi người dùng
nhấn "Tính toán lại". Cần có bước preview và xác nhận.

#### Nội dung so sánh trước/sau

  Chỉ tiêu                        Lịch hiện tại   Lịch mới
  ----------------------------- --------------- ----------
  Dư nợ gốc tại ngày tính lại               ...        ...
  Khoản trả hàng tháng                      ...        ...
  Tổng lãi còn lại dự kiến                  ...        ...
  Số kỳ còn lại                             ...        ...
  Ngày kết thúc dự kiến                     ...        ...
  Phí trả trước hạn                         ...        ...

Có thể hiển thị thêm: - Số tiền lãi dự kiến tiết kiệm. - Số tháng rút
ngắn. - Mức giảm số tiền phải trả mỗi tháng.

Các con số tiết kiệm chỉ là ước tính dựa trên giả định và cấu hình lãi
suất; cần ghi rõ giả định.

### 16.7. Chỉnh sửa thủ công kế hoạch trả nợ

Developer cần hỗ trợ hai cấp chỉnh sửa:

**Cấp khoản vay** - Sửa lãi suất. - Sửa dư nợ gốc. - Sửa ngày bắt
đầu/kết thúc. - Sửa phương thức trả nợ. - Sửa ngày đến hạn. - Sau khi
sửa, người dùng chủ động nhấn "Tính toán lại".

**Cấp từng kỳ** - Sửa gốc dự kiến. - Sửa lãi dự kiến. - Sửa phí. - Sửa
ngày đến hạn. - Ghi chú lý do chỉnh sửa.

Mỗi thay đổi thủ công cần lưu: - Giá trị trước khi sửa. - Giá trị sau
khi sửa. - Người sửa. - Thời gian sửa. - Lý do sửa (khuyến nghị bắt buộc
với thay đổi số tiền). - Trạng thái: thủ công/tự động tính.

Khi tính lại: - Không thay đổi các kỳ đã thanh toán/đã khóa. - Tính lại
các kỳ tương lai chưa thanh toán. - Với kỳ đang thanh toán một phần,
phải có quy tắc xử lý rõ ràng; mặc định không tự ghi đè, yêu cầu người
dùng xử lý hoặc khóa kỳ đó. - Nếu có lịch tùy chỉnh trong tương lai,
hiển thị cảnh báo và cho phép người dùng xem các dòng sẽ bị thay đổi.

### 16.8. Lịch sử phiên bản kế hoạch trả nợ

Nên có bảng lưu phiên bản lịch:

-   Phiên bản.
-   Ngày tạo.
-   Người thực hiện.
-   Lý do tính lại.
-   Dữ liệu đầu vào dùng để tính.
-   Phương thức trả nợ.
-   Kết quả lịch trả nợ.
-   Trạng thái: preview, applied, superseded, cancelled.

Mục đích: - Xem lịch trả nợ trước và sau khi tất toán trước hạn. - Biết
tại sao số tiền trả hàng tháng thay đổi. - Có thể đối chiếu lịch hệ
thống với lịch ngân hàng. - Hỗ trợ kiểm tra khi nhập sai thông tin.

Không xóa lịch sử phiên bản đã áp dụng.

### 16.9. Database bổ sung cho tính toán lại khoản vay

Bổ sung/điều chỉnh các bảng:

  -----------------------------------------------------------------------
  Table                               Mục đích
  ----------------------------------- -----------------------------------
  `loan_recalculation_versions`       Lưu từng phiên bản tính toán

  `loan_recalculation_inputs`         Lưu snapshot tham số đầu vào (nếu
                                      cần tách JSON)

  `loan_prepayments`                  Sự kiện trả gốc trước hạn

  `loan_schedule_versions`            Lịch trả nợ theo phiên bản

  `liability_schedules`               Các dòng lịch trả nợ của phiên bản
                                      hiện hành hoặc liên kết phiên bản
  -----------------------------------------------------------------------

Gợi ý `loan_prepayments`: - id - liability_id - payment_date -
principal_amount - interest_amount (nếu có) - fee_amount - total_paid -
financial_account_id - recalculation_method: reduce_payment,
reduce_term, custom - note - status - created_by - confirmed_at

Gợi ý `loan_recalculation_versions`: - id - liability_id -
version_number - effective_date - input_snapshot (JSON) -
calculation_method - recalculation_reason - total_remaining_interest -
projected_end_date - status - created_by - applied_at

Lưu ý: `liability_schedules` cần có `schedule_version_id` hoặc liên kết
tương đương để phân biệt lịch cũ và lịch mới. Không ghi đè lịch cũ đã áp
dụng.

### 16.10. Quy tắc hạch toán khi trả nợ trước hạn

Khi thực hiện trả trước: - Phần gốc trả trước: giảm dư nợ khoản vay. -
Phần lãi: ghi nhận chi phí tài chính. - Phí trả nợ trước hạn: ghi nhận
chi phí tài chính/phí ngân hàng. - Tổng tiền thanh toán: giảm số dư tài
khoản tiền. - Không ghi toàn bộ khoản trả trước thành chi tiêu tiêu
dùng. - Ghi nhận riêng sự kiện trả trước để làm căn cứ tính lại kế
hoạch.

Tất cả cập nhật liên quan đến khoản vay, lịch trả nợ, ledger tài khoản
và lịch sử thanh toán phải nằm trong database transaction khi áp dụng
chính thức.

### 16.11. Tiêu chí nghiệm thu bổ sung

1.  Tạo khoản vay và sinh được lịch trả nợ theo phương thức đã chọn.
2.  Có thể nhập hoặc chỉnh sửa thủ công thông số khoản vay.
3.  Nút "Tính toán lại" tạo preview, không ghi đè lịch hiện tại.
4.  Người dùng có thể so sánh lịch cũ và lịch mới trước khi áp dụng.
5.  Sau khi xác nhận, lịch mới được lưu thành phiên bản mới; lịch cũ vẫn
    tra cứu được.
6.  Tất toán trước hạn một phần cập nhật đúng phần gốc giảm và phí/lãi
    liên quan.
7.  Có thể chọn giảm tiền trả hàng tháng hoặc rút ngắn thời hạn.
8.  Các kỳ đã thanh toán không bị thay đổi khi tính lại.
9.  Các kỳ tương lai được tính lại dựa trên dư nợ, lãi suất và phương
    thức mới.
10. Nếu lịch ngân hàng khác lịch hệ thống, người dùng có thể chỉnh thủ
    công và lưu nguồn điều chỉnh.
11. Số tiền tính toán được làm tròn theo quy tắc tiền tệ và điều chỉnh
    kỳ cuối để tổng gốc không vượt dư nợ.
12. Không tạo trùng dòng tiền hoặc ghi nhận trả gốc thành chi tiêu tiêu
    dùng.
13. Có lịch sử ai đã sửa, tính lại và áp dụng phiên bản lịch nào.

### 16.12. Gợi ý giao diện khoản vay

Màn hình chi tiết khoản vay nên có các khu vực:

-   **Thông tin khoản vay:** ngân hàng, số tiền ban đầu, dư nợ hiện tại,
    lãi suất, ngày kết thúc.
-   **Kế hoạch trả nợ:** bảng các kỳ, dự kiến/thực tế.
-   **Lịch sử thanh toán:** các lần trả định kỳ.
-   **Tất toán trước hạn:** nút tạo sự kiện trả trước một phần/toàn bộ.
-   **Chỉnh sửa khoản vay:** form thông số và nút "Tính toán lại".
-   **Lịch sử tính toán:** các phiên bản kế hoạch và lý do thay đổi.

Các nút hành động chính: - `Chỉnh sửa thông tin` - `Tính toán lại` -
`Tất toán trước hạn một phần` - `Tất toán toàn bộ` -
`Ghi nhận thanh toán` - `Xem lịch sử tính toán`

------------------------------------------------------------------------

## 17. Quyết định nghiệp vụ cần xác nhận riêng cho khoản vay

Trước khi triển khai bộ máy tính toán, cần xác nhận:

1.  Có hỗ trợ cả gốc đều và tổng gốc+lãi đều không?
2.  Có cho phép nhập lãi suất thay đổi theo từng giai đoạn không?
3.  Khi trả trước một phần, mặc định chọn giảm tiền trả hàng tháng hay
    rút ngắn thời hạn? Khuyến nghị để người dùng chọn mỗi lần.
4.  Phí trả trước hạn nhập theo tỷ lệ hay số tiền thực tế ngân hàng
    thông báo? Khuyến nghị hỗ trợ cả hai.
5.  Có cần import bảng lịch trả nợ ngân hàng từ Excel không?
6.  Lịch trả nợ đã thanh toán có được khóa không? Khuyến nghị khóa và
    chỉ cho phép điều chỉnh bằng nghiệp vụ sửa/đảo có lưu lịch sử.

**Khuyến nghị triển khai:** Xây dựng bộ máy tính toán khoản vay thành
service độc lập trong Laravel (ví dụ `LoanScheduleCalculator`). Service
nhận snapshot thông số khoản vay, các lần thanh toán đã xác nhận và các
sự kiện trả trước; trả về lịch dự kiến mới. Không đặt công thức tính lãi
rải rác trong Controller hoặc Livewire Component.

------------------------------------------------------------------------

## 18. Yêu cầu bổ sung

### 18.1. Màn hình Dashboard

#### Thẻ chính (main card)

-   Đổi thẻ chính từ **Tài sản ròng** sang **Còn lại**.
-   Người dùng có thể nhấn vào thẻ **Còn lại** để nhập/cập nhật trực tiếp
    số tiền còn lại thực tế ngay trên Dashboard.

#### Bố cục tổng quan

-   Bỏ mục **Dòng tiền** khỏi Dashboard.
-   Đổi tên **Ngân sách** thành **Kế hoạch** trên toàn bộ giao diện.
-   Chia tổng quan thành 4 mục, mỗi mục hiển thị 3 chỉ số:

  Mục        Kế hoạch   Thực tế   Chênh lệch
  ---------- ---------- --------- ------------
  Thu        ✓          ✓         ✓
  Chi        ✓          ✓         ✓
  Còn lại    ✓          ✓         ✓
  Tích lũy   ✓          ✓         ✓

-   Giá trị **Kế hoạch** và **Thực tế** hiển thị rõ con số, tách thành 2
    dòng riêng biệt (không gộp chung một dòng hoặc chỉ hiển thị dạng %).
-   Mục **Chi**: nếu có hạng mục chi con thì hiển thị dạng danh sách cha –
    con (hạng mục cha tổng hợp từ các hạng mục con).

#### Ghi nhận thực tế bằng checkbox "Đã thanh toán"

-   Khoản thực tế **không** tự động phản ánh vào số tiền còn lại.
-   Mỗi khoản có thêm checkbox **Đã thanh toán**.
-   Khi người dùng tích chọn, hệ thống hiển thị hộp thoại xác nhận:
    *"Trừ số tiền này trực tiếp vào số tiền còn lại thực tế?"*
    -   **Đồng ý:** chuyển số tiền thực tế còn phải trả của khoản đó về
        0 đồng, trừ số tiền vào **Còn lại – Thực tế** và đánh dấu khoản
        là đã thanh toán.
    -   **Hủy:** bỏ tích checkbox, không thay đổi số liệu.

- Kế hoạch, thực tế hàng tháng sẽ được tính lũy kế của tháng trước đó
### 18.2. Khoản vay

-   Thay hiển thị **Số kỳ (tháng còn lại)** bằng **Ngày đáo hạn**.

### 18.3 Member:
- Các mục thu chi đều hiển thị thêm icon của member. 
- Dashboard cũng tách theo member và có tổng

## 19. Yêu cầu bổ sung 2:
- Có thể chỉnh sửa kế hoạch tiền còn, kế hoạch tích lũy của tháng trước. sau khi chinh sửa xong thì phản ánh vào kế hoạch tiếp theo
- Màn hình kế hoạch tích lũy hơi khó hiểu, hãy chỉnh lại
- Màn hình giao dịch: khi nhập thu, chi mới có thể chọn mục các cố định làm cha. chi phí giao dịch này sẽ đưa vào thực tế.
- Màn hình giao dịch: luôn hiển thị các mục đã có kế hoạch trong tháng.
- Kế hoạch thu: bug khi check vào đã thu thì không tự động gạch và check
- Có thể chỉnh sửa tất cả thông tin khoản vay. ngoài ra có thể nhập tháng thực tế hiện tại để tính toán lại khoản vay cho khớp với ngân hàng. các tháng trước đó sẽ xem như đã thanh toán, chỉ ghi nhận từ lúc tạo record
