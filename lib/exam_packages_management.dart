import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'services/clinic_assistant_service.dart';
import 'widgets/catalog_filter_bar.dart';

const Color _packagePrimary = Color(0xFF087F8C);
const Color _packageInk = Color(0xFF173B3D);
const Color _packageBorder = Color(0xFFE1ECE8);

class ExamPackagesManagementPage extends StatefulWidget {
  const ExamPackagesManagementPage({super.key});

  @override
  State<ExamPackagesManagementPage> createState() =>
      _ExamPackagesManagementPageState();
}

class _ExamPackagesManagementPageState
    extends State<ExamPackagesManagementPage> {
  String _search = '';
  String _status = 'Tất cả';
  String _money(num value) {
    final digits = value.round().toString();
    final buffer = StringBuffer();
    for (var index = 0; index < digits.length; index++) {
      if (index > 0 && (digits.length - index) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(digits[index]);
    }
    return '${buffer.toString()} đ';
  }

  Future<void> _showPackageDialog({
    QueryDocumentSnapshot<Map<String, dynamic>>? package,
  }) async {
    final data = package?.data() ?? <String, dynamic>{};
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController(
      text: data['name']?.toString() ?? '',
    );
    final categoryController = TextEditingController(
      text: data['category']?.toString() ?? 'Khám tổng quát',
    );
    final descriptionController = TextEditingController(
      text: data['description']?.toString() ?? '',
    );
    final priceController = TextEditingController(
      text: (data['price'] as num?)?.toInt().toString() ?? '',
    );
    final durationController = TextEditingController(
      text: ((data['durationMinutes'] as num?)?.toInt() ?? 60).toString(),
    );
    final includesController = TextEditingController(
      text: (data['includes'] is List)
          ? (data['includes'] as List).map((item) => item.toString()).join('\n')
          : '',
    );
    var isActive = data['isActive'] != false;
    var saving = false;

    try {
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: !saving,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text(
              package == null ? 'Thêm gói khám' : 'Cập nhật gói khám',
            ),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: nameController,
                        textCapitalization: TextCapitalization.words,
                        maxLength: 120,
                        decoration: const InputDecoration(
                          labelText: 'Tên gói khám *',
                          prefixIcon: Icon(Icons.medical_services_outlined),
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Nhập tên gói khám.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: categoryController,
                        textCapitalization: TextCapitalization.words,
                        maxLength: 80,
                        decoration: const InputDecoration(
                          labelText: 'Nhóm dịch vụ *',
                          prefixIcon: Icon(Icons.category_outlined),
                          hintText: 'Ví dụ: Khám tổng quát, Tim mạch',
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Nhập nhóm dịch vụ.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: descriptionController,
                        maxLines: 3,
                        maxLength: 1000,
                        decoration: const InputDecoration(
                          labelText: 'Mô tả gói khám',
                          prefixIcon: Icon(Icons.notes_outlined),
                          alignLabelWithHint: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: priceController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Giá (VNĐ) *',
                                prefixIcon: Icon(Icons.payments_outlined),
                              ),
                              validator: (value) {
                                final price = int.tryParse(value?.trim() ?? '');
                                if (price == null ||
                                    price < 0 ||
                                    price > 1000000000) {
                                  return 'Nhập giá từ 0 đến 1 tỷ.';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: durationController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Thời lượng (phút) *',
                                prefixIcon: Icon(Icons.schedule_outlined),
                              ),
                              validator: (value) {
                                final duration = int.tryParse(
                                  value?.trim() ?? '',
                                );
                                if (duration == null ||
                                    duration < 1 ||
                                    duration > 1440) {
                                  return 'Nhập từ 1 đến 1440 phút.';
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: includesController,
                        maxLines: 5,
                        validator: (value) {
                          final items = (value ?? '')
                              .split(RegExp(r'\r?\n'))
                              .map((item) => item.trim())
                              .where((item) => item.isNotEmpty)
                              .toList();
                          if (items.length > 30) {
                            return 'Tối đa 30 nội dung trong một gói.';
                          }
                          if (items.any((item) => item.length > 200)) {
                            return 'Mỗi nội dung không vượt quá 200 ký tự.';
                          }
                          return null;
                        },
                        decoration: const InputDecoration(
                          labelText: 'Danh mục bao gồm',
                          hintText: 'Mỗi nội dung một dòng\nKhám lâm sàng\nXét nghiệm cơ bản',
                          prefixIcon: Icon(Icons.checklist_rounded),
                          alignLabelWithHint: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: isActive,
                        onChanged: (value) =>
                            setDialogState(() => isActive = value),
                        title: const Text('Đang mở bán'),
                        subtitle: const Text(
                          'Gói đang mở bán sẽ xuất hiện cho bệnh nhân lựa chọn.',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving
                    ? null
                    : () => Navigator.pop(dialogContext, false),
                child: const Text('Hủy'),
              ),
              FilledButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) {
                          return;
                        }
                        setDialogState(() => saving = true);
                        final firestore = FirebaseFirestore.instance;
                        final ref = package == null
                            ? firestore.collection('exam_packages').doc()
                            : firestore
                                  .collection('exam_packages')
                                  .doc(package.id);
                        final includes = includesController.text
                            .split(RegExp(r'\r?\n'))
                            .map((item) => item.trim())
                            .where((item) => item.isNotEmpty)
                            .take(30)
                            .toList();
                        final payload = <String, dynamic>{
                          'name': nameController.text.trim(),
                          'category': categoryController.text.trim(),
                          'description': descriptionController.text.trim(),
                          'price': int.parse(priceController.text.trim()),
                          'durationMinutes': int.parse(
                            durationController.text.trim(),
                          ),
                          'includes': includes,
                          'isActive': isActive,
                          'updatedAt': FieldValue.serverTimestamp(),
                        };
                        if (package == null) {
                          payload['createdAt'] = FieldValue.serverTimestamp();
                        }
                        try {
                          await ref.set(payload, SetOptions(merge: true));
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext, true);
                          }
                        } on FirebaseException catch (error) {
                          setDialogState(() => saving = false);
                          if (!dialogContext.mounted) {
                            return;
                          }
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Không thể lưu gói khám: ${error.message ?? error.code}',
                              ),
                            ),
                          );
                        }
                      },
                icon: saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(saving ? 'Đang lưu...' : 'Lưu gói khám'),
              ),
            ],
          ),
        ),
      );

      if (saved == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              package == null ? 'Đã thêm gói khám.' : 'Đã cập nhật gói khám.',
            ),
          ),
        );
      }
    } finally {
      nameController.dispose();
      categoryController.dispose();
      descriptionController.dispose();
      priceController.dispose();
      durationController.dispose();
      includesController.dispose();
    }
  }

  Future<void> _deletePackage(
    QueryDocumentSnapshot<Map<String, dynamic>> package,
  ) async {
    final name = package.data()['name']?.toString() ?? 'gói khám này';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa gói khám?'),
        content: Text(
          'Mày có chắc muốn xóa "$name" khỏi danh mục? Những lịch hẹn cũ vẫn giữ nguyên tên gói và giá đã lưu.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Giữ lại'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xóa gói'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      await FirebaseFirestore.instance
          .collection('exam_packages')
          .doc(package.id)
          .delete();
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã xóa gói khám. Lịch cũ không bị thay đổi.'),
        ),
      );
    } on FirebaseException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Không thể xóa gói khám: ${error.message ?? error.code}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('exam_packages')
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Không tải được danh mục gói khám: ${snapshot.error}',
              ),
            ),
          );
        }

        final packages = [...?snapshot.data?.docs]
          ..sort((a, b) {
            final categoryOrder = (a.data()['category']?.toString() ?? '')
                .compareTo(b.data()['category']?.toString() ?? '');
            if (categoryOrder != 0) {
              return categoryOrder;
            }
            return (a.data()['name']?.toString() ?? '').compareTo(
              b.data()['name']?.toString() ?? '',
            );
          });
        final activeCount = packages
            .where((item) => item.data()['isActive'] == true)
            .length;
        const normalize = ClinicAssistantService();
        final query = normalize.normalizeMessage(_search);
        final filtered = packages.where((doc) {
          final data = doc.data();
          final active = data['isActive'] == true;
          final text = normalize.normalizeMessage(
            '${data['name'] ?? ''} ${data['category'] ?? ''}',
          );
          return (_status == 'Tất cả' || (_status == 'Đang bật') == active) &&
              text.contains(query);
        }).toList();

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: const [
                            Text(
                              'DỊCH VỤ PHÒNG KHÁM',
                              style: TextStyle(
                                color: _packagePrimary,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                              ),
                            ),
                            SizedBox(height: 7),
                            Text(
                              'Gói khám & bảng giá',
                              style: TextStyle(
                                color: _packageInk,
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            SizedBox(height: 5),
                            Text(
                              'Quản lý danh mục dịch vụ, giá và nội dung của từng gói khám.',
                              style: TextStyle(
                                color: Colors.black54,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        onPressed: () => _showPackageDialog(),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Thêm gói'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _PackageMetric(
                        label: 'Tổng gói',
                        value: '${packages.length}',
                      ),
                      _PackageMetric(
                        label: 'Đang mở bán',
                        value: '$activeCount',
                      ),
                      _PackageMetric(
                        label: 'Tạm ngưng',
                        value: '${packages.length - activeCount}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  CatalogFilterBar(
                    status: _status,
                    onSearch: (value) => setState(() => _search = value),
                    onStatus: (value) => setState(() => _status = value),
                  ),
                  const SizedBox(height: 14),
                  if (filtered.isEmpty && packages.isNotEmpty)
                    const Text('Không có gói khám phù hợp với bộ lọc.')
                  else if (packages.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(26),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _packageBorder),
                      ),
                      child: const Column(
                        children: [
                          Icon(
                            Icons.medical_information_outlined,
                            size: 42,
                            color: _packagePrimary,
                          ),
                          SizedBox(height: 10),
                          Text(
                            'Chưa có gói khám nào',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: _packageInk,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Thêm gói khám đầu tiên để bệnh nhân có thể chọn khi đặt lịch.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.black54,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth >= 900
                            ? 3
                            : constraints.maxWidth >= 600
                            ? 2
                            : 1;
                        final width =
                            (constraints.maxWidth - (columns - 1) * 14) /
                            columns;
                        return Wrap(
                          spacing: 14,
                          runSpacing: 14,
                          children: filtered.map((package) {
                            final data = package.data();
                            final name = data['name']?.toString() ?? 'Gói khám';
                            final category =
                                data['category']?.toString() ?? 'Dịch vụ';
                            final description =
                                data['description']?.toString() ?? '';
                            final price = (data['price'] as num?)?.toInt() ?? 0;
                            final duration =
                                (data['durationMinutes'] as num?)?.toInt() ?? 0;
                            final active = data['isActive'] == true;
                            final includes = data['includes'] is List
                                ? (data['includes'] as List)
                                      .map((item) => item.toString())
                                      .toList()
                                : <String>[];
                            return SizedBox(
                              width: width,
                              child: Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: _packageBorder),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFE6F3EF),
                                            borderRadius: BorderRadius.circular(
                                              13,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.medical_services_outlined,
                                            color: _packagePrimary,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                category,
                                                style: const TextStyle(
                                                  color: _packagePrimary,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              Text(
                                                name,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: _packageInk,
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          active
                                              ? Icons.check_circle
                                              : Icons.pause_circle_filled,
                                          color: active
                                              ? const Color(0xFF25865F)
                                              : Colors.orange,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      _money(price),
                                      style: const TextStyle(
                                        color: _packagePrimary,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    if (duration > 0) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        'Thời lượng dự kiến: $duration phút',
                                        style: const TextStyle(
                                          color: Colors.black54,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                    if (description.isNotEmpty) ...[
                                      const SizedBox(height: 9),
                                      Text(
                                        description,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.black54,
                                          fontSize: 11,
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                    if (includes.isNotEmpty) ...[
                                      const SizedBox(height: 10),
                                      ...includes
                                          .take(4)
                                          .map(
                                            (item) => Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 4,
                                              ),
                                              child: Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  const Icon(
                                                    Icons.check_rounded,
                                                    size: 14,
                                                    color: _packagePrimary,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Expanded(
                                                    child: Text(
                                                      item,
                                                      style: const TextStyle(
                                                        fontSize: 10,
                                                        color: _packageInk,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                      if (includes.length > 4)
                                        Text(
                                          '+ ${includes.length - 4} nội dung khác',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: Colors.black54,
                                          ),
                                        ),
                                    ],
                                    const SizedBox(height: 14),
                                    const Divider(
                                      height: 1,
                                      color: _packageBorder,
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        TextButton.icon(
                                          onPressed: () => _showPackageDialog(
                                            package: package,
                                          ),
                                          icon: const Icon(
                                            Icons.edit_outlined,
                                            size: 16,
                                          ),
                                          label: const Text('Sửa'),
                                        ),
                                        const Spacer(),
                                        IconButton(
                                          tooltip: 'Xóa gói',
                                          onPressed: () =>
                                              _deletePackage(package),
                                          icon: const Icon(
                                            Icons.delete_outline,
                                            color: Color(0xFFB65B55),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF5F1),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          color: _packagePrimary,
                          size: 18,
                        ),
                        SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'Khi bệnh nhân đặt lịch, hệ thống lưu lại tên gói và giá tại thời điểm đặt. Việc cập nhật bảng giá sau này không làm thay đổi lịch hẹn cũ. Tính năng này chưa thu tiền trực tuyến.',
                            style: TextStyle(
                              color: _packageInk,
                              fontSize: 11,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PackageMetric extends StatelessWidget {
  final String label;
  final String value;

  const _PackageMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _packageBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: _packagePrimary,
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(color: Colors.black54, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
