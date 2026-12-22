import 'package:flutter/material.dart';

import '../services/medora_ai_service.dart';

/// Returns a reviewed draft only after the doctor explicitly chooses to insert it.
class ClinicalDraftAssistant extends StatefulWidget {
  final String initialNotes;

  const ClinicalDraftAssistant({super.key, required this.initialNotes});

  @override
  State<ClinicalDraftAssistant> createState() => _ClinicalDraftAssistantState();
}

class _ClinicalDraftAssistantState extends State<ClinicalDraftAssistant> {
  late final TextEditingController _notes;
  final _draft = TextEditingController();
  bool _busy = false;
  bool _generated = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _notes = TextEditingController(text: widget.initialNotes);
  }

  Future<void> _generate() async {
    final notes = _notes.text.trim();
    if (_busy || notes.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await const MedoraAiService().summarizeNotes(notes);
      if (!mounted) return;
      setState(() {
        _draft.text = result;
        _generated = true;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Chưa kết nối được Gemini. Vui lòng thử lại sau.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Soạn nháp từ ghi chú'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_generated) ...[
                const Text(
                  'Kiểm tra và xóa thông tin định danh trước khi gửi ghi chú '
                  'tới Gemini. Chỉ gửi khi bạn chọn nút bên dưới.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _notes,
                  minLines: 5,
                  maxLines: 12,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú sẽ được gửi',
                    border: OutlineInputBorder(),
                  ),
                ),
              ] else ...[
                const Text(
                  'Bản nháp có thể sai. Hãy kiểm tra và chỉnh sửa trước khi chèn.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _draft,
                  minLines: 5,
                  maxLines: 12,
                  decoration: const InputDecoration(
                    labelText: 'Bản nháp',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        if (_generated)
          FilledButton(
            onPressed: () {
              final text = _draft.text.trim();
              if (text.isNotEmpty) Navigator.pop(context, text);
            },
            child: const Text('Chèn vào kết luận'),
          )
        else
          FilledButton(
            onPressed: _busy ? null : _generate,
            child: Text(_busy ? 'Đang soạn…' : 'Gửi ghi chú tới Gemini'),
          ),
      ],
    );
  }

  @override
  void dispose() {
    _notes.dispose();
    _draft.dispose();
    super.dispose();
  }
}
