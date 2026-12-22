enum ClinicAssistantIntent {
  greeting,
  booking,
  cancellation,
  appointmentStatus,
  specialties,
  doctors,
  notifications,
  account,
  medicalQuestion,
  unknown,
}

class ClinicAssistantResponse {
  final ClinicAssistantIntent intent;
  final String message;
  final List<String> suggestions;

  const ClinicAssistantResponse({
    required this.intent,
    required this.message,
    this.suggestions = const [],
  });
}

class ClinicAssistantService {
  const ClinicAssistantService();

  String normalizeMessage(String input) {
    const replacements = <String, String>{
      'à': 'a',
      'á': 'a',
      'ả': 'a',
      'ã': 'a',
      'ạ': 'a',
      'ă': 'a',
      'ằ': 'a',
      'ắ': 'a',
      'ẳ': 'a',
      'ẵ': 'a',
      'ặ': 'a',
      'â': 'a',
      'ầ': 'a',
      'ấ': 'a',
      'ẩ': 'a',
      'ẫ': 'a',
      'ậ': 'a',
      'è': 'e',
      'é': 'e',
      'ẻ': 'e',
      'ẽ': 'e',
      'ẹ': 'e',
      'ê': 'e',
      'ề': 'e',
      'ế': 'e',
      'ể': 'e',
      'ễ': 'e',
      'ệ': 'e',
      'ì': 'i',
      'í': 'i',
      'ỉ': 'i',
      'ĩ': 'i',
      'ị': 'i',
      'ò': 'o',
      'ó': 'o',
      'ỏ': 'o',
      'õ': 'o',
      'ọ': 'o',
      'ô': 'o',
      'ồ': 'o',
      'ố': 'o',
      'ổ': 'o',
      'ỗ': 'o',
      'ộ': 'o',
      'ơ': 'o',
      'ờ': 'o',
      'ớ': 'o',
      'ở': 'o',
      'ỡ': 'o',
      'ợ': 'o',
      'ù': 'u',
      'ú': 'u',
      'ủ': 'u',
      'ũ': 'u',
      'ụ': 'u',
      'ư': 'u',
      'ừ': 'u',
      'ứ': 'u',
      'ử': 'u',
      'ữ': 'u',
      'ự': 'u',
      'ỳ': 'y',
      'ý': 'y',
      'ỷ': 'y',
      'ỹ': 'y',
      'ỵ': 'y',
      'đ': 'd',
    };

    final buffer = StringBuffer();

    for (final rune in input.toLowerCase().runes) {
      final character = String.fromCharCode(rune);
      buffer.write(replacements[character] ?? character);
    }

    return buffer
        .toString()
        .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _hasAny(String text, List<String> keywords) {
    return keywords.any((keyword) => text.contains(keyword));
  }

  ClinicAssistantIntent detectIntent(String input) {
    final text = normalizeMessage(input);

    if (text.isEmpty) {
      return ClinicAssistantIntent.unknown;
    }

    // Câu hỏi về sức khỏe cần được chuyển cho nhân viên y tế.
    if (_hasAny(text, [
      'trieu chung',
      'chan doan',
      'benh gi',
      'mac benh',
      'dau dau',
      'dau bung',
      'dau mat',
      'kho tho',
      'so t',
      'sot cao',
      'ho sot',
      'thuoc',
      'ke don',
      'lieu dung',
      'uong thuoc',
      'dieu tri',
      'chua benh',
      'xet nghiem',
      'ket qua xet nghiem',
      'chong mat',
      'buon non',
      'met moi',
      'phat ban',
      'tuc nguc',
      'di ung',
      'benh ly',
    ])) {
      return ClinicAssistantIntent.medicalQuestion;
    }

    if (_hasAny(text, [
      'huy lich',
      'huy cuoc hen',
      'muon huy',
      'huy hen',
      'khong di kham',
      'doi lich',
      'bo lich',
    ])) {
      return ClinicAssistantIntent.cancellation;
    }

    if (_hasAny(text, [
      'lich cua toi',
      'lich kham cua toi',
      'lich hen cua toi',
      'kiem tra lich',
      'trang thai lich',
      'lich da dat',
      'lich hen da dat',
      'lich sap toi',
      'lich nao',
      'toi dat lich chua',
    ])) {
      return ClinicAssistantIntent.appointmentStatus;
    }

    if (_hasAny(text, [
      'dat lich',
      'hen kham',
      'muon kham',
      'chon gio kham',
      'dat hen',
      'dang ky kham',
      'kham vao',
      'kham ngay',
      'kham luc',
    ])) {
      return ClinicAssistantIntent.booking;
    }

    if (_hasAny(text, [
      'bac si',
      'danh sach bac si',
      'tim bac si',
      'bac si nao',
      'co ai kham',
      'ai kham',
      'nguoi kham',
      'ten bac si',
    ])) {
      return ClinicAssistantIntent.doctors;
    }

    if (_hasAny(text, [
      'chuyen khoa',
      'khoa mat',
      'khoa tim mach',
      'tim mach',
      'nhi khoa',
      'da lieu',
      'than kinh',
      'rang ham mat',
      'tai mui hong',
      'mat',
      'khoa nao',
      'phong kham co khoa',
    ])) {
      return ClinicAssistantIntent.specialties;
    }

    if (_hasAny(text, [
      'thong bao',
      'xem thong bao',
      'tin nhan',
      'nhan thong bao',
    ])) {
      return ClinicAssistantIntent.notifications;
    }

    if (_hasAny(text, [
      'tai khoan',
      'thong tin ca nhan',
      'sua thong tin',
      'doi so dien thoai',
      'dang xuat',
      'dang nhap',
      'mat khau',
      'ho so ca nhan',
    ])) {
      return ClinicAssistantIntent.account;
    }

    if (_hasAny(text, [
      'xin chao',
      'chao ban',
      'chao',
      'hello',
      'hi',
      'alo',
      'hey',
    ])) {
      return ClinicAssistantIntent.greeting;
    }

    return ClinicAssistantIntent.unknown;
  }

  // Chọn câu trả lời khác nhau theo nội dung câu hỏi.
  // Không cần API hoặc kết nối Internet.
  String _choose(List<String> answers, String input) {
    final index = input.hashCode.abs() % answers.length;
    return answers[index];
  }

  ClinicAssistantResponse reply(
    String input, {
    ClinicAssistantIntent? previousIntent,
    String? previousUserMessage,
  }) {
    final text = normalizeMessage(input);
    final intent = detectIntent(input);

    // Nhận biết một số câu hỏi nối tiếp.
    if (_hasAny(text, [
      'buoi chieu',
      'buoi sang',
      'buoi toi',
      'gio nao',
      'con khong',
      'the nao',
      'bao nhieu',
      'o dau',
      'nhu the nao',
      'con bac si nao',
    ])) {
      if (previousIntent == ClinicAssistantIntent.doctors ||
          previousIntent == ClinicAssistantIntent.booking ||
          previousIntent == ClinicAssistantIntent.specialties) {
        return ClinicAssistantResponse(
          intent: previousIntent!,
          message:
              'Mình hiểu bạn đang hỏi tiếp về nội dung vừa trao đổi. '
              'Hiện tại mình cần kiểm tra dữ liệu lịch khám và bác sĩ '
              'đang hoạt động để trả lời chính xác. '
              'Bạn có thể mở mục Đặt lịch để xem các lựa chọn hiện có.',
          suggestions: ['Tìm bác sĩ', 'Xem chuyên khoa', 'Hướng dẫn đặt lịch'],
        );
      }
    }

    switch (intent) {
      case ClinicAssistantIntent.greeting:
        return ClinicAssistantResponse(
          intent: intent,
          message: _choose([
            'Xin chào! Mình là trợ lý của phòng khám. '
                'Bạn cần hỗ trợ đặt lịch, tìm bác sĩ hay tra cứu thông tin?',
            'Chào bạn! Rất vui được hỗ trợ. '
                'Bạn có thể hỏi mình về lịch khám, chuyên khoa, bác sĩ '
                'hoặc cách sử dụng ứng dụng.',
            'Xin chào bạn! Hôm nay bạn muốn tìm hiểu dịch vụ khám '
                'hay cần hỗ trợ quản lý lịch hẹn?',
          ], input),
          suggestions: [
            'Tôi muốn đặt lịch khám',
            'Phòng khám có chuyên khoa nào?',
            'Tìm bác sĩ',
            'Kiểm tra lịch của tôi',
          ],
        );

      case ClinicAssistantIntent.booking:
        return ClinicAssistantResponse(
          intent: intent,
          message: _choose([
            'Bạn có thể đặt lịch ngay trên ứng dụng theo các bước:\n\n'
                '1. Mở mục Đặt lịch.\n'
                '2. Chọn chuyên khoa.\n'
                '3. Chọn bác sĩ phù hợp.\n'
                '4. Chọn ngày và giờ còn trống.\n'
                '5. Kiểm tra thông tin rồi xác nhận.\n\n'
                'Sau khi hoàn tất, bạn có thể theo dõi kết quả trong mục Lịch khám.',
            'Để đăng ký khám, bạn hãy vào Đặt lịch và chọn chuyên khoa '
                'muốn khám trước. Tiếp theo, chọn bác sĩ, ngày khám và '
                'khung giờ còn trống. Đừng quên kiểm tra lại thông tin '
                'trước khi xác nhận nhé!',
            'Mình hướng dẫn bạn đặt lịch nhé:\n\n'
                '• Chọn chuyên khoa cần khám.\n'
                '• Xem danh sách bác sĩ.\n'
                '• Chọn ngày và giờ phù hợp.\n'
                '• Xác nhận thông tin đặt lịch.\n\n'
                'Lịch đã đăng ký sẽ xuất hiện trong mục Lịch khám của bạn.',
          ], input),
          suggestions: ['Tìm chuyên khoa', 'Tìm bác sĩ', 'Xem lịch của tôi'],
        );

      case ClinicAssistantIntent.cancellation:
        return ClinicAssistantResponse(
          intent: intent,
          message: _choose([
            'Bạn mở mục Lịch khám, tìm lịch muốn hủy và chọn Hủy lịch. '
                'Theo quy định hiện tại, chỉ lịch Chờ xác nhận hoặc '
                'Đã xác nhận mới có thể hủy trực tiếp.',
            'Để hủy lịch, hãy vào Lịch khám của tôi và chọn cuộc hẹn '
                'cần hủy. Nếu lịch đang Chờ xác nhận hoặc Đã xác nhận, '
                'ứng dụng sẽ hiển thị tùy chọn Hủy lịch.',
            'Mình có thể hướng dẫn bạn hủy lịch. '
                'Bạn vào Lịch khám, kiểm tra trạng thái cuộc hẹn rồi '
                'nhấn Hủy lịch nếu lịch vẫn đủ điều kiện hủy.',
          ], input),
          suggestions: [
            'Xem lịch của tôi',
            'Kiểm tra trạng thái lịch',
            'Hướng dẫn đặt lịch',
          ],
        );

      case ClinicAssistantIntent.appointmentStatus:
        return ClinicAssistantResponse(
          intent: intent,
          message: _choose([
            'Bạn vào mục Lịch khám để xem tất cả cuộc hẹn đã đăng ký. '
                'Tại đây có thể theo dõi trạng thái Chờ xác nhận, '
                'Đã xác nhận, Đã khám hoặc Đã hủy.',
            'Lịch hẹn của bạn được hiển thị trong mục Lịch khám. '
                'Hãy chọn mục này để kiểm tra ngày khám, giờ khám, '
                'bác sĩ và trạng thái từng cuộc hẹn.',
            'Bạn có thể kiểm tra lịch đã đặt ngay trên thanh điều hướng. '
                'Mở Lịch khám để xem thông tin và tình trạng cập nhật '
                'của từng cuộc hẹn.',
          ], input),
          suggestions: [
            'Tôi muốn đặt lịch khám',
            'Xem thông báo',
            'Hướng dẫn hủy lịch',
          ],
        );

      case ClinicAssistantIntent.specialties:
        return ClinicAssistantResponse(
          intent: intent,
          message: _choose([
            'Phòng khám hiển thị danh sách chuyên khoa đang hoạt động '
                'trong mục Đặt lịch. Bạn chọn chuyên khoa để xem các '
                'bác sĩ phụ trách.',
            'Bạn có thể xem các chuyên khoa hiện có bằng cách mở '
                'mục Đặt lịch. Danh sách trên ứng dụng sẽ phản ánh '
                'những chuyên khoa đang được phòng khám cung cấp.',
            'Để tìm chuyên khoa phù hợp, hãy vào Đặt lịch và xem '
                'danh sách chuyên khoa. Sau khi chọn, bạn sẽ tiếp tục '
                'đến danh sách bác sĩ tương ứng.',
          ], input),
          suggestions: [
            'Tìm bác sĩ',
            'Hướng dẫn đặt lịch',
            'Kiểm tra lịch của tôi',
          ],
        );

      case ClinicAssistantIntent.doctors:
        return ClinicAssistantResponse(
          intent: intent,
          message: _choose([
            'Bạn mở mục Đặt lịch, chọn chuyên khoa để xem danh sách '
                'bác sĩ đang hoạt động. Thông tin hiển thị trên ứng dụng '
                'là dữ liệu được quản lý bởi phòng khám.',
            'Để tìm bác sĩ, bạn hãy chọn chuyên khoa trong mục Đặt lịch. '
                'Ứng dụng sẽ hiển thị những bác sĩ thuộc chuyên khoa đó '
                'đang được cung cấp.',
            'Mình có thể hướng dẫn bạn tìm bác sĩ. '
                'Hãy vào Đặt lịch, chọn chuyên khoa cần khám rồi xem '
                'danh sách bác sĩ tương ứng.',
          ], input),
          suggestions: [
            'Xem chuyên khoa',
            'Hướng dẫn đặt lịch',
            'Kiểm tra lịch của tôi',
          ],
        );

      case ClinicAssistantIntent.notifications:
        return ClinicAssistantResponse(
          intent: intent,
          message: _choose([
            'Bạn chọn mục Thông báo trên thanh điều hướng để xem '
                'các cập nhật từ phòng khám, chẳng hạn thông tin '
                'xác nhận hoặc thay đổi trạng thái lịch hẹn.',
            'Tất cả thông báo dành cho tài khoản của bạn được hiển thị '
                'trong mục Thông báo. Bạn có thể mở từng thông báo '
                'để theo dõi nội dung.',
            'Nếu muốn kiểm tra cập nhật mới, hãy mở mục Thông báo. '
                'Ứng dụng có hiển thị số lượng thông báo chưa đọc '
                'trên biểu tượng tương ứng.',
          ], input),
          suggestions: ['Xem lịch của tôi', 'Hướng dẫn đặt lịch'],
        );

      case ClinicAssistantIntent.account:
        return ClinicAssistantResponse(
          intent: intent,
          message: _choose([
            'Bạn mở mục Tài khoản để xem thông tin cá nhân và '
                'các tùy chọn quản lý tài khoản.',
            'Trong mục Tài khoản, bạn có thể kiểm tra thông tin '
                'của mình và sử dụng những chức năng quản lý '
                'được ứng dụng cung cấp.',
            'Nếu cần cập nhật thông tin cá nhân, hãy vào mục '
                'Tài khoản và kiểm tra các tùy chọn đang hiển thị.',
          ], input),
          suggestions: ['Xem lịch của tôi', 'Xem thông báo'],
        );

      case ClinicAssistantIntent.medicalQuestion:
        return const ClinicAssistantResponse(
          intent: ClinicAssistantIntent.medicalQuestion,
          message:
              'Mình chỉ hỗ trợ thông tin về phòng khám và cách '
              'sử dụng ứng dụng, không có khả năng chẩn đoán bệnh, '
              'kê đơn thuốc hoặc hướng dẫn điều trị.\n\n'
              'Với câu hỏi về triệu chứng, thuốc hoặc kết quả xét nghiệm, '
              'bạn nên trao đổi trực tiếp với bác sĩ hoặc nhân viên y tế. '
              'Nếu có dấu hiệu cần cấp cứu, hãy tìm trợ giúp y tế khẩn cấp.',
          suggestions: ['Tìm chuyên khoa', 'Tìm bác sĩ', 'Hướng dẫn đặt lịch'],
        );

      case ClinicAssistantIntent.unknown:
        return ClinicAssistantResponse(
          intent: intent,
          message: _choose([
            'Mình chưa xác định được chính xác điều bạn cần. '
                'Bạn có thể nói rõ hơn một chút không? '
                'Ví dụ: bạn muốn tìm bác sĩ, đặt lịch hay kiểm tra lịch đã đặt?',
            'Mình muốn hỗ trợ bạn tốt hơn nhưng chưa hiểu câu hỏi này. '
                'Bạn thử diễn đạt theo cách khác nhé. '
                'Mình có thể hỗ trợ các chức năng của ứng dụng phòng khám.',
            'Câu hỏi này nằm ngoài những nội dung mình đang hỗ trợ. '
                'Bạn có thể hỏi về đặt lịch, bác sĩ, chuyên khoa, '
                'thông báo hoặc tài khoản.',
          ], input),
          suggestions: [
            'Tôi muốn đặt lịch khám',
            'Tìm bác sĩ',
            'Kiểm tra lịch của tôi',
            'Xem thông báo',
          ],
        );
    }
  }
}
