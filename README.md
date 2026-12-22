# MEDORA

Ứng dụng Flutter đặt lịch khám cho phòng khám đa khoa, hỗ trợ Android và Web.

## Chạy ứng dụng

Cài Flutter SDK và Android Studio nếu muốn chạy Android. Mở thư mục dự án trong Terminal rồi chạy

```powershell
flutter pub get
flutter devices
flutter run -d <device-id>
```

Để mở máy ảo Android và chạy ứng dụng

```powershell
flutter emulators
flutter emulators --launch <emulator-id>
flutter run
```

Chạy Web bằng Edge

```powershell
flutter run -d edge
```

Ứng dụng sử dụng dự án Firebase đã liên kết. Các dịch vụ Firebase có hạn mức sử dụng theo gói hiện tại.

## Hướng dẫn sử dụng

### Bệnh nhân

1. Đăng nhập, mở **Đặt lịch**, chọn bản thân hoặc hồ sơ người thân.
2. Chọn chuyên khoa, gói khám nếu cần, nhập mã ưu đãi và chọn ngày giờ còn chỗ.
3. Chọn bác sĩ hoặc để hệ thống phân công, kiểm tra thông tin rồi xác nhận.
4. Mở **Lịch khám** để xem lịch hẹn và kết quả. Mở **Thông báo** để xem nhắc lịch và tùy chọn thông báo.
5. Trợ lý MEDORA hỗ trợ tra cứu dịch vụ. Khi muốn Gemini tóm tắt dữ liệu cá nhân, xem lại nội dung gửi và xác nhận.

### Doanh nghiệp

Trong luồng đặt lịch doanh nghiệp, nhập thông tin doanh nghiệp và danh sách nhân viên. Kiểm tra gói khám, chuyên khoa và giờ khám của từng người trước khi gửi yêu cầu.

### Bác sĩ

Mở khu vực bác sĩ để xem lịch hôm nay, tìm lịch sắp tới và cập nhật trạng thái lượt khám. Với lượt khám phù hợp, mở biểu mẫu kết quả, nhập nội dung và lưu. Bản nháp AI cần được bác sĩ kiểm tra trước khi lưu.

### Quản trị

Dashboard hiển thị số liệu và biểu đồ lịch hẹn. Dùng menu để quản lý lịch hẹn, bác sĩ, chuyên khoa, lịch trực, doanh nghiệp, gói khám và ưu đãi. Báo cáo vận hành hỗ trợ xem theo kỳ và xuất dữ liệu.

## Kiểm tra và build

```powershell
flutter analyze
flutter test
flutter build apk --release
flutter build web
```

APK thường nằm trong `build/app/outputs/flutter-apk/app-release.apk`. Bản Web nằm trong `build/web`.

Firebase Hosting có thể cập nhật bằng lệnh sau sau khi build Web

```powershell
firebase deploy --only hosting --project app-dat-lich-phong-kham
```

Phiên bản hiện tại dùng thông báo trong ứng dụng khi đang mở. Nhắc lịch không chạy nền khi ứng dụng đóng và không cần Cloud Functions. Khả năng sử dụng Firebase và Gemini phụ thuộc hạn mức dịch vụ.

Xem [báo cáo dự án](docs/bao-cao-du-an.md) để biết cấu trúc và phạm vi kiểm thử.
