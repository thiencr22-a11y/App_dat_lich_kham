import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'exam_packages_management.dart';
import 'services/clinic_assistant_service.dart';
import 'widgets/catalog_filter_bar.dart';

const Color _promoPrimary = Color(0xFF087F8C);
const Color _promoInk = Color(0xFF173B3D);
const Color _promoBorder = Color(0xFFE1ECE8);

/// Combined Admin area so the existing navigation item can host both catalogs.
class ServicesManagementPage extends StatefulWidget {
  const ServicesManagementPage({super.key});

  @override
  State<ServicesManagementPage> createState() => _ServicesManagementPageState();
}

class _ServicesManagementPageState extends State<ServicesManagementPage> {
  int _selectedTab = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 12),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 10,
            children: [
              SizedBox(
                width: 250,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text(
                      'DỊCH VỤ & CHĂM SÓC KHÁCH HÀNG',
                      style: TextStyle(
                        color: _promoPrimary,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.1,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'Gói khám và ưu đãi',
                      style: TextStyle(
                        color: _promoInk,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment<int>(
                    value: 0,
                    icon: Icon(Icons.medical_services_outlined),
                    label: Text('Gói khám'),
                  ),
                  ButtonSegment<int>(
                    value: 1,
                    icon: Icon(Icons.local_offer_outlined),
                    label: Text('Khuyến mãi'),
                  ),
                ],
                selected: {_selectedTab},
                showSelectedIcon: false,
                onSelectionChanged: (value) =>
                    setState(() => _selectedTab = value.first),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: _promoBorder),
        Expanded(
          child: _selectedTab == 0
              ? const ExamPackagesManagementPage()
              : const PromotionsManagementPage(),
        ),
      ],
    );
  }
}

class PromotionsManagementPage extends StatefulWidget {
  const PromotionsManagementPage({super.key});

  @override
  State<PromotionsManagementPage> createState() =>
      _PromotionsManagementPageState();
}

class _PromotionsManagementPageState extends State<PromotionsManagementPage> {
  String _search = '';
  String _status = 'Tất cả';
  String _money(num amount) {
    final digits = amount.round().toString();
    final buffer = StringBuffer();
    for (var index = 0; index < digits.length; index++) {
      if (index > 0 && (digits.length - index) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(digits[index]);
    }
    return '${buffer.toString()} đ';
  }

  String _dateLabel(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/'
      '${value.month.toString().padLeft(2, '0')}/${value.year}';

  Future<DateTime?> _pickDate(BuildContext context, DateTime initial) {
    final today = DateTime.now();
    return showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 5),
      helpText: 'Chọn ngày áp dụng',
      cancelText: 'Hủy',
      confirmText: 'Chọn ngày',
    );
  }

  Future<void> _showPromotionDialog({
    QueryDocumentSnapshot<Map<String, dynamic>>? promotion,
  }) async {
    final data = promotion?.data() ?? <String, dynamic>{};
    final formKey = GlobalKey<FormState>();
    final codeController = TextEditingController(
      text: data['code']?.toString() ?? '',
    );
    final nameController = TextEditingController(
      text: data['name']?.toString() ?? '',
    );
    final descriptionController = TextEditingController(
      text: data['description']?.toString() ?? '',
    );
    final valueController = TextEditingController(
      text: (data['discountValue'] as num?)?.toInt().toString() ?? '',
    );
    final maxDiscountController = TextEditingController(
      text: (data['maxDiscount'] as num?)?.toInt().toString() ?? '0',
    );
    final minOrderController = TextEditingController(
      text: (data['minOrderValue'] as num?)?.toInt().toString() ?? '0',
    );
    final usageLimitController = TextEditingController(
      text: (data['usageLimit'] as num?)?.toInt().toString() ?? '0',
    );
    final perUserLimitController = TextEditingController(
      text: (data['perUserLimit'] as num?)?.toInt().toString() ?? '1',
    );
    var discountType = data['discountType']?.toString() ?? 'percent';
    var startsAt =
        (data['startsAt'] as Timestamp?)?.toDate() ??
        DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
    var endsAt =
        (data['endsAt'] as Timestamp?)?.toDate() ??
        DateTime.now().add(const Duration(days: 30));
    var isActive = data['isActive'] != false;
    var saving = false;

    try {
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: !saving,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text(
              promotion == null ? 'Tạo chương trình ưu đãi' : 'Cập nhật ưu đãi',
            ),
            content: SizedBox(
              width: 580,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: codeController,
                        enabled: promotion == null,
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 24,
                        decoration: const InputDecoration(
                          labelText: 'Mã ưu đãi *',
                          hintText: 'VD: MEDORA10',
                          prefixIcon: Icon(Icons.confirmation_number_outlined),
                          counterText: '',
                        ),
                        validator: (value) {
                          final code = value?.trim().toUpperCase() ?? '';
                          return RegExp(r'^[A-Z0-9_-]{3,24}$').hasMatch(code)
                              ? null
                              : 'Mã gồm 3–24 ký tự A–Z, số, - hoặc _.';
                        },
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: nameController,
                        maxLength: 100,
                        decoration: const InputDecoration(
                          labelText: 'Tên chương trình *',
                          prefixIcon: Icon(Icons.campaign_outlined),
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Nhập tên chương trình.'
                            : null,
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: descriptionController,
                        maxLength: 500,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Mô tả / điều kiện áp dụng',
                          prefixIcon: Icon(Icons.notes_outlined),
                          alignLabelWithHint: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: discountType,
                        decoration: const InputDecoration(
                          labelText: 'Hình thức giảm',
                          prefixIcon: Icon(Icons.percent_rounded),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'percent',
                            child: Text('Theo phần trăm (%)'),
                          ),
                          DropdownMenuItem(
                            value: 'fixed',
                            child: Text('Số tiền cố định (VNĐ)'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => discountType = value);
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: valueController,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: discountType == 'percent'
                                    ? 'Mức giảm (%) *'
                                    : 'Số tiền giảm (VNĐ) *',
                              ),
                              validator: (value) {
                                final amount = int.tryParse(
                                  value?.trim() ?? '',
                                );
                                if (amount == null ||
                                    amount < 1 ||
                                    (discountType == 'percent' &&
                                        amount > 100) ||
                                    (discountType == 'fixed' &&
                                        amount > 1000000000)) {
                                  return discountType == 'percent'
                                      ? 'Nhập từ 1 đến 100%.'
                                      : 'Nhập số tiền hợp lệ.';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: maxDiscountController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Giảm tối đa (chỉ áp dụng %; 0 = không giới hạn)',
                              ),
                              validator: (value) {
                                final amount = int.tryParse(
                                  value?.trim() ?? '',
                                );
                                return amount == null ||
                                        amount < 0 ||
                                        amount > 1000000000
                                    ? 'Nhập số từ 0 đến 1 tỷ.'
                                    : null;
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: minOrderController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Giá trị đơn tối thiểu (VNĐ)',
                              ),
                              validator: (value) {
                                final amount = int.tryParse(
                                  value?.trim() ?? '',
                                );
                                return amount == null ||
                                        amount < 0 ||
                                        amount > 1000000000
                                    ? 'Nhập số tiền hợp lệ.'
                                    : null;
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: usageLimitController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Tổng lượt (0 = không giới hạn)',
                              ),
                              validator: (value) {
                                final amount = int.tryParse(
                                  value?.trim() ?? '',
                                );
                                final alreadyUsed =
                                    (data['usedCount'] as num?)?.toInt() ?? 0;
                                if (amount == null ||
                                    amount < 0 ||
                                    amount > 10000000) {
                                  return 'Nhập số lượt hợp lệ.';
                                }
                                if (amount > 0 && amount < alreadyUsed) {
                                  return 'Không thể thấp hơn $alreadyUsed lượt đã dùng.';
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: perUserLimitController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Số lần mỗi tài khoản được dùng *',
                        ),
                        validator: (value) {
                          final amount = int.tryParse(value?.trim() ?? '');
                          return amount == null || amount < 1 || amount > 100
                              ? 'Nhập từ 1 đến 100 lần.'
                              : null;
                        },
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final picked = await _pickDate(
                                  dialogContext,
                                  startsAt,
                                );
                                if (picked != null) {
                                  setDialogState(
                                    () => startsAt = DateTime(
                                      picked.year,
                                      picked.month,
                                      picked.day,
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.calendar_month_outlined),
                              label: Text('Bắt đầu\n${_dateLabel(startsAt)}'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final picked = await _pickDate(
                                  dialogContext,
                                  endsAt,
                                );
                                if (picked != null) {
                                  setDialogState(
                                    () => endsAt = DateTime(
                                      picked.year,
                                      picked.month,
                                      picked.day,
                                      23,
                                      59,
                                      59,
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.event_available_outlined),
                              label: Text('Kết thúc\n${_dateLabel(endsAt)}'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: isActive,
                        onChanged: (value) =>
                            setDialogState(() => isActive = value),
                        title: const Text('Đang kích hoạt'),
                        subtitle: const Text(
                          'Tắt chương trình để ngừng nhận mã mới mà không xóa lịch sử đã sử dụng.',
                        ),
                      ),
                      if (promotion != null) ...[
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Đã sử dụng: ${(data['usedCount'] as num?)?.toInt() ?? 0} lượt. Mã không thể đổi sau khi tạo.',
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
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
                        if (!formKey.currentState!.validate()) return;
                        if (!endsAt.isAfter(startsAt)) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Ngày kết thúc phải sau ngày bắt đầu.',
                              ),
                            ),
                          );
                          return;
                        }
                        setDialogState(() => saving = true);
                        final code = codeController.text.trim().toUpperCase();
                        final reference = FirebaseFirestore.instance
                            .collection('promotions')
                            .doc(code);
                        try {
                          if (promotion == null &&
                              (await reference.get()).exists) {
                            throw StateError('PROMOTION_CODE_EXISTS');
                          }
                          final payload = <String, dynamic>{
                            'code': code,
                            'name': nameController.text.trim(),
                            'description': descriptionController.text.trim(),
                            'discountType': discountType,
                            'discountValue': int.parse(
                              valueController.text.trim(),
                            ),
                            'maxDiscount': int.parse(
                              maxDiscountController.text.trim(),
                            ),
                            'minOrderValue': int.parse(
                              minOrderController.text.trim(),
                            ),
                            'startsAt': Timestamp.fromDate(startsAt),
                            'endsAt': Timestamp.fromDate(endsAt),
                            'usageLimit': int.parse(
                              usageLimitController.text.trim(),
                            ),
                            'usedCount':
                                (data['usedCount'] as num?)?.toInt() ?? 0,
                            'perUserLimit': int.parse(
                              perUserLimitController.text.trim(),
                            ),
                            'isActive': isActive,
                            'lastAppointmentId':
                                data['lastAppointmentId']?.toString() ?? '',
                            'updatedAt': FieldValue.serverTimestamp(),
                          };
                          if (promotion == null) {
                            payload['createdAt'] = FieldValue.serverTimestamp();
                          }
                          await reference.set(payload, SetOptions(merge: true));
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext, true);
                          }
                        } on StateError catch (error) {
                          setDialogState(() => saving = false);
                          if (!dialogContext.mounted) return;
                          final message =
                              error.message == 'PROMOTION_CODE_EXISTS'
                              ? 'Mã này đã tồn tại. Hãy chọn mã khác.'
                              : 'Không thể lưu chương trình.';
                          ScaffoldMessenger.of(dialogContext)
                              .showSnackBar(SnackBar(content: Text(message)));
                        } on FirebaseException catch (error) {
                          setDialogState(() => saving = false);
                          if (!dialogContext.mounted) return;
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Không thể lưu ưu đãi: ${error.message ?? error.code}',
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
                label: Text(saving ? 'Đang lưu...' : 'Lưu ưu đãi'),
              ),
            ],
          ),
        ),
      );

      if (saved == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              promotion == null ? 'Đã tạo mã ưu đãi.' : 'Đã cập nhật ưu đãi.',
            ),
          ),
        );
      }
    } finally {
      codeController.dispose();
      nameController.dispose();
      descriptionController.dispose();
      valueController.dispose();
      maxDiscountController.dispose();
      minOrderController.dispose();
      usageLimitController.dispose();
      perUserLimitController.dispose();
    }
  }

  Future<void> _deletePromotion(
    QueryDocumentSnapshot<Map<String, dynamic>> promotion,
  ) async {
    final data = promotion.data();
    final usedCount = (data['usedCount'] as num?)?.toInt() ?? 0;
    if (usedCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Mã đã được sử dụng. Hãy tạm ngưng thay vì xóa để giữ lịch sử.',
          ),
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa mã ưu đãi?'),
        content: Text('Xóa mã ${data['code']}? Mã này chưa có lượt sử dụng.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Giữ lại'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xóa mã'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await FirebaseFirestore.instance
          .collection('promotions')
          .doc(promotion.id)
          .delete();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã xóa mã ưu đãi.')));
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không thể xóa mã: ${error.message ?? error.code}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('promotions').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Không tải được danh sách ưu đãi: ${snapshot.error}'),
            ),
          );
        }
        final promotions = [...?snapshot.data?.docs]
          ..sort(
            (a, b) => (a.data()['code']?.toString() ?? '').compareTo(
              b.data()['code']?.toString() ?? '',
            ),
          );
        final activeCount = promotions
            .where((item) => item.data()['isActive'] == true)
            .length;
        final usedCount = promotions.fold<int>(
          0,
          (total, item) =>
              total + ((item.data()['usedCount'] as num?)?.toInt() ?? 0),
        );
        const normalize = ClinicAssistantService();
        final query = normalize.normalizeMessage(_search);
        final filtered = promotions.where((doc) {
          final data = doc.data();
          final active = data['isActive'] == true;
          final text = normalize.normalizeMessage(
            '${data['name'] ?? ''} ${data['code'] ?? doc.id}',
          );
          return (_status == 'Tất cả' || (_status == 'Đang bật') == active) &&
              text.contains(query);
        }).toList();
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Chương trình khuyến mãi',
                          style: TextStyle(
                            color: _promoInk,
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => _showPromotionDialog(),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Tạo mã'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _PromoMetric(
                        label: 'Chương trình',
                        value: '${promotions.length}',
                      ),
                      _PromoMetric(label: 'Đang bật', value: '$activeCount'),
                      _PromoMetric(label: 'Lượt đã dùng', value: '$usedCount'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  CatalogFilterBar(
                    status: _status,
                    onSearch: (value) => setState(() => _search = value),
                    onStatus: (value) => setState(() => _status = value),
                  ),
                  const SizedBox(height: 14),
                  if (filtered.isEmpty && promotions.isNotEmpty)
                    const Text('Không có ưu đãi phù hợp với bộ lọc.')
                  else if (promotions.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _promoBorder),
                      ),
                      child: const Column(
                        children: [
                          Icon(
                            Icons.local_offer_outlined,
                            size: 42,
                            color: _promoPrimary,
                          ),
                          SizedBox(height: 10),
                          Text(
                            'Chưa có chương trình ưu đãi',
                            style: TextStyle(
                              color: _promoInk,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Tạo mã đầu tiên để bệnh nhân có thể áp dụng khi chọn gói khám.',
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
                    ...filtered.map((promotion) {
                      final data = promotion.data();
                      final code = data['code']?.toString() ?? promotion.id;
                      final name = data['name']?.toString() ?? 'Ưu đãi';
                      final description = data['description']?.toString() ?? '';
                      final type =
                          data['discountType']?.toString() ?? 'percent';
                      final value =
                          (data['discountValue'] as num?)?.toInt() ?? 0;
                      final cap = (data['maxDiscount'] as num?)?.toInt() ?? 0;
                      final used = (data['usedCount'] as num?)?.toInt() ?? 0;
                      final limit = (data['usageLimit'] as num?)?.toInt() ?? 0;
                      final active = data['isActive'] == true;
                      final start = (data['startsAt'] as Timestamp?)?.toDate();
                      final end = (data['endsAt'] as Timestamp?)?.toDate();
                      final startLabel = start == null
                          ? '—'
                          : _dateLabel(start);
                      final endLabel = end == null ? '—' : _dateLabel(end);
                      final limitLabel = limit == 0 ? '∞' : '$limit';
                      final discountLabel = type == 'percent'
                          ? 'Giảm $value%${cap > 0 ? ' · tối đa ${_money(cap)}' : ''}'
                          : 'Giảm ${_money(value)}';
                      return Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(17),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: _promoBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEAF5F1),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    code,
                                    style: const TextStyle(
                                      color: _promoPrimary,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    name,
                                    style: const TextStyle(
                                      color: _promoInk,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                Icon(
                                  active
                                      ? Icons.check_circle_rounded
                                      : Icons.pause_circle_filled_rounded,
                                  color: active ? Colors.green : Colors.orange,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              discountLabel,
                              style: const TextStyle(
                                color: _promoPrimary,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                            if (description.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                description,
                                style: const TextStyle(
                                  color: Colors.black54,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              runSpacing: 6,
                              children: [
                                Text(
                                  'Thời gian: $startLabel – $endLabel',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Colors.black54,
                                  ),
                                ),
                                Text(
                                  'Đã dùng: $used/$limitLabel',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Colors.black54,
                                  ),
                                ),
                                Text(
                                  'Tối thiểu: ${_money((data['minOrderValue'] as num?)?.toInt() ?? 0)}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                TextButton.icon(
                                  onPressed: () => _showPromotionDialog(
                                    promotion: promotion,
                                  ),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 17,
                                  ),
                                  label: const Text('Sửa'),
                                ),
                                TextButton.icon(
                                  onPressed: used == 0
                                      ? () => _deletePromotion(promotion)
                                      : null,
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 17,
                                  ),
                                  label: const Text('Xóa'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PromoMetric extends StatelessWidget {
  final String label;
  final String value;

  const _PromoMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _promoBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.black54, fontSize: 10),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(
              color: _promoInk,
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}
