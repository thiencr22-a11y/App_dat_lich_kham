import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/booking_calculations.dart';
import '../models/enterprise_booking.dart';
import '../services/enterprise_booking_service.dart';

String _formatEnterpriseVnd(int amount) {
  final raw = amount.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    final pos = raw.length - i;
    buffer.write(raw[i]);
    if (pos > 1 && pos % 3 == 1) buffer.write('.');
  }
  return '$bufferđ';
}

typedef BookEnterpriseEmployee = Future<void> Function(
  String bookingId,
  EnterpriseEmployee employee,
);

class BookingTypeSelector extends StatefulWidget {
  final String patientId;
  final List<EnterpriseOption> specialties;
  final List<EnterpriseOption> packages;
  final BookEnterpriseEmployee onBookEmployee;
  final Widget personalForm;

  const BookingTypeSelector({
    super.key,
    required this.patientId,
    required this.specialties,
    required this.packages,
    required this.onBookEmployee,
    required this.personalForm,
  });

  @override
  State<BookingTypeSelector> createState() => _BookingTypeSelectorState();
}

class _BookingTypeSelectorState extends State<BookingTypeSelector> {
  bool enterprise = false;
  bool openedEnterprise = false;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Cá nhân')),
            ButtonSegment(value: true, label: Text('Doanh nghiệp')),
          ],
          selected: {enterprise},
          onSelectionChanged: (value) => setState(() {
            enterprise = value.first;
            if (enterprise) openedEnterprise = true;
          }),
        ),
      ),
      Expanded(
        child: IndexedStack(
          index: enterprise ? 1 : 0,
          children: [
            widget.personalForm,
            if (openedEnterprise)
              EnterpriseBookingForm(
                patientId: widget.patientId,
                specialties: widget.specialties,
                packages: widget.packages,
                onBookEmployee: widget.onBookEmployee,
              )
            else
              const SizedBox.shrink(),
          ],
        ),
      ),
    ],
  );
}

class EnterpriseBookingForm extends StatefulWidget {
  final String patientId;
  final List<EnterpriseOption> specialties;
  final List<EnterpriseOption> packages;
  final BookEnterpriseEmployee onBookEmployee;

  const EnterpriseBookingForm({
    super.key,
    required this.patientId,
    required this.specialties,
    required this.packages,
    required this.onBookEmployee,
  });

  @override
  State<EnterpriseBookingForm> createState() => _EnterpriseBookingFormState();
}

class _EnterpriseBookingFormState extends State<EnterpriseBookingForm> {
  final _form = GlobalKey<FormState>();
  final _fields = {
    for (final key in [
      'company',
      'tax',
      'address',
      'contact',
      'phone',
      'email',
      'note',
    ])
      key: TextEditingController(),
  };
  final _employees = <EnterpriseEmployee>[];
  final _batchPromoController = TextEditingController();
  bool _applyingBatchPromo = false;
  String? _batchPromoMessage;
  bool _batchPromoIsError = false;
  String? _bookingId;
  bool _busy = false;
  String? _result;

  int get _totalPackagePrice =>
      _employees.fold<int>(0, (total, e) => total + e.packagePrice);
  int get _totalDiscount =>
      _employees.fold<int>(0, (total, e) => total + e.discountAmount);
  int get _totalFinalAmount =>
      _employees.fold<int>(0, (total, e) => total + e.finalAmount);

  Future<void> _applyBatchPromo() async {
    final code = _batchPromoController.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9_-]{3,24}$').hasMatch(code)) {
      setState(() {
        _batchPromoIsError = true;
        _batchPromoMessage =
            'Mã ưu đãi gồm 3–24 ký tự A–Z, số, dấu gạch ngang hoặc gạch dưới.';
      });
      return;
    }
    setState(() {
      _applyingBatchPromo = true;
      _batchPromoMessage = null;
      _batchPromoIsError = false;
    });
    try {
      final ref = FirebaseFirestore.instance.collection('promotions').doc(code);
      final snapshot = await ref.get();
      if (!snapshot.exists) throw StateError('PROMOTION_NOT_FOUND');
      final data = snapshot.data() ?? <String, dynamic>{};
      final now = DateTime.now();
      final startsAt = data['startsAt'];
      final endsAt = data['endsAt'];
      if (data['isActive'] != true ||
          startsAt is! Timestamp ||
          endsAt is! Timestamp ||
          now.isBefore(startsAt.toDate()) ||
          now.isAfter(endsAt.toDate())) {
        throw StateError('PROMOTION_EXPIRED');
      }
      final redemption = await ref
          .collection('redemptions')
          .doc(widget.patientId)
          .get();
      final globalLimit = (data['usageLimit'] as num?)?.toInt() ?? 0;
      final globalUsed = (data['usedCount'] as num?)?.toInt() ?? 0;
      final globalRemaining =
          globalLimit > 0 ? (globalLimit - globalUsed) : 999999;
      final userLimit = (data['perUserLimit'] as num?)?.toInt() ?? 1;
      final userUsed = (redemption.data()?['usedCount'] as num?)?.toInt() ?? 0;
      var remaining = globalRemaining < (userLimit - userUsed)
          ? globalRemaining
          : (userLimit - userUsed);
      if (remaining < 1) throw StateError('PROMOTION_LIMIT');
      final minOrder = (data['minOrderValue'] as num?)?.toInt() ?? 0;
      var applied = 0;
      var skipped = 0;
      final updated = <EnterpriseEmployee>[];
      for (final employee in _employees) {
        if (employee.packagePrice < 1 ||
            employee.packagePrice < minOrder ||
            remaining < 1) {
          updated.add(employee);
          skipped++;
          continue;
        }
        final discount = calculateBookingDiscount(
          price: employee.packagePrice,
          type: data['discountType']?.toString() ?? '',
          value: (data['discountValue'] as num?)?.toInt() ?? 0,
          maxDiscount: (data['maxDiscount'] as num?)?.toInt() ?? 0,
        );
        if (discount < 1) {
          updated.add(employee);
          skipped++;
          continue;
        }
        updated.add(
          employee.copyWith(
            promotionId: snapshot.id,
            promotionCode: code,
            discountAmount: discount,
          ),
        );
        applied++;
        remaining--;
      }
      if (!mounted) return;
      setState(() {
        _employees
          ..clear()
          ..addAll(updated);
        _batchPromoIsError = applied == 0;
        _batchPromoMessage = applied == 0
            ? 'Không có nhân viên nào đủ điều kiện áp mã $code.'
            : 'Đã áp mã $code cho $applied nhân viên'
                  '${skipped > 0 ? ' (bỏ qua $skipped người do chưa chọn gói, chưa đạt giá trị tối thiểu hoặc hết lượt).' : '.'}';
      });
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() {
        _batchPromoIsError = true;
        _batchPromoMessage = switch (error.message) {
          'PROMOTION_NOT_FOUND' => 'Không tìm thấy mã ưu đãi này.',
          'PROMOTION_EXPIRED' =>
            'Mã ưu đãi chưa bắt đầu, đã hết hạn hoặc đang tạm ngưng.',
          'PROMOTION_LIMIT' => 'Mã ưu đãi đã hết lượt sử dụng cho tài khoản này.',
          _ => 'Mã ưu đãi không hợp lệ.',
        };
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _batchPromoIsError = true;
        _batchPromoMessage =
            'Không kiểm tra được mã ưu đãi: ${error.message ?? error.code}';
      });
    } finally {
      if (mounted) setState(() => _applyingBatchPromo = false);
    }
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    _batchPromoController.dispose();
    super.dispose();
  }

  Widget _field(
    String key,
    String label, {
    bool requiredField = true,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: _fields[key],
      maxLines: lines,
      enabled: _bookingId == null && !_busy,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      validator: (value) => requiredField && (value?.trim().isEmpty ?? true)
          ? 'Vui lòng nhập $label'
          : null,
    ),
  );

  Future<void> _editEmployee([int? index]) async {
    final usedPromoCounts = <String, int>{};
    for (var i = 0; i < _employees.length; i++) {
      if (i == index) continue;
      final code = _employees[i].promotionId;
      if (code.isNotEmpty) {
        usedPromoCounts[code] = (usedPromoCounts[code] ?? 0) + 1;
      }
    }
    final result = await showDialog<EnterpriseEmployee>(
      context: context,
      builder: (_) => _EmployeeDialog(
        ownerId: widget.patientId,
        usedPromoCounts: usedPromoCounts,
        specialties: widget.specialties,
        packages: widget.packages,
        initial: index == null ? null : _employees[index],
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _employees.add(result);
      } else {
        _employees[index] = result;
      }
    });
  }

  String _value(String key) => _fields[key]!.text.trim();

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    if (_bookingId == null &&
        [
          'company',
          'tax',
          'address',
          'contact',
          'phone',
        ].any((key) => _value(key).isEmpty)) {
      setState(
        () => _result =
            'Vui lòng nhập đủ thông tin doanh nghiệp và người liên hệ.',
      );
      return;
    }
    if (_bookingId == null &&
        !RegExp(r'^\+?[0-9]{9,15}$').hasMatch(_value('phone'))) {
      setState(
        () => _result = 'Số điện thoại liên hệ phải có từ 9 đến 15 chữ số.',
      );
      return;
    }
    if (_employees.isEmpty && _bookingId == null) {
      setState(() => _result = 'Hãy thêm ít nhất một nhân viên.');
      return;
    }
    if (_bookingId == null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Xác nhận đợt khám'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_value('company')),
                Text('Liên hệ · ${_value('contact')} · ${_value('phone')}'),
                const SizedBox(height: 10),
                for (final employee in _employees)
                  Text(
                    '${employee.fullName} · ${employee.specialty} · '
                    '${employee.date} ${employee.time}'
                    ' · ${employee.preferredDoctorName.isEmpty ? 'Tự động phân công' : employee.preferredDoctorName}'
                    '${employee.packageName.isEmpty ? '' : ' · ${employee.packageName}'}'
                    '${employee.promotionCode.isEmpty ? '' : ' · Mã ${employee.promotionCode}'}',
                  ),
                if (_totalPackagePrice > 0) ...[
                  const Divider(height: 18),
                  Text('Tổng giá gói: ${_formatEnterpriseVnd(_totalPackagePrice)}'),
                  if (_totalDiscount > 0)
                    Text('Tổng giảm giá: -${_formatEnterpriseVnd(_totalDiscount)}'),
                  Text(
                    'Thành tiền dự kiến: ${_formatEnterpriseVnd(_totalFinalAmount)}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Xác nhận'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final service = EnterpriseBookingService();
      _bookingId ??= await service.create(
        widget.patientId,
        EnterpriseContact(
          companyName: _value('company'),
          taxCode: _value('tax'),
          address: _value('address'),
          contactName: _value('contact'),
          phone: _value('phone'),
          email: _value('email'),
          note: _value('note'),
        ),
        _employees,
      );
      final failures = await service.bookPending(
        _bookingId!,
        widget.onBookEmployee,
      );
      if (mounted) {
        setState(
          () => _result = failures.isEmpty
              ? 'Đã đặt lịch cho tất cả nhân viên.'
              : 'Một số lịch chưa đặt được. Có thể thử lại các lịch chưa đặt.\n${failures.join('\n')}',
        );
      }
    } catch (error) {
      debugPrint('ENTERPRISE_BOOKING_SUBMIT_ERROR: $error');
      if (mounted) {
        setState(
          () => _result = _bookingId == null
              ? 'Chưa xác nhận được việc lưu đợt khám. Thông tin đã nhập vẫn được giữ. '
                    'Vui lòng kiểm tra danh sách đợt khám trước khi thử lại để tránh trùng.'
              : 'Đợt khám đã được tạo nhưng chưa xác nhận được tất cả lịch. '
                    'Hãy kiểm tra danh sách và thử lại các lịch còn chờ.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _reset() => setState(() {
    _bookingId = null;
    _result = null;
    _employees.clear();
    for (final field in _fields.values) {
      field.clear();
    }
  });

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Khám doanh nghiệp',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        _field('company', 'Tên doanh nghiệp'),
        _field('tax', 'Mã số thuế'),
        _field('address', 'Địa chỉ doanh nghiệp'),
        _field('contact', 'Người liên hệ'),
        _field('phone', 'Số điện thoại liên hệ'),
        _field('email', 'Email liên hệ', requiredField: false),
        _field('note', 'Ghi chú', requiredField: false, lines: 2),
        const SizedBox(height: 8),
        Text(
          'Nhân viên (${_employees.length}/50)',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (var i = 0; i < _employees.length; i++)
          ListTile(
            title: Text(_employees[i].fullName),
            subtitle: Text(
              '${_employees[i].specialty} · ${_employees[i].date} ${_employees[i].time}'
              ' · ${_employees[i].preferredDoctorName.isEmpty ? 'Tự động phân công' : _employees[i].preferredDoctorName}'
              '${_employees[i].packageName.isEmpty ? '' : ' · ${_employees[i].packageName}'}'
              '${_employees[i].promotionCode.isEmpty ? '' : ' · Mã ${_employees[i].promotionCode}'}',
            ),
            trailing: _bookingId == null && !_busy
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: () => _editEmployee(i),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        onPressed: () => setState(() => _employees.removeAt(i)),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  )
                : null,
          ),
        if (_bookingId == null && _employees.length < 50)
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _editEmployee(),
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Thêm nhân viên'),
          ),
        if (_bookingId == null && _employees.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _batchPromoController,
                  enabled: !_busy && !_applyingBatchPromo,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Áp mã khuyến mãi cho cả đợt',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: _busy || _applyingBatchPromo ? null : _applyBatchPromo,
                child: _applyingBatchPromo
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Áp cho cả đợt'),
              ),
            ],
          ),
          if (_batchPromoMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _batchPromoMessage!,
                style: TextStyle(
                  fontSize: 12,
                  color: _batchPromoIsError
                      ? Colors.red.shade700
                      : const Color(0xFF0A6B4F),
                ),
              ),
            ),
        ],
        if (_totalPackagePrice > 0) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Tổng giá gói: ${_formatEnterpriseVnd(_totalPackagePrice)}'),
                  if (_totalDiscount > 0)
                    Text(
                      'Tổng giảm giá: -${_formatEnterpriseVnd(_totalDiscount)}',
                      style: const TextStyle(color: Color(0xFF0A6B4F)),
                    ),
                  Text(
                    'Thành tiền dự kiến: ${_formatEnterpriseVnd(_totalFinalAmount)}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(
            _busy
                ? 'Đang xử lý…'
                : _bookingId == null
                ? 'Đăng ký và đặt lịch'
                : 'Thử lại lịch chưa đặt',
          ),
        ),
        if (_result != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_result!),
          ),
        if (_bookingId != null && !_busy)
          TextButton(onPressed: _reset, child: const Text('Tạo đợt mới')),
        const Divider(height: 32),
        EnterpriseBookingsList(
          ownerId: widget.patientId,
          onBookEmployee: widget.onBookEmployee,
        ),
      ],
    ),
  );
}

class _EmployeeDialog extends StatefulWidget {
  final String ownerId;
  final Map<String, int> usedPromoCounts;
  final List<EnterpriseOption> specialties;
  final List<EnterpriseOption> packages;
  final EnterpriseEmployee? initial;

  const _EmployeeDialog({
    required this.ownerId,
    this.usedPromoCounts = const {},
    required this.specialties,
    required this.packages,
    this.initial,
  });

  @override
  State<_EmployeeDialog> createState() => _EmployeeDialogState();
}

class _EmployeeDialogState extends State<_EmployeeDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial?.fullName);
  late final _phone = TextEditingController(text: widget.initial?.phone);
  late final _code = TextEditingController(text: widget.initial?.employeeCode);
  late final _promoController = TextEditingController(
    text: widget.initial?.promotionCode,
  );
  String specialtyId = '';
  String packageId = '';
  String _appliedPromoId = '';
  String _appliedPromoCode = '';
  String _appliedPromoName = '';
  int _appliedPromoDiscount = 0;
  bool _applyingPromo = false;
  String? _promoMessage;
  bool _promoIsError = false;
  DateTime? date;
  TimeOfDay? time;
  String preferredDoctorId = '';
  String preferredDoctorName = '';
  Future<({Map<String, Map<String, int>> slots, Map<String, String> doctorNames})>?
  _availability;
  String? _availabilityMessage;
  bool _checking = false;

  int get _selectedPackagePrice {
    for (final p in widget.packages) {
      if (p.id == packageId) return p.price;
    }
    return 0;
  }

  void _clearPromo() {
    _appliedPromoId = '';
    _appliedPromoCode = '';
    _appliedPromoName = '';
    _appliedPromoDiscount = 0;
    _promoMessage = null;
    _promoIsError = false;
  }

  Future<void> _applyPromo() async {
    if (_selectedPackagePrice < 1) {
      setState(() {
        _promoIsError = true;
        _promoMessage = 'Mã ưu đãi chỉ áp dụng khi chọn gói khám có giá.';
      });
      return;
    }
    final code = _promoController.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9_-]{3,24}$').hasMatch(code)) {
      setState(() {
        _promoIsError = true;
        _promoMessage =
            'Mã ưu đãi gồm 3–24 ký tự A–Z, số, dấu gạch ngang hoặc gạch dưới.';
      });
      return;
    }
    setState(() {
      _applyingPromo = true;
      _promoMessage = null;
      _promoIsError = false;
    });
    try {
      final ref = FirebaseFirestore.instance.collection('promotions').doc(code);
      final snapshot = await ref.get();
      if (!snapshot.exists) throw StateError('PROMOTION_NOT_FOUND');
      final data = snapshot.data() ?? <String, dynamic>{};
      final now = DateTime.now();
      final startsAt = data['startsAt'];
      final endsAt = data['endsAt'];
      if (data['isActive'] != true ||
          startsAt is! Timestamp ||
          endsAt is! Timestamp ||
          now.isBefore(startsAt.toDate()) ||
          now.isAfter(endsAt.toDate())) {
        throw StateError('PROMOTION_EXPIRED');
      }
      final limit = (data['usageLimit'] as num?)?.toInt() ?? 0;
      final used = (data['usedCount'] as num?)?.toInt() ?? 0;
      final pendingInForm = widget.usedPromoCounts[snapshot.id] ?? 0;
      if (limit > 0 && used + pendingInForm >= limit) {
        throw StateError('PROMOTION_EXHAUSTED');
      }
      final redemption = await ref
          .collection('redemptions')
          .doc(widget.ownerId)
          .get();
      final userUsed = (redemption.data()?['usedCount'] as num?)?.toInt() ?? 0;
      final userLimit = (data['perUserLimit'] as num?)?.toInt() ?? 1;
      if (userUsed + pendingInForm >= userLimit) {
        throw StateError('PROMOTION_USER_LIMIT');
      }
      final minOrder = (data['minOrderValue'] as num?)?.toInt() ?? 0;
      if (_selectedPackagePrice < minOrder) {
        throw StateError('PROMOTION_MIN_ORDER');
      }
      final discount = calculateBookingDiscount(
        price: _selectedPackagePrice,
        type: data['discountType']?.toString() ?? '',
        value: (data['discountValue'] as num?)?.toInt() ?? 0,
        maxDiscount: (data['maxDiscount'] as num?)?.toInt() ?? 0,
      );
      if (discount < 1 || (data['name']?.toString().trim() ?? '').isEmpty) {
        throw StateError('PROMOTION_INVALID');
      }
      if (!mounted) return;
      setState(() {
        _appliedPromoId = snapshot.id;
        _appliedPromoCode = code;
        _appliedPromoName = data['name']?.toString() ?? 'Ưu đãi';
        _appliedPromoDiscount = discount;
        _promoIsError = false;
        _promoMessage =
            'Đã áp dụng $code ($_appliedPromoName) · giảm ${_formatEnterpriseVnd(discount)} '
            '· còn ${_formatEnterpriseVnd(_selectedPackagePrice - discount)}';
      });
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() {
        _clearPromo();
        _promoIsError = true;
        _promoMessage = switch (error.message) {
          'PROMOTION_NOT_FOUND' => 'Không tìm thấy mã ưu đãi này.',
          'PROMOTION_EXPIRED' =>
            'Mã ưu đãi chưa bắt đầu, đã hết hạn hoặc đang tạm ngưng.',
          'PROMOTION_EXHAUSTED' => 'Mã ưu đãi đã hết lượt sử dụng.',
          'PROMOTION_USER_LIMIT' =>
            'Tài khoản đã hết lượt dùng mã này (tính cả nhân viên đã thêm trong đợt).',
          'PROMOTION_MIN_ORDER' =>
            'Gói khám chưa đạt giá trị tối thiểu để áp dụng mã.',
          _ => 'Mã ưu đãi không hợp lệ.',
        };
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _clearPromo();
        _promoIsError = true;
        _promoMessage =
            'Không kiểm tra được mã ưu đãi: ${error.message ?? error.code}';
      });
    } finally {
      if (mounted) setState(() => _applyingPromo = false);
    }
  }

  void _loadAvailability() {
    if (specialtyId.isEmpty || date == null) {
      _availability = null;
      return;
    }
    _availability = EnterpriseBookingService().availableSlotsWithDoctors(
      specialtyId,
      _dateKey(date!),
    );
  }

  Widget _availableTimes() {
    final future = _availability;
    if (future == null) {
      return const Text('Chọn chuyên khoa và ngày để xem giờ còn bác sĩ.');
    }
    return FutureBuilder<
      ({Map<String, Map<String, int>> slots, Map<String, String> doctorNames})
    >(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LinearProgressIndicator();
        }
        if (snapshot.hasError) {
          return Column(
            children: [
              const Text('Không tải được giờ khám. Vui lòng thử lại.'),
              TextButton(
                onPressed: _refreshAvailability,
                child: const Text('Tải lại'),
              ),
            ],
          );
        }
        final data =
            snapshot.data ??
            (
              slots: <String, Map<String, int>>{},
              doctorNames: <String, String>{},
            );
        final slots = data.slots;
        final doctorNames = data.doctorNames;
        final times = slots.keys.toList()..sort();
        final selectedTimeKey = time == null ? '' : _timeKey(time!);
        final doctorsForTime = selectedTimeKey.isEmpty
            ? <String, int>{}
            : (slots[selectedTimeKey] ?? <String, int>{});
        final validDoctorIds = doctorsForTime.keys.toList()
          ..sort(
            (a, b) => (doctorNames[a] ?? a).compareTo(doctorNames[b] ?? b),
          );
        final effectiveDoctorId = validDoctorIds.contains(preferredDoctorId)
            ? preferredDoctorId
            : '';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: Text('Giờ khám còn chỗ')),
                IconButton(
                  tooltip: 'Cập nhật giờ khám',
                  onPressed: _refreshAvailability,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (times.isEmpty)
              const Text(
                'Không có bác sĩ còn chỗ trong ngày này. Hãy chọn ngày hoặc chuyên khoa khác.',
              )
            else
              Wrap(
                spacing: 8,
                children: [
                  for (final value in times)
                    ChoiceChip(
                      label: Text(
                        '$value · ${slots[value]!.values.fold<int>(0, (a, b) => a + b)} chỗ · ${slots[value]!.length} BS',
                      ),
                      selected: time != null && _timeKey(time!) == value,
                      onSelected: (_) => setState(() {
                        final parts = value.split(':');
                        time = TimeOfDay(
                          hour: int.parse(parts[0]),
                          minute: int.parse(parts[1]),
                        );
                        if (!(slots[value]?.containsKey(preferredDoctorId) ??
                            false)) {
                          preferredDoctorId = '';
                          preferredDoctorName = '';
                        }
                      }),
                    ),
                ],
              ),
            if (time != null && validDoctorIds.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('$selectedTimeKey|$effectiveDoctorId'),
                initialValue: effectiveDoctorId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Bác sĩ'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Tự động phân công (app tự chọn)'),
                  ),
                  for (final doctorId in validDoctorIds)
                    DropdownMenuItem(
                      value: doctorId,
                      child: Text(
                        '${doctorNames[doctorId] ?? doctorId} · còn ${doctorsForTime[doctorId]} chỗ',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() {
                  preferredDoctorId = value ?? '';
                  preferredDoctorName = preferredDoctorId.isEmpty
                      ? ''
                      : (doctorNames[preferredDoctorId] ?? '');
                }),
              ),
            ],
          ],
        );
      },
    );
  }

  void _refreshAvailability() => setState(() {
    time = null;
    preferredDoctorId = '';
    preferredDoctorName = '';
    _availabilityMessage = null;
    _loadAvailability();
  });

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      specialtyId = initial.specialtyId;
      packageId = initial.packageId;
      preferredDoctorId = initial.preferredDoctorId;
      preferredDoctorName = initial.preferredDoctorName;
      _appliedPromoId = initial.promotionId;
      _appliedPromoCode = initial.promotionCode;
      _appliedPromoDiscount = initial.discountAmount;
      if (_appliedPromoCode.isNotEmpty) {
        _promoMessage = 'Đang áp dụng mã $_appliedPromoCode';
      }
      date = DateTime.tryParse(initial.dateKey);
      final parts = initial.time.split(':');
      if (parts.length == 2) {
        time = TimeOfDay(
          hour: int.tryParse(parts[0]) ?? 0,
          minute: int.tryParse(parts[1]) ?? 0,
        );
      }
      _loadAvailability();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _code.dispose();
    _promoController.dispose();
    super.dispose();
  }

  String _dateKey(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  String _timeKey(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: date != null && !date!.isBefore(today) ? date! : today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 90)),
    );
    if (picked != null && mounted) {
      setState(() {
        date = picked;
        time = null;
        preferredDoctorId = '';
        preferredDoctorName = '';
        _loadAvailability();
      });
    }
  }

  Future<void> _save() async {
    if (_checking) return;
    if (!_form.currentState!.validate() || date == null || time == null) {
      setState(() {});
      return;
    }
    String resolvedDoctorId = '';
    String resolvedDoctorName = '';
    setState(() => _checking = true);
    try {
      final availability = await _availability;
      if (!mounted) return;
      final slots = availability?.slots;
      final timeKey = _timeKey(time!);
      if (slots == null || !slots.containsKey(timeKey)) {
        setState(() {
          time = null;
          preferredDoctorId = '';
          preferredDoctorName = '';
          _availabilityMessage = 'Giờ này không còn bác sĩ. Hãy chọn giờ khác.';
        });
        return;
      }
      if (preferredDoctorId.isNotEmpty) {
        if (!slots[timeKey]!.containsKey(preferredDoctorId)) {
          setState(() {
            preferredDoctorId = '';
            preferredDoctorName = '';
            _availabilityMessage =
                'Bác sĩ đã chọn không còn chỗ ở giờ này. Hãy chọn bác sĩ khác hoặc để app tự chọn.';
          });
          return;
        }
        resolvedDoctorId = preferredDoctorId;
        resolvedDoctorName =
            availability?.doctorNames[preferredDoctorId] ?? preferredDoctorName;
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _availabilityMessage =
              'Chưa kiểm tra được giờ khám. Hãy tải lại.',
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _checking = false);
    }
    if (!mounted) return;
    final specialty = widget.specialties.firstWhere(
      (item) => item.id == specialtyId,
    );
    final package = widget.packages.where((item) => item.id == packageId);
    final d = date!;
    Navigator.of(context).pop(
      EnterpriseEmployee(
        fullName: _name.text.trim(),
        phone: _phone.text.trim(),
        employeeCode: _code.text.trim(),
        specialtyId: specialty.id,
        specialty: specialty.name,
        packageId: packageId,
        packageName: package.isEmpty ? '' : package.first.name,
        packagePrice: package.isEmpty ? 0 : package.first.price,
        discountAmount: packageId.isEmpty ? 0 : _appliedPromoDiscount,
        preferredDoctorId: resolvedDoctorId,
        preferredDoctorName: resolvedDoctorName,
        promotionId: packageId.isEmpty ? '' : _appliedPromoId,
        promotionCode: packageId.isEmpty ? '' : _appliedPromoCode,
        dateKey: _dateKey(d),
        date:
            '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}',
        time: _timeKey(time!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initial == null ? 'Thêm nhân viên' : 'Sửa nhân viên'),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Họ và tên'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Nhập họ tên'
                    : null,
              ),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Số điện thoại nếu có',
                ),
                validator: (value) {
                  final phone = value?.trim() ?? '';
                  return phone.isNotEmpty &&
                          !RegExp(r'^\+?[0-9]{9,15}$').hasMatch(phone)
                      ? 'Số điện thoại không hợp lệ'
                      : null;
                },
              ),
              TextFormField(
                controller: _code,
                decoration: const InputDecoration(
                  labelText: 'Mã nhân viên nếu có',
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: widget.specialties.any((s) => s.id == specialtyId)
                    ? specialtyId
                    : null,
                decoration: const InputDecoration(labelText: 'Chuyên khoa'),
                items: widget.specialties
                    .map(
                      (s) => DropdownMenuItem(value: s.id, child: Text(s.name)),
                    )
                    .toList(),
                onChanged: (value) => setState(() {
                  specialtyId = value ?? '';
                  time = null;
                  preferredDoctorId = '';
                  preferredDoctorName = '';
                  _availabilityMessage = null;
                  _loadAvailability();
                }),
                validator: (value) => value == null ? 'Chọn chuyên khoa' : null,
              ),
              DropdownButtonFormField<String>(
                initialValue: widget.packages.any((p) => p.id == packageId)
                    ? packageId
                    : '',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Gói khám'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Không chọn gói'),
                  ),
                  ...widget.packages.map(
                    (p) => DropdownMenuItem(
                      value: p.id,
                      child: Text(
                        p.price > 0
                            ? '${p.name} · ${_formatEnterpriseVnd(p.price)}'
                            : p.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (value) => setState(() {
                  packageId = value ?? '';
                  _clearPromo();
                  _promoController.clear();
                }),
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _promoController,
                      enabled: packageId.isNotEmpty && !_applyingPromo,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: 'Mã khuyến mãi (nếu có)',
                        helperText: packageId.isEmpty
                            ? 'Chọn gói khám có giá để nhập mã ưu đãi.'
                            : null,
                      ),
                      onChanged: (value) {
                        if (_appliedPromoId.isNotEmpty &&
                            value.trim().toUpperCase() != _appliedPromoCode) {
                          setState(_clearPromo);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: FilledButton.tonal(
                      onPressed: packageId.isEmpty || _applyingPromo
                          ? null
                          : _applyPromo,
                      child: _applyingPromo
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Áp dụng'),
                    ),
                  ),
                ],
              ),
              if (_promoMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _promoMessage!,
                          style: TextStyle(
                            fontSize: 12,
                            color: _promoIsError
                                ? Colors.red.shade700
                                : const Color(0xFF0A6B4F),
                          ),
                        ),
                      ),
                      if (_appliedPromoId.isNotEmpty)
                        IconButton(
                          tooltip: 'Bỏ mã',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() {
                            _clearPromo();
                            _promoController.clear();
                          }),
                          icon: const Icon(Icons.close, size: 16),
                        ),
                    ],
                  ),
                ),
              TextButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(date == null ? 'Chọn ngày khám' : _dateKey(date!)),
              ),
              _availableTimes(),
              if (_availabilityMessage != null) Text(_availabilityMessage!),
              if (date == null || time == null)
                const Text(
                  'Cần chọn ngày và giờ khám.',
                  style: TextStyle(fontSize: 11),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: _checking ? null : _save,
        child: const Text('Lưu nhân viên'),
      ),
    ],
  );
}

class EnterpriseBookingsList extends StatefulWidget {
  final String? ownerId;
  final BookEnterpriseEmployee? onBookEmployee;
  final String companyFilter;
  final String dateFilter;
  final String statusFilter;

  const EnterpriseBookingsList({
    super.key,
    this.ownerId,
    this.onBookEmployee,
    this.companyFilter = '',
    this.dateFilter = '',
    this.statusFilter = '',
  });

  @override
  State<EnterpriseBookingsList> createState() => _EnterpriseBookingsListState();
}

class _EnterpriseBookingsListState extends State<EnterpriseBookingsList> {
  int _reload = 0;

  @override
  Widget build(BuildContext context) {
    final service = EnterpriseBookingService();
    Query<Map<String, dynamic>> query = service.bookings;
    if (widget.ownerId != null) {
      query = query.where('ownerId', isEqualTo: widget.ownerId);
    }
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      key: ValueKey(_reload),
      stream: query.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Column(
            children: [
              const Text('Chưa tải được danh sách đợt khám.'),
              TextButton.icon(
                onPressed: () => setState(() => _reload++),
                icon: const Icon(Icons.refresh),
                label: const Text('Tải lại'),
              ),
            ],
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snapshot.data!.docs.where((doc) {
          final name =
              doc.data()['companyName']?.toString().toLowerCase() ?? '';
          return name.contains(widget.companyFilter.trim().toLowerCase());
        }).toList();
        if (docs.isEmpty) return const Text('Chưa có đợt khám doanh nghiệp.');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final doc in docs)
              _EnterpriseBookingTile(
                key: ValueKey(doc.id),
                bookingId: doc.id,
                data: doc.data(),
                onBookEmployee: widget.onBookEmployee,
                dateFilter: widget.dateFilter,
                statusFilter: widget.statusFilter,
              ),
          ],
        );
      },
    );
  }
}

class _EnterpriseBookingTile extends StatefulWidget {
  final String bookingId;
  final Map<String, dynamic> data;
  final BookEnterpriseEmployee? onBookEmployee;
  final String dateFilter;
  final String statusFilter;

  const _EnterpriseBookingTile({
    super.key,
    required this.bookingId,
    required this.data,
    this.onBookEmployee,
    this.dateFilter = '',
    this.statusFilter = '',
  });

  @override
  State<_EnterpriseBookingTile> createState() => _EnterpriseBookingTileState();
}

class _EnterpriseBookingTileState extends State<_EnterpriseBookingTile> {
  bool _busy = false;

  Future<void> _retry() async {
    setState(() => _busy = true);
    try {
      final failures = await EnterpriseBookingService().bookPending(
        widget.bookingId,
        widget.onBookEmployee!,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            failures.isEmpty ? 'Đã đặt các lịch còn lại.' : failures.join('\n'),
          ),
        ),
      );
    } catch (error) {
      debugPrint('ENTERPRISE_BOOKING_RETRY_ERROR: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(enterpriseBookingFailureMessage(error))),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _cancelEmployee(EnterpriseEmployee employee) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hủy lịch khám nhân viên'),
        content: Text(
          'Hủy lịch khám của ${employee.fullName} vào ${employee.date} ${employee.time}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xác nhận hủy'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await EnterpriseBookingService().cancelEmployeeAppointment(
        bookingId: widget.bookingId,
        employee: employee,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã hủy lịch của ${employee.fullName}.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Chưa hủy được lịch: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: ExpansionTile(
      title: Text(widget.data['companyName']?.toString() ?? 'Doanh nghiệp'),
      subtitle: Text(
        '${widget.data['employeeCount'] ?? 0} nhân viên · ${widget.data['contactName'] ?? ''}',
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            'Mã số thuế · ${widget.data['taxCode'] ?? ''}\n'
            'Địa chỉ · ${widget.data['address'] ?? ''}\n'
            'Liên hệ · ${widget.data['contactPhone'] ?? ''} · ${widget.data['contactEmail'] ?? ''}\n'
            'Ghi chú · ${widget.data['note'] ?? ''}',
          ),
        ),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: EnterpriseBookingService().bookings
              .doc(widget.bookingId)
              .collection('employees')
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Text('Chưa tải được danh sách nhân viên.');
            }
            if (!snapshot.hasData) {
              return const CircularProgressIndicator();
            }
            final employees = snapshot.data!.docs
                .map((doc) => EnterpriseEmployee.fromMap(doc.id, doc.data()))
                .where(
                  (employee) =>
                      (widget.dateFilter.isEmpty ||
                          employee.dateKey == widget.dateFilter) &&
                      (widget.statusFilter.isEmpty ||
                          (widget.statusFilter == 'pending'
                              ? employee.status == 'pending'
                              : employee.appointmentStatus ==
                                    widget.statusFilter)),
                )
                .toList();
            if (employees.isEmpty) {
              return const Text('Không có nhân viên khớp bộ lọc.');
            }
            final totalPrice = employees.fold<int>(
              0,
              (total, e) => total + e.packagePrice,
            );
            final totalDiscount = employees.fold<int>(
              0,
              (total, e) => total + e.discountAmount,
            );
            final totalFinal = employees.fold<int>(
              0,
              (total, e) => total + e.finalAmount,
            );
            return Column(
              children: [
                if (totalPrice > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Tổng giá gói: ${_formatEnterpriseVnd(totalPrice)}'
                        '${totalDiscount > 0 ? ' · Giảm: -${_formatEnterpriseVnd(totalDiscount)}' : ''}'
                        ' · Thành tiền: ${_formatEnterpriseVnd(totalFinal)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                for (final employee in employees)
                  ListTile(
                    title: Text(employee.fullName),
                    subtitle: Text(
                      '${employee.specialty} · ${employee.date} ${employee.time}\n'
                      '${[
                        if (employee.assignedDoctorName.isNotEmpty)
                          'BS: ${employee.assignedDoctorName}'
                        else if (employee.preferredDoctorName.isNotEmpty)
                          'BS mong muốn: ${employee.preferredDoctorName}'
                        else
                          'Tự động phân công',
                        employee.packageName,
                        if (employee.promotionCode.isNotEmpty)
                          'Mã ${employee.promotionCode}',
                        if (employee.packagePrice > 0)
                          _formatEnterpriseVnd(employee.finalAmount),
                      ].where((s) => s.isNotEmpty).join(' · ')}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          employee.status == 'booked'
                              ? (employee.appointmentStatus.isEmpty
                                    ? 'Đã đặt'
                                    : employee.appointmentStatus)
                              : 'Chờ đặt',
                        ),
                        if (employee.status == 'booked' &&
                            (employee.appointmentStatus == 'Chờ xác nhận' ||
                                employee.appointmentStatus == 'Đã xác nhận'))
                          IconButton(
                            tooltip: 'Hủy lịch',
                            onPressed: _busy
                                ? null
                                : () => _cancelEmployee(employee),
                            icon: const Icon(
                              Icons.cancel_outlined,
                              color: Colors.red,
                              size: 20,
                            ),
                          ),
                      ],
                    ),
                  ),
                if (widget.onBookEmployee != null &&
                    employees.any((e) => e.status == 'pending'))
                  TextButton(
                    onPressed: _busy ? null : _retry,
                    child: const Text('Thử lại lịch chưa đặt'),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}
