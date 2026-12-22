class NotificationPreferences {
  static const labels = {
    'appointments': 'Trạng thái lịch khám',
    'reminders': 'Nhắc lịch và tái khám',
    'results': 'Kết quả khám',
    'promotions': 'Chương trình ưu đãi',
  };

  static String category(String type) {
    if (type == 'appointment_reminder' || type == 'followup_reminder') {
      return 'reminders';
    }
    if (type == 'visit_result') return 'results';
    if (type == 'promotion') return 'promotions';
    return 'appointments';
  }

  static bool enabled(Map<String, dynamic> preferences, String type) {
    final key = category(type);
    final value = preferences[key];
    return value is bool ? value : key != 'promotions';
  }

  static Map<String, dynamic> fromUser(Map<String, dynamic>? user) {
    final value = user?['notificationPreferences'];
    return value is Map ? Map<String, dynamic>.from(value) : {};
  }

  static bool visible(
    Map<String, dynamic> notification,
    Map<String, dynamic> preferences,
  ) => enabled(preferences, notification['type']?.toString() ?? '');
}
