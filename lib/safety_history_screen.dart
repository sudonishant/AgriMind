import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'controllers/pi_controller.dart';
import 'models/pi_safety_capture.dart';

const _safetyGreen = Color(0xFF173D30);
const _safetyPaper = Color(0xFFF4F7F1);
const _safetyInk = Color(0xFF20372E);
const _safetyMuted = Color(0xFF6A786F);
const _safetyLine = Color(0xFFE4EAE2);

class SafetyHistoryScreen extends StatefulWidget {
  const SafetyHistoryScreen(
      {required this.controller, required this.onSetup, super.key});

  final PiController controller;
  final VoidCallback onSetup;

  @override
  State<SafetyHistoryScreen> createState() => _SafetyHistoryScreenState();
}

class _SafetyHistoryScreenState extends State<SafetyHistoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.controller.loadSafetyHistory();
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) => RefreshIndicator(
          onRefresh: () => widget.controller.loadSafetyHistory(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
            children: [
              _scopeNote(),
              const SizedBox(height: 12),
              if (!widget.controller.configured) ...[
                _notice(
                  icon: Icons.router_outlined,
                  text: 'Connect your farm controller to see saved pictures.',
                  warning: true,
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: widget.onSetup,
                    icon: const Icon(Icons.link_rounded),
                    label: const Text('Connect farm controller'),
                  ),
                ),
              ] else ...[
                if (widget.controller.safetyStorage case final storage?)
                  _storageCard(storage),
                if (widget.controller.safetyHistoryError case final error?) ...[
                  const SizedBox(height: 10),
                  _notice(
                      icon: Icons.error_outline, text: error, warning: true),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Saved pictures (${widget.controller.safetyCaptureTotal})',
                        style: const TextStyle(
                          color: _safetyInk,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh saved pictures',
                      onPressed: widget.controller.safetyHistoryLoading
                          ? null
                          : () => widget.controller.loadSafetyHistory(),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('Tap a picture to view or delete it.',
                      style: TextStyle(
                          color: _safetyMuted, fontSize: 13, height: 1.35)),
                ),
                if (widget.controller.safetyHistoryLoading &&
                    widget.controller.safetyCaptures.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (widget.controller.safetyCaptures.isEmpty)
                  _notice(
                    icon: Icons.photo_library_outlined,
                    text:
                        'No pictures saved yet. When the camera sees a person or a supported animal, it may save a picture here.',
                  )
                else
                  ...widget.controller.safetyCaptures.map(_captureCard),
                if (widget.controller.safetyHistoryCursor != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: OutlinedButton.icon(
                      onPressed: widget.controller.safetyHistoryLoading
                          ? null
                          : () => widget.controller
                              .loadSafetyHistory(loadMore: true),
                      icon: const Icon(Icons.expand_more_rounded),
                      label: Text(widget.controller.safetyHistoryLoading
                          ? 'Loading…'
                          : 'Show older pictures'),
                    ),
                  ),
              ],
            ],
          ),
        ),
      );

  Widget _scopeNote() => Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: _safetyLine),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.shield_outlined, color: _safetyGreen, size: 20),
              SizedBox(width: 8),
              Text('Pictures stay on your farm controller',
                  style: TextStyle(
                      fontWeight: FontWeight.w800, color: _safetyInk)),
            ]),
            SizedBox(height: 8),
            Text(
              'The camera may save a picture when it sees a person or some supported animals. It cannot recognize every animal or decide whether something unusual is happening, and it can make mistakes. Pictures stay here until you delete them; they are not sent to the cloud automatically.',
              style: TextStyle(color: _safetyMuted, height: 1.45, fontSize: 14),
            ),
            SizedBox(height: 6),
            Text(
              'To avoid repeat pictures, the same sighting is saved at most once every 30 seconds. Saving pauses if the 2 GB limit is full or storage is low. Older pictures are never deleted automatically.',
              style: TextStyle(color: _safetyMuted, height: 1.4, fontSize: 13),
            ),
          ],
        ),
      );

  Widget _storageCard(PiSafetyStorageStatus storage) {
    final warning = !storage.savingEnabled;
    final used = (storage.usedBytes / (1024 * 1024)).toStringAsFixed(1);
    final limitText = storage.limitBytes >= 1024 * 1024 * 1024
        ? '${(storage.limitBytes / (1024 * 1024 * 1024)).toStringAsFixed(0)} GB'
        : '${(storage.limitBytes / (1024 * 1024)).toStringAsFixed(0)} MB';
    return _notice(
      icon: warning ? Icons.pause_circle_outline : Icons.sd_storage_outlined,
      text: warning
          ? 'Saving is paused (${storage.warning == 'archive_limit_reached' ? 'storage is full' : 'storage is low'}). Your saved pictures are safe. Delete pictures to make room.'
          : 'Storage used: $used MB of $limitText. Pictures stay here until you delete them.',
      warning: warning,
    );
  }

  Widget _captureCard(PiSafetyCapture capture) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _openCapture(capture),
            child: Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _safetyLine),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: capture.hasVideo
                        ? const Color(0xFFE3F2FD)
                        : const Color(0xFFEAF1E2),
                    foregroundColor: capture.hasVideo
                        ? const Color(0xFF1976D2)
                        : _safetyGreen,
                    child: Icon(capture.hasVideo
                        ? Icons.videocam_rounded
                        : Icons.visibility_outlined),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(capture.summary,
                                  style: const TextStyle(
                                      color: _safetyInk,
                                      fontWeight: FontWeight.w800)),
                            ),
                            if (capture.hasVideo) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE3F2FD),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text('VIDEO',
                                    style: TextStyle(
                                        color: Color(0xFF1976D2),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800)),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(_formatTime(capture.capturedAt),
                            style: const TextStyle(
                                color: _safetyMuted, fontSize: 12)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: _safetyMuted),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _notice(
          {required IconData icon,
          required String text,
          bool warning = false}) =>
      Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: warning ? const Color(0xFFFFF6E7) : const Color(0xFFEAF1E2),
          borderRadius: BorderRadius.circular(15),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon,
                color: warning ? const Color(0xFF875D16) : _safetyGreen,
                size: 19),
            const SizedBox(width: 9),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      color: warning ? const Color(0xFF694D1B) : _safetyInk,
                      height: 1.45,
                      fontSize: 14)),
            ),
          ],
        ),
      );

  Future<void> _openCapture(PiSafetyCapture capture) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text(capture.summary,
                      style: const TextStyle(
                          color: _safetyInk,
                          fontSize: 19,
                          fontWeight: FontWeight.w800)),
                ),
                IconButton(
                  tooltip: 'Close capture',
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ]),
              Text(_formatTime(capture.capturedAt),
                  style: const TextStyle(color: _safetyMuted, fontSize: 12)),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ColoredBox(
                  color: _safetyPaper,
                  child: SizedBox(
                    width: double.infinity,
                    height: MediaQuery.sizeOf(sheetContext).height * 0.46,
                    child: FutureBuilder<Uint8List>(
                      future: widget.controller
                          .fetchSafetyCaptureImage(capture.captureId),
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return const Center(
                              child: Text(
                                  'Picture could not be opened. Check the farm controller connection.'));
                        }
                        if (!snapshot.hasData) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }
                        return Image.memory(snapshot.data!,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Center(
                                child: Text('This picture cannot be shown.')));
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 13),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: capture.detections.map((detection) {
                  final label = detection.kind == 'human'
                      ? 'Person'
                      : '${detection.label[0].toUpperCase()}${detection.label.substring(1)}';
                  return Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(label),
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () async {
                    try {
                      final imgBytes = await widget.controller
                          .fetchSafetyCaptureImage(capture.captureId);
                      await Share.shareXFiles(
                        [
                          XFile.fromData(imgBytes,
                              mimeType: 'image/jpeg',
                              name: 'agrimind_${capture.captureId}.jpg')
                        ],
                        text: 'AgriMind Detection: ${capture.summary}',
                      );
                    } catch (e) {
                      if (sheetContext.mounted) {
                        ScaffoldMessenger.of(sheetContext).showSnackBar(
                          SnackBar(
                              content:
                                  Text('Could not save/share picture: $e')),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Save / Share Picture',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              if (capture.hasVideo) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () async {
                      try {
                        final vBytes = await widget.controller
                            .fetchSafetyCaptureVideo(capture.captureId);
                        await Share.shareXFiles(
                          [
                            XFile.fromData(vBytes,
                                mimeType: 'video/mp4',
                                name: 'threat_${capture.captureId}.mp4')
                          ],
                          text: 'AgriMind Video Clip: ${capture.summary}',
                        );
                      } catch (e) {
                        if (sheetContext.mounted) {
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            SnackBar(content: Text('Could not load video: $e')),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.play_circle_fill_rounded,
                        color: Color(0xFF1976D2)),
                    label: const Text('Play / Share 4s Video Clip',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: widget.controller.safetyDeletingIds
                          .contains(capture.captureId)
                      ? null
                      : () => _confirmDelete(sheetContext, capture),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: Text(widget.controller.safetyDeletingIds
                          .contains(capture.captureId)
                      ? 'Deleting…'
                      : 'Delete picture'),
                  style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF9B3025)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(
      BuildContext sheetContext, PiSafetyCapture capture) async {
    final confirmed = await showDialog<bool>(
      context: sheetContext,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this picture?'),
        content: const Text(
            'This permanently removes the selected picture and its saved details from the farm controller. Other pictures will stay.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep picture')),
          FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Delete picture')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.controller.deleteSafetyCapture(capture.captureId);
      if (sheetContext.mounted) Navigator.of(sheetContext).pop();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Picture deleted.')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: const Text(
                  'Could not delete the picture. Check the connection and try again.')),
        );
      }
    }
  }

  static String _formatTime(DateTime value) {
    final local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year}  ${two(local.hour)}:${two(local.minute)}';
  }
}
