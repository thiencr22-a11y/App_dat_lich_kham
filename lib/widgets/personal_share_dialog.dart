import 'package:flutter/material.dart';

/// Lets the patient review the exact text before a Gemini request.
class PersonalShareDialog extends StatefulWidget {
  final String initialText;
  const PersonalShareDialog({super.key, required this.initialText});

  @override
  State<PersonalShareDialog> createState() => _PersonalShareDialogState();
}

class _PersonalShareDialogState extends State<PersonalShareDialog> {
  late final TextEditingController _text;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.initialText);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Xem nội dung gửi tới Gemini'),
    content: SizedBox(
      width: 500,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Nội dung có thể chứa thông tin sức khỏe. Hãy xóa phần '
              'riêng tư bạn không muốn chia sẻ trước khi gửi.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              minLines: 5,
              maxLines: 12,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Nội dung sẽ gửi',
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: () {
          final text = _text.text.trim();
          if (text.isNotEmpty) Navigator.pop(context, text);
        },
        child: const Text('Đồng ý gửi'),
      ),
    ],
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }
}
