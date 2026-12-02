import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'controllers/farm_profile_controller.dart';

const _syncGreen = Color(0xFF173D30);
const _syncMuted = Color(0xFF6A786F);

class CloudSyncScreen extends StatefulWidget {
  const CloudSyncScreen({required this.profile, super.key});
  final FarmProfileController profile;

  @override
  State<CloudSyncScreen> createState() => _CloudSyncScreenState();
}

class _CloudSyncScreenState extends State<CloudSyncScreen> {
  Future<void> _enable() async {
    final allowed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Enable private cloud backup?'),
        content: const Text(
          'AgriMind will upload your field profiles (including saved GPS pins), soil-test records and the latest 40 chat messages to its Zoho Catalyst Development project. The transfer uses HTTPS and the saved data uses Catalyst Encrypted Text at rest, but it is not end-to-end encrypted; authorized Catalyst project admins may have access. OpenRouter keys, Pi addresses and Pi access tokens stay on this phone.\n\nThis backup is tied to this phone and has no email login or recovery on another phone. Continue?',
          style: TextStyle(height: 1.4),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not now')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Enable backup')),
        ],
      ),
    );
    if (allowed != true) return;
    await widget.profile.enableCloudSync();
  }

  Future<void> _disable() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Turn off cloud backup?'),
        content: const Text(
            'This stops future uploads but keeps the existing copy in the cloud. You can delete that copy separately.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Turn off')),
        ],
      ),
    );
    if (confirmed == true) await widget.profile.disableCloudSync();
  }

  Future<void> _deleteCloud() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete cloud copy?'),
        content: const Text(
            'This deletes backed-up field, soil and chat data and turns off cloud backup. Your phone data is kept. An anonymous hashed-key revocation marker remains so delayed uploads cannot revive the deleted copy.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep cloud copy')),
          FilledButton(
              style:
                  FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete cloud copy')),
        ],
      ),
    );
    if (confirmed == true) await widget.profile.deleteCloudCopy();
  }

  Future<void> _export() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export your AgriMind data?'),
        content: const Text(
            'A JSON file containing your field details, saved GPS pins, soil-test records and full phone chat history will be prepared for sharing. It does not include OpenRouter or Pi credentials. The export file is not encrypted, so choose a trusted place to save it.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Export')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final directory =
          await Directory.systemTemp.createTemp('agrimind_export_');
      final file = File('${directory.path}/agrimind_data_export.json');
      await file.writeAsString(widget.profile.exportUserDataJson(),
          encoding: utf8, flush: true);
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'AgriMind data export',
        text: 'AgriMind field, soil-test and chat data export.',
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not prepare the data export on this phone.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.profile,
        builder: (context, _) {
          final profile = widget.profile;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
            children: [
              const Text('Private cloud backup',
                  style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      color: _syncGreen)),
              const SizedBox(height: 6),
              Text(
                  profile.cloudSyncEnabled
                      ? 'Syncs field details, soil tests and the latest 40 chat messages to AgriMind’s Catalyst Development project.'
                      : 'Your app data stays on this phone unless you choose to enable backup.',
                  style: const TextStyle(
                      color: _syncMuted, fontSize: 12.5, height: 1.4)),
              const SizedBox(height: 15),
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(17),
                    border: Border.all(color: const Color(0xFFE4EAE2))),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(
                            profile.cloudSyncBusy
                                ? Icons.sync_rounded
                                : profile.cloudSyncEnabled
                                    ? Icons.cloud_done_outlined
                                    : Icons.cloud_off_outlined,
                            color: _syncGreen),
                        const SizedBox(width: 9),
                        Expanded(
                            child: Text(profile.cloudSyncStatus,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800))),
                        if (profile.cloudSyncBusy)
                          const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2)),
                      ]),
                      if (profile.cloudSyncLastAt != null) ...[
                        const SizedBox(height: 5),
                        Text('Last saved ${profile.cloudSyncLastAt!.toLocal()}',
                            style: const TextStyle(
                                color: _syncMuted, fontSize: 11)),
                      ],
                      if (profile.cloudSyncError != null) ...[
                        const SizedBox(height: 9),
                        Text(profile.cloudSyncError!,
                            style: const TextStyle(
                                color: Color(0xFF9C4A30),
                                fontSize: 12,
                                height: 1.35)),
                      ],
                    ]),
              ),
              const SizedBox(height: 13),
              if (!profile.cloudSyncEnabled)
                FilledButton.icon(
                  onPressed: profile.cloudSyncBusy ? null : _enable,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const Text('Enable and sync now'),
                )
              else ...[
                FilledButton.icon(
                  onPressed:
                      profile.cloudSyncBusy ? null : profile.syncCloudNow,
                  icon: const Icon(Icons.sync_rounded),
                  label: const Text('Sync now'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                    onPressed: profile.cloudSyncBusy ? null : _disable,
                    child: const Text('Turn off sync')),
              ],
              const SizedBox(height: 8),
              OutlinedButton.icon(
                  onPressed: _export,
                  icon: const Icon(Icons.ios_share_outlined),
                  label: const Text('Export data to a file')),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: profile.cloudSyncBusy ? null : _deleteCloud,
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                label: const Text('Delete cloud copy',
                    style: TextStyle(color: Colors.red)),
              ),
              const SizedBox(height: 12),
              const Text(
                'The cloud backup is private to this phone’s random secure key. Catalyst Encrypted Text protects stored data at rest, not end-to-end; authorized project admins may have access. This is not a Zoho user account or multi-phone sync. If the app data/private key is lost, the old cloud copy cannot be restored or deleted from the app; export important data before a reset. AI message handling is separate. Sync needs an internet connection.',
                style: TextStyle(color: _syncMuted, fontSize: 11, height: 1.4),
              ),
            ],
          );
        },
      );
}
