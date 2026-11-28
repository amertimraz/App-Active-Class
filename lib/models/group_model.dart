// lib/models/group_model.dart

/// نوع تسعير المجموعة — بيحدد معنى حقل [Group.price]:
/// شهري = سعر الاشتراك الشهري الثابت.
/// بالحصة = سعر الحصة الواحدة (المستحق بيتحسب من عدد الحصص المحضورة).
class GroupPricingType {
  static const monthly = 'monthly';
  static const perSession = 'per_session';
}

class Group {
  final int? id;
  final String name;
  final String? code; // optional unique code
  final double? price; // شهري: سعر الاشتراك — بالحصة: سعر الحصة الواحدة
  final int? color; // ARGB int
  final String? icon; // icon name key
  final String? schedule; // optional text/json
  final DateTime? createdAt;
  final String pricingType; // GroupPricingType.monthly / perSession
  final String? whatsappLink; // رابط جروب واتساب المجموعة (اختياري) — v40
  final String? center; // اسم السنتر (اختياري) — v44، تنظيم وفلترة بس
  // spec 059 — يوم نزول المديونية الخاص (1..28)؛ null = زي الإعدادات العامة — v46.
  final int? billingDay;

  Group({
    this.id,
    required this.name,
    this.code,
    this.price,
    this.color,
    this.icon,
    this.schedule,
    this.createdAt,
    this.pricingType = GroupPricingType.monthly,
    this.whatsappLink,
    this.center,
    this.billingDay,
  });

  bool get isPerSession => pricingType == GroupPricingType.perSession;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'code': code,
      'price': price,
      'color': color,
      'icon': icon,
      'schedule': schedule,
      'created_at': createdAt?.toIso8601String(),
      'pricing_type': pricingType,
      'whatsapp_link': whatsappLink,
      'center': center,
      'billing_day': billingDay,
    };
  }

  factory Group.fromMap(Map<String, dynamic> map) {
    return Group(
      id: map['id'] as int?,
      name: map['name'] as String,
      code: map['code'] as String?,
      price: map['price'] == null ? null : (map['price'] as num).toDouble(),
      color: map['color'] as int?,
      icon: map['icon'] as String?,
      schedule: map['schedule'] as String?,
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'] as String)
          : null,
      pricingType:
          map['pricing_type'] as String? ?? GroupPricingType.monthly,
      whatsappLink: map['whatsapp_link'] as String?,
      center: map['center'] as String?,
      billingDay: _readBillingDay(map['billing_day']),
    );
  }

  Group copyWith({
    int? id,
    String? name,
    String? code,
    double? price,
    int? color,
    String? icon,
    String? schedule,
    DateTime? createdAt,
    String? pricingType,
    String? whatsappLink,
    bool clearWhatsappLink = false,
    String? center,
    bool clearCenter = false,
    int? billingDay,
    bool clearBillingDay = false,
  }) {
    return Group(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
      price: price ?? this.price,
      color: color ?? this.color,
      icon: icon ?? this.icon,
      schedule: schedule ?? this.schedule,
      createdAt: createdAt ?? this.createdAt,
      pricingType: pricingType ?? this.pricingType,
      whatsappLink:
          clearWhatsappLink ? null : (whatsappLink ?? this.whatsappLink),
      center: clearCenter ? null : (center ?? this.center),
      billingDay:
          clearBillingDay ? null : (billingDay ?? this.billingDay),
    );
  }

  /// قيمة خارج 1..28 (بيانات خارجية/تالفة) بتتعامل كـ«زي العام».
  static int? _readBillingDay(Object? v) {
    final n = (v as num?)?.toInt();
    if (n == null || n < 1 || n > 28) return null;
    return n;
  }

  @override
  String toString() =>
      'Group(id: $id, name: $name, code: $code, price: $price, color: $color, icon: $icon, schedule: $schedule, createdAt: $createdAt, pricingType: $pricingType)';
}
