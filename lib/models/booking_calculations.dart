/// Shared calculations for the booking preview and transaction.
int calculateBookingDiscount({
  required int price,
  required String type,
  required int value,
  int maxDiscount = 0,
}) {
  if (price <= 0 || value <= 0) return 0;
  var discount = switch (type) {
    'percent' => (price * value / 100).floor(),
    'fixed' => value,
    _ => 0,
  };
  if (type == 'percent' && maxDiscount > 0 && discount > maxDiscount) {
    discount = maxDiscount;
  }
  return discount.clamp(0, price).toInt();
}

({int count, int next}) bookingSlotCounters(
  bool exists,
  Map<String, dynamic> data,
) {
  if (!exists) return (count: 0, next: 1);
  final legacyBooked =
      data['status'] == 'booked' && data['bookedCount'] == null;
  final count =
      (data['bookedCount'] as num?)?.toInt() ?? (legacyBooked ? 1 : 0);
  final next = (data['nextQueueNumber'] as num?)?.toInt() ?? count + 1;
  return (count: count, next: next);
}
