class Workshop {
  final String id;
  final String name;
  final String area;
  final String workshop;
  final String guard1;
  final String guard1Phone1;
  final String guard1Phone2;
  final String guard2;
  final String guard2Phone1;
  final String guard2Phone2;

  final DateTime updatedAt;
  final bool isDeleted;
  final bool isSyncPending;

  Workshop({
    required this.id,
    required this.name,
    required this.area,
    required this.workshop,
    required this.guard1,
    required this.guard1Phone1,
    required this.guard1Phone2,
    required this.guard2,
    required this.guard2Phone1,
    required this.guard2Phone2,
    DateTime? updatedAt,
    this.isDeleted = false,
    this.isSyncPending = false,
  }) : updatedAt = updatedAt ?? DateTime.now();

  factory Workshop.fromJson(Map<String, dynamic> json) {
    return Workshop(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      area: json['area']?.toString() ?? '',
      workshop: json['workshop']?.toString() ?? '',
      guard1: json['guard1']?.toString() ?? '',
      guard1Phone1: (json['guard1_phone1'] ?? json['guard1Phone1'])?.toString() ?? '',
      guard1Phone2: (json['guard1_phone2'] ?? json['guard1Phone2'])?.toString() ?? '',
      guard2: json['guard2']?.toString() ?? '',
      guard2Phone1: (json['guard2_phone1'] ?? json['guard2Phone1'])?.toString() ?? '',
      guard2Phone2: (json['guard2_phone2'] ?? json['guard2Phone2'])?.toString() ?? '',
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString()) ?? DateTime.now()
          : (json['updatedAt'] != null
              ? DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now()
              : DateTime.now()),
      isDeleted: json['is_deleted'] == true || json['isDeleted'] == true || json['is_deleted'] == 1,
      isSyncPending: json['is_sync_pending'] == true || json['isSyncPending'] == true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'area': area,
      'workshop': workshop,
      'guard1': guard1,
      'guard1_phone1': guard1Phone1,
      'guard1_phone2': guard1Phone2,
      'guard2': guard2,
      'guard2_phone1': guard2Phone1,
      'guard2_phone2': guard2Phone2,
      'updated_at': updatedAt.toIso8601String(),
      'is_deleted': isDeleted,
      'is_sync_pending': isSyncPending,
    };
  }

  /// Map suitable for Supabase table upsert
  Map<String, dynamic> toSupabaseMap() {
    return {
      'id': id,
      'name': name,
      'area': area,
      'workshop': workshop,
      'guard1': guard1,
      'guard1_phone1': guard1Phone1,
      'guard1_phone2': guard1Phone2,
      'guard2': guard2,
      'guard2_phone1': guard2Phone1,
      'guard2_phone2': guard2Phone2,
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'is_deleted': isDeleted,
    };
  }

  Workshop copyWith({
    String? id,
    String? name,
    String? area,
    String? workshop,
    String? guard1,
    String? guard1Phone1,
    String? guard1Phone2,
    String? guard2,
    String? guard2Phone1,
    String? guard2Phone2,
    DateTime? updatedAt,
    bool? isDeleted,
    bool? isSyncPending,
  }) {
    return Workshop(
      id: id ?? this.id,
      name: name ?? this.name,
      area: area ?? this.area,
      workshop: workshop ?? this.workshop,
      guard1: guard1 ?? this.guard1,
      guard1Phone1: guard1Phone1 ?? this.guard1Phone1,
      guard1Phone2: guard1Phone2 ?? this.guard1Phone2,
      guard2: guard2 ?? this.guard2,
      guard2Phone1: guard2Phone1 ?? this.guard2Phone1,
      guard2Phone2: guard2Phone2 ?? this.guard2Phone2,
      updatedAt: updatedAt ?? this.updatedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      isSyncPending: isSyncPending ?? this.isSyncPending,
    );
  }

  /// Default mock data if remote data fetching fails or during testing.
  static List<Workshop> get mockWorkshops => [
        Workshop(
          id: "0095",
          name: "محمد أحمد",
          area: "دنقلا",
          workshop: "ورشة المستقبل",
          guard1: "أحمد عبدالله",
          guard1Phone1: "0911111111",
          guard1Phone2: "0922222222",
          guard2: "علي حسن",
          guard2Phone1: "0933333333",
          guard2Phone2: "0944444444",
        ),
        Workshop(
          id: "0096",
          name: "عمر الفاروق",
          area: "الخرطوم",
          workshop: "ورشة النيلين",
          guard1: "خالد وليد",
          guard1Phone1: "0955555555",
          guard1Phone2: "0966666666",
          guard2: "عثمان صالح",
          guard2Phone1: "0977777777",
          guard2Phone2: "0988888888",
        ),
        Workshop(
          id: "0097",
          name: "صلاح الدين",
          area: "أم درمان",
          workshop: "ورشة السلام",
          guard1: "طارق زياد",
          guard1Phone1: "0912345678",
          guard1Phone2: "0987654321",
          guard2: "يوسف عمر",
          guard2Phone1: "0999998888",
          guard2Phone2: "0977776666",
        ),
        Workshop(
          id: "0098",
          name: "عبد الرحمن حسن",
          area: "شندي",
          workshop: "ورشة النصر",
          guard1: "حمزة جعفر",
          guard1Phone1: "0923456789",
          guard1Phone2: "0987654322",
          guard2: "سعد معاذ",
          guard2Phone1: "0911112222",
          guard2Phone2: "0933334444",
        ),
        Workshop(
          id: "0099",
          name: "جعفر علي",
          area: "دنقلا",
          workshop: "ورشة الأمل",
          guard1: "بلال أنس",
          guard1Phone1: "0911223344",
          guard1Phone2: "0955667788",
          guard2: "مصعب عمير",
          guard2Phone1: "0999001122",
          guard2Phone2: "0988776655",
        ),
      ];
}
