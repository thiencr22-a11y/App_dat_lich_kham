import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/notification_preferences.dart';

class NotificationSettingsDialog extends StatefulWidget {
  final String userId;
  final Map<String, dynamic> preferences;
  const NotificationSettingsDialog({
    super.key,
    required this.userId,
    required this.preferences,
  });

  @override
  State<NotificationSettingsDialog> createState() =>
      _NotificationSettingsDialogState();
}

class _NotificationSettingsDialogState
    extends State<NotificationSettingsDialog> {
  late final Map<String, bool> _values = {
    for (final key in NotificationPreferences.labels.keys)
      key: widget.preferences[key] is bool
          ? widget.preferences[key] as bool
          : key != 'promotions',
  };
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.userId)
          .set({'notificationPreferences': _values}, SetOptions(merge: true));
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Chưa lưu được tùy chọn. Vui lòng thử lại.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Tùy chọn thông báo'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final entry in NotificationPreferences.labels.entries)
            SwitchListTile(
              title: Text(entry.value),
              value: _values[entry.key]!,
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _values[entry.key] = value),
            ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.red)),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(onPressed: _saving ? null : _save, child: const Text('Lưu')),
    ],
  );
}
