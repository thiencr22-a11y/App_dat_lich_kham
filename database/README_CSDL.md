# Cơ Sở Dữ Liệu — Ứng Dụng Đặt Lịch Khám Phòng Khám Đa Khoa

Hệ thống sử dụng **Google Cloud Firestore (NoSQL Document Database)** kết hợp **Firebase Authentication** và **Firestore Security Rules** để lưu trữ, phân quyền và đảm bảo toàn vẹn dữ liệu nguyên tử (Atomic Transaction).

---

## 1. Thành phần trong thư mục Script CSDL

| Tệp | Mô tả |
|---|---|
| `firestore.rules` | Toàn bộ luật phân quyền (RBAC: `patient`, `doctor`, `admin`) và ràng buộc toàn vẹn dữ liệu (tránh đặt vượt chỗ, tránh đặt trùng giờ khác khoa, chặn đặt lịch quá khứ theo UTC+7, xác thực mã ưu đãi, đồng bộ lịch doanh nghiệp). |
| `seed_firestore.mjs` | Script Node.js khởi tạo cấu trúc và dữ liệu mẫu đầy đủ cho toàn bộ 14 collection và 2 subcollection. Chạy được trên **Firebase Emulator** hoặc **Firebase Project thật**. |
| `firestore_schema.json` | Mô tả chi tiết lược đồ (schema) định dạng JSON của toàn bộ các collection, kiểu dữ liệu, định dạng Document ID và quan hệ tham chiếu. |
| `README_CSDL.md` | Tài liệu mô tả cấu trúc CSDL và hướng dẫn chạy script khởi tạo. |

---

## 2. Sơ đồ quan hệ giữa các Collection (ERD Logic)

```mermaid
erDiagram
    users ||--o{ patient_profiles : "ownerId"
    users ||--o{ appointments : "patientId / bookedBy"
    users ||--o{ enterprise_bookings : "ownerId"
    users ||--o{ notifications : "userId"
    users |o--o| doctors : "doctorId (role=doctor)"

    specialties ||--o{ doctors : "specialtyId"
    doctors ||--|| doctor_private : "same docId"
    doctors ||--o{ doctor_schedules : "doctorId"
    doctor_schedules ||--o{ booked_slots : "doctorId + dateKey"

    exam_packages ||--o{ appointments : "examPackageId"
    promotions ||--o{ promotion_redemptions : "subcollection redemptions/{uid}"
    promotions ||--o{ appointments : "promotionId"

    enterprise_bookings ||--|{ enterprise_employees : "subcollection employees/{employeeId}"
    enterprise_employees |o--o| appointments : "appointmentId"

    appointments ||--|| patient_time_locks : "patientId_profileId_dateKey_time"
    appointments ||--o| visit_records : "same docId (recordId = appointmentId)"
```

---

## 3. Danh sách Collection & Subcollection (14 + 2)

| STT | Collection / Subcollection | Quy ước Document ID | Mục đích |
|---|---|---|---|
| 1 | `users/{uid}` | Firebase Auth UID | Lưu thông tin tài khoản, vai trò (`patient`, `doctor`, `admin`), liên kết `doctorId`, `fcmInstallationId`. |
| 2 | `patient_profiles/{profileId}` | Auto ID | Hồ sơ người thân do tài khoản bệnh nhân quản lý (riêng tư, chứa CCCD). |
| 3 | `specialties/{specialtyId}` | Slug / Auto ID | Danh mục chuyên khoa (Khoa Nội, Tim Mạch, Nhi Khoa, Da Liễu, ...). |
| 4 | `doctors/{doctorId}` | Auto / Custom ID | Hồ sơ công khai của bác sĩ (tên, chuyên khoa, chức danh, kinh nghiệm, học vấn). |
| 5 | `doctor_private/{doctorId}` | Trùng `doctorId` | Thông tin liên hệ riêng của bác sĩ (`phone`, `email`), chỉ Admin được đọc/ghi. |
| 6 | `doctor_schedules/{scheduleId}` | `{doctorId}_{YYYY-MM-DD}` | Lịch làm việc theo ngày của bác sĩ, khung giờ hợp lệ (`validSlots`), sức chứa mỗi khung giờ (`capacityPerSlot`). |
| 7 | `exam_packages/{packageId}` | Auto / Custom ID | Danh mục gói khám (tên, giá, thời lượng, danh mục hạng mục `includes`). |
| 8 | `promotions/{promotionId}` | Mã ưu đãi viết hoa (`KHAM10`, ...) | Chương trình khuyến mãi (% hoặc tiền cố định), giới hạn lượt dùng, thời gian hiệu lực. |
| 8a | `promotions/{promotionId}/redemptions/{uid}` | UID người dùng | Theo dõi số lượt sử dụng mã khuyến mãi theo từng tài khoản (`perUserLimit`). |
| 9 | `appointments/{appointmentId}` | Auto ID (cá nhân) hoặc `enterprise_{bookingId}_{employeeId}` | Lịch hẹn khám (cá nhân & doanh nghiệp), lưu snapshot gói khám, mã ưu đãi, số thứ tự `queueNumber`, trạng thái khám. |
| 10 | `booked_slots/{slotId}` | `{doctorId}_{YYYY-MM-DD}_{HH:MM}` | Quản lý sức chứa (`bookedCount` / `capacity`) và bộ đếm số thứ tự tăng đơn điệu (`nextQueueNumber`). |
| 11 | `patient_time_locks/{lockId}` | `{patientId}_{patientProfileId}_{YYYY-MM-DD}_{HH:MM}` | Khóa chống đặt trùng mốc thời gian ở 2 khoa/bác sĩ khác nhau cho cùng một người khám. |
| 12 | `enterprise_bookings/{bookingId}` | Auto ID | Thông tin đợt đăng ký khám sức khỏe doanh nghiệp (tên công ty, MST, người liên hệ). |
| 12a | `enterprise_bookings/{bookingId}/employees/{employeeId}` | Auto / Custom ID | Danh sách nhân viên thuộc đợt khám doanh nghiệp, trạng thái đặt lịch và đồng bộ `appointmentStatus`. |
| 13 | `notifications/{notificationId}` | Auto ID | Thông báo trong ứng dụng khi đặt lịch hoặc thay đổi trạng thái khám. |
| 14 | `visit_records/{recordId}` | Trùng `appointmentId` | Phiếu kết quả khám lâm sàng (chẩn đoán, kết luận, phác đồ điều trị, đơn thuốc, ngày tái khám). |

---

## 4. Hướng dẫn chạy Script khởi tạo CSDL (`seed_firestore.mjs`)

### Yêu cầu môi trường
- **Node.js** >= 20 (khuyến nghị Node.js 22 hoặc 24)
- **Firebase CLI** (`npm install -g firebase-tools`) nếu chạy với Emulator
- Thư viện `firebase-admin` (đã có sẵn trong `functions/node_modules`, hoặc cài nhanh bằng `npm install firebase-admin`).

### Cách 1: Chạy thử trên Firebase Firestore Emulator (Khuyến nghị khi chấm bài)

Từ thư mục gốc của mã nguồn:
```bash
firebase emulators:exec --project demo-app-dat-lich-phong-kham --only firestore "node database/seed_firestore.mjs"
```

Hoặc nếu đang mở sẵn Emulator (`firebase emulators:start --only firestore --project demo-app-dat-lich-phong-kham`):
```bash
# PowerShell (Windows)
$env:FIRESTORE_EMULATOR_HOST="127.0.0.1:8080"
$env:GCLOUD_PROJECT="demo-app-dat-lich-phong-kham"
node database/seed_firestore.mjs

# macOS / Linux
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 GCLOUD_PROJECT=demo-app-dat-lich-phong-kham node database/seed_firestore.mjs
```

### Cách 2: Chạy lên Firebase Project thật

1. Tải tệp **Service Account Key (JSON)** từ *Firebase Console → Project Settings → Service accounts → Generate new private key*.
2. Thiết lập biến môi trường và chạy script:
```bash
# PowerShell (Windows)
$env:GOOGLE_APPLICATION_CREDENTIALS="C:\duong-dan\serviceAccountKey.json"
node database/seed_firestore.mjs

# macOS / Linux
GOOGLE_APPLICATION_CREDENTIALS=/duong-dan/serviceAccountKey.json node database/seed_firestore.mjs
```

### Triển khai Security Rules lên Firebase
```bash
firebase deploy --only firestore:rules
```
