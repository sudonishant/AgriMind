import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/agrimind_state.dart';
import '../theme/app_theme.dart';

class AuditLogView extends StatefulWidget {
  final AgriMindState state;

  const AuditLogView({super.key, required this.state});

  @override
  State<AuditLogView> createState() => _AuditLogViewState();
}

class _AuditLogViewState extends State<AuditLogView> {
  List<_PiEvent>? _events;
  bool _loading = false;
  String? _error;
  bool _configurationRequired = false;

  bool get _hi => widget.state.isHindi;

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _configurationRequired = false;
    });
    try {
      final response = await widget.state.authenticatedApiGet(
        '/api/events',
        queryParameters: const {'limit': '50'},
      );
      final decoded = jsonDecode(response.body);
      final rawEvents = decoded is List
          ? decoded
          : decoded is Map<String, dynamic>
          ? decoded['events']
          : null;
      if (rawEvents is! List) {
        throw const FormatException(
          'Expected an event list or an object with an events list.',
        );
      }
      final events = rawEvents.map(_PiEvent.fromJson).toList(growable: false);
      if (!mounted) return;
      setState(() {
        _events = events;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final message = error.toString();
      setState(() {
        _loading = false;
        _configurationRequired = message.contains(
          'HTTPS API key settings are required',
        );
        _error = _configurationRequired
            ? null
            : (_hi
                  ? 'इतिहास लोड नहीं हो सका: $message'
                  : 'Could not load history: $message');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hi = _hi;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hi ? 'Pi पहचान इतिहास' : 'Pi detection history',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            hi
                ? 'Pi इंटरनेट के बिना पहचान कर सकता है; उपलब्ध होने पर सिंक किए गए इवेंट यहाँ दिखते हैं। यह स्क्रीन केवल रीफ़्रेश पर सर्वर से पढ़ती है।'
                : 'The Pi can detect offline; synced events appear here when available. This screen reads from the server only when refreshed.',
            style: const TextStyle(color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _loading ? null : _refresh,
                icon: _loading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
                label: Text(hi ? 'रीफ़्रेश' : 'Refresh'),
              ),
              if (_loading) ...[
                const SizedBox(width: 10),
                Text(
                  hi ? 'लोड हो रहा है…' : 'Loading…',
                  style: const TextStyle(color: AppTheme.textSecondary),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          if (_configurationRequired)
            _messageCard(
              hi
                  ? 'कॉन्फ़िगरेशन आवश्यक: इवेंट इतिहास पढ़ने के लिए HTTPS API URL और API key सेट करें।'
                  : 'Configuration required: set the HTTPS API URL and API key to read event history.',
            )
          else if (_error != null)
            _messageCard(_error!, isError: true)
          else if (_events == null && !_loading)
            _messageCard(
              hi
                  ? 'इतिहास अभी लोड नहीं हुआ है। सिंक किए गए इवेंट देखने के लिए रीफ़्रेश करें।'
                  : 'History has not been loaded. Refresh to check for synced events.',
            )
          else if (_events != null && _events!.isEmpty)
            _messageCard(
              hi ? 'कोई सिंक किया गया इवेंट नहीं।' : 'No synced events.',
            )
          else if (_events != null)
            ..._events!.map((event) => _eventCard(event, hi)),
        ],
      ),
    );
  }

  Widget _messageCard(String message, {bool isError = false}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: AppTheme.glassBox(
      color: AppTheme.surfaceCard,
      borderColor: isError ? AppTheme.accentRed.withValues(alpha: 0.4) : null,
    ),
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: isError ? AppTheme.accentRed : AppTheme.textSecondary,
      ),
    ),
  );

  Widget _eventCard(_PiEvent event, bool hi) {
    final color = event.kind == 'animal'
        ? AppTheme.accentGreen
        : AppTheme.accentYellow;
    final confidence = '${(event.confidence * 100).toStringAsFixed(1)}%';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.glassBox(
        color: AppTheme.surfaceCard,
        borderColor: color.withValues(alpha: 0.35),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  event.label,
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                hi
                    ? (event.kind == 'animal' ? 'जानवर' : 'व्यक्ति')
                    : event.kind == 'animal'
                    ? 'Animal'
                    : 'Human',
                style: TextStyle(color: color, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            event.occurredAt.toLocal().toString(),
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
          ),
          const SizedBox(height: 5),
          Text(
            '${hi ? 'Pi' : 'Pi'}: ${event.piId} • ID: ${event.eventId}',
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
          ),
          const SizedBox(height: 5),
          Text(
            '${hi ? 'मॉडल कॉन्फ़िडेंस' : 'Model confidence'}: $confidence — ${hi ? 'यह सटीकता की गारंटी नहीं है।' : 'not an accuracy guarantee.'}',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            event.soundCommanded
                ? (hi
                      ? 'Pi ने ध्वनि कमांड की रिपोर्ट दी (ध्वनि निकलने की पुष्टि नहीं)।'
                      : 'Pi reported sound command (emission not verified).')
                : (hi
                      ? 'Pi ने ध्वनि कमांड रिपोर्ट नहीं की।'
                      : 'No sound command reported by Pi.'),
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _PiEvent {
  final String eventId;
  final String piId;
  final DateTime occurredAt;
  final String label;
  final double confidence;
  final String kind;
  final bool soundCommanded;

  const _PiEvent({
    required this.eventId,
    required this.piId,
    required this.occurredAt,
    required this.label,
    required this.confidence,
    required this.kind,
    required this.soundCommanded,
  });

  factory _PiEvent.fromJson(dynamic value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('An event was not an object.');
    }
    final eventId = value['event_id'];
    final piId = value['pi_id'];
    final occurredAtRaw = value['occurred_at'];
    final label = value['label'];
    final confidenceRaw = value['confidence'];
    final kind = value['kind'];
    final soundCommanded = value['sound_commanded'];
    final source = value['source'];
    final occurredAt = occurredAtRaw is String
        ? DateTime.tryParse(occurredAtRaw)
        : null;
    final confidence = confidenceRaw is num ? confidenceRaw.toDouble() : null;
    if (eventId is! String ||
        eventId.isEmpty ||
        piId is! String ||
        piId.isEmpty ||
        occurredAt == null ||
        label is! String ||
        label.isEmpty ||
        confidence == null ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 1 ||
        (kind != 'animal' && kind != 'human') ||
        soundCommanded is! bool ||
        source != 'edge') {
      throw const FormatException('An event has invalid or missing fields.');
    }
    return _PiEvent(
      eventId: eventId,
      piId: piId,
      occurredAt: occurredAt,
      label: label,
      confidence: confidence,
      kind: kind as String,
      soundCommanded: soundCommanded,
    );
  }
}
