/// فصل أو قسم داخل دليل الفني (للعرض المنسق عند عدم وجود ملف PDF ثنائي)
class GuideChapter {
  final int pageNumber;
  final String title;
  final String badge;
  final String content;

  GuideChapter({
    required this.pageNumber,
    required this.title,
    required this.badge,
    required this.content,
  });

  Map<String, dynamic> toJson() => {
        'pageNumber': pageNumber,
        'title': title,
        'badge': badge,
        'content': content,
      };

  factory GuideChapter.fromJson(Map<String, dynamic> json) => GuideChapter(
        pageNumber: json['pageNumber'] ?? 1,
        title: json['title'] ?? '',
        badge: json['badge'] ?? '',
        content: json['content'] ?? '',
      );
}

/// نموذج عنصر دليل الفني (ملف PDF أو دليل تقني شامل)
class TechnicianGuideItem {
  final String id;
  String title;
  String category;
  String fileName;
  int fileSizeBytes;
  int pageCount;
  int lastReadPage;
  bool isDownloaded;
  DateTime uploadDate;
  String? base64Pdf;
  String? localPath;
  Map<String, String> notes; // page -> note text
  List<GuideChapter> chapters;

  TechnicianGuideItem({
    required this.id,
    required this.title,
    this.category = 'عام',
    required this.fileName,
    this.fileSizeBytes = 0,
    this.pageCount = 10,
    this.lastReadPage = 1,
    this.isDownloaded = false,
    required this.uploadDate,
    this.base64Pdf,
    this.localPath,
    Map<String, String>? notes,
    List<GuideChapter>? chapters,
  })  : notes = notes ?? {},
        chapters = chapters ?? [];

  TechnicianGuideItem copyWith({
    String? id,
    String? title,
    String? category,
    String? fileName,
    int? fileSizeBytes,
    int? pageCount,
    int? lastReadPage,
    bool? isDownloaded,
    DateTime? uploadDate,
    String? base64Pdf,
    String? localPath,
    Map<String, String>? notes,
    List<GuideChapter>? chapters,
  }) {
    return TechnicianGuideItem(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      fileName: fileName ?? this.fileName,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      pageCount: pageCount ?? this.pageCount,
      lastReadPage: lastReadPage ?? this.lastReadPage,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      uploadDate: uploadDate ?? this.uploadDate,
      base64Pdf: base64Pdf ?? this.base64Pdf,
      localPath: localPath ?? this.localPath,
      notes: notes != null ? Map<String, String>.from(notes) : Map<String, String>.from(this.notes),
      chapters: chapters != null ? List<GuideChapter>.from(chapters) : List<GuideChapter>.from(this.chapters),
    );
  }

  bool get hasPdf =>
      (base64Pdf != null && base64Pdf!.isNotEmpty) ||
      (localPath != null && localPath!.isNotEmpty);

  String get formattedSize {
    if (fileSizeBytes < 1024) return '$fileSizeBytes B';
    if (fileSizeBytes < 1024 * 1024) {
      return '${(fileSizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'category': category,
        'fileName': fileName,
        'fileSizeBytes': fileSizeBytes,
        'pageCount': pageCount,
        'lastReadPage': lastReadPage,
        'isDownloaded': isDownloaded,
        'uploadDate': uploadDate.toIso8601String(),
        'base64Pdf': base64Pdf,
        'localPath': localPath,
        'notes': notes,
        'chapters': chapters.map((c) => c.toJson()).toList(),
      };

  factory TechnicianGuideItem.fromJson(Map<String, dynamic> json) {
    return TechnicianGuideItem(
      id: json['id'] ?? '',
      title: json['title'] ?? '',
      category: json['category'] ?? 'عام',
      fileName: json['fileName'] ?? '',
      fileSizeBytes: json['fileSizeBytes'] ?? 0,
      pageCount: json['pageCount'] ?? 10,
      lastReadPage: json['lastReadPage'] ?? 1,
      isDownloaded: json['isDownloaded'] ?? false,
      uploadDate: json['uploadDate'] != null
          ? DateTime.tryParse(json['uploadDate']) ?? DateTime.now()
          : DateTime.now(),
      base64Pdf: json['base64Pdf'],
      localPath: json['localPath'],
      notes: json['notes'] != null
          ? Map<String, String>.from(json['notes'])
          : {},
      chapters: json['chapters'] != null
          ? (json['chapters'] as List)
              .map((c) => GuideChapter.fromJson(Map<String, dynamic>.from(c)))
              .toList()
          : [],
    );
  }
}
