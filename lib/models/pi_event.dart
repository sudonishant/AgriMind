class PiEvent {
  const PiEvent({
    required this.timestamp,
    required this.event,
    required this.accepted,
    required this.reason,
    this.requestId,
    this.actionTaken,
    this.target,
    this.soundId,
    this.confidencePct,
  });

  final DateTime? timestamp;
  final String event;
  final bool accepted;
  final String reason;
  final String? requestId;
  final String? actionTaken;
  final String? target;
  final String? soundId;
  final int? confidencePct;

  factory PiEvent.fromJson(Map<String, dynamic> json) => PiEvent(
        timestamp: json['timestamp'] is String
            ? DateTime.tryParse(json['timestamp'] as String)
            : null,
        event: _string(json['event'], 'Event'),
        accepted: json['accepted'] == true,
        reason: _string(json['reason'], 'No detail provided'),
        requestId: json['request_id'] is String
            ? (json['request_id'] as String).trim()
            : null,
        actionTaken: json['action_taken'] is String &&
                (json['action_taken'] as String).trim().isNotEmpty
            ? (json['action_taken'] as String).trim()
            : null,
        target: json['target'] is String &&
                (json['target'] as String).trim().isNotEmpty
            ? (json['target'] as String).trim()
            : null,
        soundId: json['sound_id'] is String &&
                (json['sound_id'] as String).trim().isNotEmpty
            ? (json['sound_id'] as String).trim()
            : null,
        confidencePct:
            json['confidence_pct'] is int ? json['confidence_pct'] as int : null,
      );

  static String _string(dynamic value, String fallback) =>
      value is String && value.trim().isNotEmpty ? value.trim() : fallback;
}
