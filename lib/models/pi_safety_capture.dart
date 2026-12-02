class PiSafetyDetection {
  static const _supportedAnimals = <String>{
    'bird',
    'cat',
    'dog',
    'horse',
    'sheep',
    'cow',
    'elephant',
    'bear',
    'zebra',
    'giraffe',
  };

  const PiSafetyDetection({
    required this.label,
    required this.kind,
    required this.confidence,
  });

  final String label;
  final String kind;
  final double confidence;

  bool get isHuman => kind == 'human';

  factory PiSafetyDetection.fromJson(Map<String, dynamic> json) {
    final label = json['label'];
    final kind = json['kind'];
    final confidence = json['confidence'];
    if (label is! String ||
        label.isEmpty ||
        (kind != 'human' && kind != 'animal') ||
        confidence is! num ||
        confidence < 0 ||
        confidence > 1) {
      throw const FormatException(
          'The Pi returned an invalid safety detection.');
    }
    if (kind == 'human' && label != 'person') {
      throw const FormatException(
          'The Pi returned an unsupported human label.');
    }
    if (kind == 'animal' && !_supportedAnimals.contains(label)) {
      throw const FormatException(
          'The Pi returned an unsupported animal label.');
    }
    return PiSafetyDetection(
      label: label,
      kind: kind as String,
      confidence: confidence.toDouble(),
    );
  }
}

class PiSafetyCapture {
  const PiSafetyCapture({
    required this.captureId,
    required this.capturedAt,
    required this.detections,
    required this.imageBytes,
    this.hasVideo = false,
    this.videoUrl,
  });

  final String captureId;
  final DateTime capturedAt;
  final List<PiSafetyDetection> detections;
  final int imageBytes;
  final bool hasVideo;
  final String? videoUrl;

  String get summary {
    if (detections.isEmpty) return 'Detection';
    final labels = detections.map((item) {
      return item.kind == 'human' ? 'Person' : _title(item.label);
    }).toSet();
    return labels.join(' · ');
  }

  static String _title(String value) =>
      value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';

  factory PiSafetyCapture.fromJson(Map<String, dynamic> json) {
    final id = json['capture_id'];
    final timestamp = json['captured_at'];
    final detections = json['detections'];
    final imageBytes = json['image_bytes'];
    if (id is! String ||
        id.isEmpty ||
        timestamp is! String ||
        detections is! List ||
        imageBytes is! int ||
        imageBytes < 0) {
      throw const FormatException('The Pi returned an invalid safety capture.');
    }
    final parsedTime = DateTime.tryParse(timestamp);
    if (parsedTime == null) {
      throw const FormatException('The Pi returned an invalid capture time.');
    }
    final parsedDetections = detections.map<PiSafetyDetection>((item) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException(
            'The Pi returned an invalid safety detection.');
      }
      return PiSafetyDetection.fromJson(item);
    }).toList(growable: false);
    final hasVideo = json['has_video'] == true;
    final videoUrl = json['video_url'] as String?;
    return PiSafetyCapture(
      captureId: id,
      capturedAt: parsedTime.toLocal(),
      detections: List<PiSafetyDetection>.unmodifiable(parsedDetections),
      imageBytes: imageBytes,
      hasVideo: hasVideo,
      videoUrl: videoUrl,
    );
  }
}

class PiSafetyStorageStatus {
  const PiSafetyStorageStatus({
    required this.usedBytes,
    required this.limitBytes,
    required this.freeBytes,
    required this.minimumFreeBytes,
    required this.savingEnabled,
    this.warning,
  });

  final int usedBytes;
  final int limitBytes;
  final int freeBytes;
  final int minimumFreeBytes;
  final bool savingEnabled;
  final String? warning;

  factory PiSafetyStorageStatus.fromJson(Map<String, dynamic> json) {
    int integer(String key) => json[key] is int ? json[key] as int : 0;
    return PiSafetyStorageStatus(
      usedBytes: integer('used_bytes'),
      limitBytes: integer('limit_bytes'),
      freeBytes: integer('free_bytes'),
      minimumFreeBytes: integer('minimum_free_bytes'),
      savingEnabled: json['saving_enabled'] == true,
      warning: json['warning'] is String ? json['warning'] as String : null,
    );
  }
}

class PiSafetyHistoryPage {
  const PiSafetyHistoryPage({
    required this.captures,
    required this.total,
    required this.nextCursor,
    required this.storage,
  });

  final List<PiSafetyCapture> captures;
  final int total;
  final String? nextCursor;
  final PiSafetyStorageStatus storage;

  factory PiSafetyHistoryPage.fromJson(Map<String, dynamic> json) {
    final rows = json['captures'];
    final storage = json['storage'];
    if (rows is! List || storage is! Map<String, dynamic>) {
      throw const FormatException('The Pi returned an invalid safety history.');
    }
    return PiSafetyHistoryPage(
      captures: List<PiSafetyCapture>.unmodifiable(
        rows.whereType<Map<String, dynamic>>().map(PiSafetyCapture.fromJson),
      ),
      total: json['total'] is int ? json['total'] as int : 0,
      nextCursor:
          json['next_cursor'] is String ? json['next_cursor'] as String : null,
      storage: PiSafetyStorageStatus.fromJson(storage),
    );
  }
}
