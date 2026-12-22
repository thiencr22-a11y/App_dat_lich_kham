class AppointmentNotificationContent {
  final String title;
  final String message;

  const AppointmentNotificationContent({
    required this.title,
    required this.message,
  });
}

AppointmentNotificationContent notificationContentForStatus({
  required String status,
  required String doctor,
  required String specialty,
  required String date,
  required String time,
}) {
  final appointmentDescription = '$specialty với $doctor vào $date lúc $time';

  switch (status) {
    case 'Đã xác nhận':
      return AppointmentNotificationContent(
        title: 'Lịch khám đã được xác nhận',
        message: 'Phòng khám đã xác nhận lịch $appointmentDescription.',
      );
    case 'Từ chối':
      return AppointmentNotificationContent(
        title: 'Yêu cầu đặt lịch chưa được chấp nhận',
        message:
            'Phòng khám chưa thể tiếp nhận lịch $appointmentDescription. '
            'Vui lòng chọn khung giờ khác hoặc liên hệ phòng khám.',
      );
    case 'Đã hủy':
      return AppointmentNotificationContent(
        title: 'Lịch khám đã bị hủy',
        message: 'Lịch $appointmentDescription đã được hủy.',
      );
    case 'Đã khám':
      return AppointmentNotificationContent(
        title: 'Lịch khám đã hoàn tất',
        message: 'Lịch $appointmentDescription đã được đánh dấu hoàn tất.',
      );
    default:
      return AppointmentNotificationContent(
        title: 'Lịch khám đã được cập nhật',
        message: 'Trạng thái lịch $appointmentDescription: $status.',
      );
  }
}
