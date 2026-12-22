# Báo cáo dự án MEDORA

## Mục tiêu

MEDORA hỗ trợ phòng khám tiếp nhận lịch khám, theo dõi lượt khám và quản lý dịch vụ trên Android và Web. Hệ thống phục vụ bệnh nhân, bác sĩ và nhân viên quản trị.

## Kiến trúc

Ứng dụng được xây dựng bằng Flutter và Dart. Firebase Authentication hỗ trợ đăng nhập, Cloud Firestore lưu dữ liệu và Firebase Hosting phục vụ bản Web. Trợ lý sử dụng Gemini qua Firebase AI Logic khi người dùng chọn bật và đồng ý gửi nội dung.

Các màn hình chính nằm trong `lib/main.dart`, `lib/doctor_dashboard.dart` và `lib/admin_dashboard.dart`. Mô hình dữ liệu nằm trong `lib/models`, các xử lý dùng chung nằm trong `lib/services` và widget dùng lại nằm trong `lib/widgets`.

## Luồng đặt lịch

1. Người dùng chọn người được khám, chuyên khoa, gói và thời gian.
2. Ứng dụng hiển thị bác sĩ có lịch trực và còn sức chứa.
3. Khi xác nhận, transaction đọc dữ liệu hiện tại, chọn bác sĩ và cập nhật số chỗ, số thứ tự, lịch hẹn và ưu đãi nếu có.
4. Giao diện hiển thị kết quả đặt lịch và trạng thái để người dùng theo dõi.

Luồng doanh nghiệp xử lý từng nhân viên và dùng chung cơ chế đặt lịch. Hồ sơ khám lưu kết quả theo lượt khám và hỗ trợ in phiếu.

## Các màn hình và báo cáo

- Bệnh nhân xem lịch, hồ sơ người thân, kết quả và thông báo.
- Bác sĩ xem lịch được giao, cập nhật trạng thái và nhập kết quả.
- Admin quản lý danh mục, lịch trực, ưu đãi và theo dõi chỉ số vận hành.
- Báo cáo tổng hợp theo thời gian, bác sĩ và chuyên khoa, hỗ trợ xuất dữ liệu.

## Kiểm thử

Thư mục `test` chứa kiểm thử mô hình, tính giá ưu đãi, số thứ tự, phân công bác sĩ, lịch doanh nghiệp, thông báo, báo cáo và widget. Chạy `flutter analyze` và `flutter test` để kiểm tra lại sau mỗi thay đổi.

Các kịch bản cần xác nhận trên môi trường chạy thực tế gồm đặt lịch đồng thời, kết quả sau khi đồng bộ, thông báo trên thiết bị và phản hồi Gemini. Kiểm thử đơn vị mô phỏng dữ liệu đầu vào và chưa xác nhận hành vi của dịch vụ trực tuyến.

## Kết quả Phase 15

`flutter analyze` hoàn tất không có lỗi. Cả 59 kiểm thử đều đạt. Bản Web đã build và triển khai tại https://app-dat-lich-phong-kham.web.app.

Build APK release chưa hoàn tất. Gradle báo lỗi khi CMake gọi trình biên dịch Android trên Windows với thông báo `The requested operation requires elevation`. Cần chạy lại `flutter build apk --release` khi bộ công cụ Android hoạt động trong phiên Windows phù hợp.

## Giới hạn và hướng phát triển

Thông báo nhắc lịch hiện được tạo trong ứng dụng khi mở. Phiên bản miễn phí chưa gửi nhắc lịch nền khi ứng dụng đóng. Gemini và Firebase phụ thuộc kết nối, hạn mức và cấu hình của dự án. Việc xác nhận trên thiết bị Android thực tế và với tài khoản phòng khám cần được thực hiện trước khi đưa vào sử dụng rộng rãi.
