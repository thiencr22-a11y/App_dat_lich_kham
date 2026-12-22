import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/services/clinic_assistant_service.dart';

void main() {
  const assistant = ClinicAssistantService();

  group('ClinicAssistantService - Normalize message', () {
    test('Chuẩn hóa tiếng Việt có dấu', () {
      expect(
        assistant.normalizeMessage('ĐẶT LỊCH khám mắt!'),
        'dat lich kham mat',
      );
    });

    test('Loại bỏ khoảng trắng thừa', () {
      expect(
        assistant.normalizeMessage('  Xin   chào   bạn  '),
        'xin chao ban',
      );
    });

    test('Xử lý nội dung rỗng', () {
      expect(assistant.normalizeMessage('   '), '');
    });
  });

  group('ClinicAssistantService - Detect intent', () {
    test('Nhận diện chào hỏi', () {
      expect(
        assistant.detectIntent('Xin chào'),
        ClinicAssistantIntent.greeting,
      );
    });

    test('Nhận diện yêu cầu đặt lịch khám mắt', () {
      expect(
        assistant.detectIntent('Tôi muốn đặt lịch khám mắt'),
        ClinicAssistantIntent.booking,
      );
    });

    test('Nhận diện yêu cầu hủy lịch', () {
      expect(
        assistant.detectIntent('Tôi muốn hủy lịch khám'),
        ClinicAssistantIntent.cancellation,
      );
    });

    test('Nhận diện kiểm tra lịch hẹn', () {
      expect(
        assistant.detectIntent('Lịch khám của tôi'),
        ClinicAssistantIntent.appointmentStatus,
      );
    });

    test('Nhận diện chuyên khoa', () {
      expect(
        assistant.detectIntent('Phòng khám có khoa Mắt không?'),
        ClinicAssistantIntent.specialties,
      );
    });

    test('Nhận diện tìm bác sĩ', () {
      expect(
        assistant.detectIntent('Có bác sĩ Tim mạch nào không?'),
        ClinicAssistantIntent.doctors,
      );
    });

    test('Nhận diện thông báo', () {
      expect(
        assistant.detectIntent('Tôi muốn xem thông báo'),
        ClinicAssistantIntent.notifications,
      );
    });

    test('Nhận diện quản lý tài khoản', () {
      expect(
        assistant.detectIntent('Tôi muốn đổi số điện thoại'),
        ClinicAssistantIntent.account,
      );
    });

    test('Nhận diện câu hỏi về triệu chứng', () {
      expect(
        assistant.detectIntent('Tôi bị đau đầu'),
        ClinicAssistantIntent.medicalQuestion,
      );
    });

    test('Câu hỏi ngoài phạm vi trả về unknown', () {
      expect(
        assistant.detectIntent('Bạn có thể kể chuyện vui không?'),
        ClinicAssistantIntent.unknown,
      );
    });
  });

  group('ClinicAssistantService - Reply', () {
    test('Trả lời hướng dẫn đặt lịch', () {
      final response = assistant.reply('Tôi muốn đặt lịch khám');

      expect(response.intent, ClinicAssistantIntent.booking);
      expect(response.message, contains('Chọn chuyên khoa'));
      expect(response.suggestions, isNotEmpty);
    });

    test('Không chẩn đoán bệnh hoặc kê đơn thuốc', () {
      final response = assistant.reply('Tôi bị đau đầu');

      expect(response.intent, ClinicAssistantIntent.medicalQuestion);
      expect(response.message, contains('không có khả năng chẩn đoán bệnh'));
    });

    test('Trả lời dự phòng khi không hiểu câu hỏi', () {
      final response = assistant.reply('Một câu hỏi không liên quan');

      expect(response.intent, ClinicAssistantIntent.unknown);
      expect(response.message, isNotEmpty);
    });
  });
}
