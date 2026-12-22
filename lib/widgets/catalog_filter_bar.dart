import 'package:flutter/material.dart';

class CatalogFilterBar extends StatelessWidget {
  final String status;
  final ValueChanged<String> onSearch;
  final ValueChanged<String> onStatus;
  const CatalogFilterBar({
    super.key,
    required this.status,
    required this.onSearch,
    required this.onStatus,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE1ECE8)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          onChanged: onSearch,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search_rounded),
            hintText: 'Tìm theo tên hoặc mã',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final item in ['Tất cả', 'Đang bật', 'Tạm ngưng'])
              ChoiceChip(
                label: Text(item),
                selected: status == item,
                onSelected: (_) => onStatus(item),
              ),
          ],
        ),
      ],
    ),
  );
}
