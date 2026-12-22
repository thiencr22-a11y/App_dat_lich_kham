import 'package:app_dat_lich_cho_phong_kham_da_khoa/services/clinic_assistant_service.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/services/personal_assistant_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Nhận diện câu hỏi thông tin cá nhân', () {
    expect(
      PersonalAssistantService.topic(
        'Kết quả khám của tôi',
        ClinicAssistantIntent.medicalQuestion,
      ),
      PersonalTopic.health,
    );
    expect(
      PersonalAssistantService.topic(
        'Hồ sơ người thân',
        ClinicAssistantIntent.account,
      ),
      PersonalTopic.family,
    );
    expect(
      PersonalAssistantService.topic(
        'Xem lịch của tôi',
        ClinicAssistantIntent.appointmentStatus,
      ),
      PersonalTopic.appointments,
    );
    expect(
      PersonalAssistantService.topic(
        'Xem thông báo',
        ClinicAssistantIntent.notifications,
      ),
      PersonalTopic.notifications,
    );
    expect(
      PersonalAssistantService.topic(
        'Gói khám giá bao nhiêu',
        ClinicAssistantIntent.booking,
      ),
      isNull,
    );
  });
}
