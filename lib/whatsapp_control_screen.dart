import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'controllers/pi_controller.dart';

const _waGreen = Color(0xFF173D30);
const _waAccent = Color(0xFF25D366);
const _waInk = Color(0xFF20372E);
const _waMuted = Color(0xFF6A786F);
const _waLine = Color(0xFFE4EAE2);

class WhatsAppControlScreen extends StatefulWidget {
  const WhatsAppControlScreen({
    required this.controller,
    required this.onSetup,
    super.key,
  });

  final PiController controller;
  final VoidCallback onSetup;

  @override
  State<WhatsAppControlScreen> createState() => _WhatsAppControlScreenState();
}

class _WhatsAppControlScreenState extends State<WhatsAppControlScreen> {
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _cmdCtrl = TextEditingController();
  final TextEditingController _keysCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await widget.controller.refreshWhatsAppStatus();
      if (mounted &&
          _phoneCtrl.text.isEmpty &&
          widget.controller.whatsappOwnerPhone.isNotEmpty) {
        _phoneCtrl.text = widget.controller.whatsappOwnerPhone;
      }
    });
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _cmdCtrl.dispose();
    _keysCtrl.dispose();
    super.dispose();
  }

  Uint8List? _decodeQr(String? dataUrl) {
    if (dataUrl == null || !dataUrl.contains(',')) return null;
    try {
      return base64Decode(dataUrl.split(',').last.trim());
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final qrBytes = _decodeQr(c.whatsappQrDataUrl);
        final isConnected = c.whatsappQrState == 'connected';

        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFC8E6C9)),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.chat_rounded, color: _waGreen, size: 26),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Link your WhatsApp like Hermes Agent! Scan the QR code from WhatsApp > Linked Devices, then message STATUS, PHOTO, PUMP ON, PUMP OFF, SCAN, or SIREN from anywhere.',
                      style: TextStyle(color: _waInk, fontSize: 13, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (!c.configured) ...[
              FilledButton.icon(
                onPressed: widget.onSetup,
                icon: const Icon(Icons.link_rounded),
                label: const Text('Connect farm hub first'),
              ),
            ] else ...[
              Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: const BorderSide(color: _waLine),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isConnected
                                ? 'WhatsApp Linked: ${c.whatsappPhone ?? "Ready"}'
                                : 'WhatsApp Status: ${c.whatsappQrState.toUpperCase()}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: _waInk,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Refresh QR & Status',
                          onPressed: c.whatsappBusy ? null : c.refreshWhatsAppStatus,
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                      ],
                    ),
                    if (qrBytes != null) ...[
                      const SizedBox(height: 12),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border.all(color: _waAccent, width: 2),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Image.memory(qrBytes, width: 210, height: 210),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Center(
                        child: Text(
                          'Open WhatsApp > Linked Devices > Link a Device',
                          style: TextStyle(color: _waMuted, fontSize: 12),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: c.whatsappBusy ? null : c.connectWhatsAppQr,
                            icon: const Icon(Icons.qr_code_2_rounded),
                            label: Text(isConnected ? 'Reconnect' : 'Link QR'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed:
                                c.whatsappBusy ? null : c.disconnectWhatsAppQr,
                            icon: const Icon(Icons.link_off_rounded),
                            label: const Text('Unlink'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Auto-send wildlife photos to WhatsApp',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Automatically pushes camera threat captures on WhatsApp',
                        style: TextStyle(fontSize: 12, color: _waMuted),
                      ),
                      value: c.whatsappAutoAlert,
                      onChanged: c.whatsappBusy
                          ? null
                          : (val) => c.saveWhatsAppSettings(autoAlertEnabled: val),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Reply on connected number chats',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Replies when chatting via self-chat or linked chats',
                        style: TextStyle(fontSize: 12, color: _waMuted),
                      ),
                      value: c.whatsappReplyAllChats,
                      onChanged: c.whatsappBusy
                          ? null
                          : (val) => c.saveWhatsAppSettings(replyAllChats: val),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Allowed Phone (+91...)',
                              hintText: '+9198XXXXXXXX',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: c.whatsappBusy
                              ? null
                              : () => c.saveWhatsAppSettings(
                                  ownerPhone: _phoneCtrl.text),
                          child: const Text('Save'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _waLine),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'WhatsApp Command Console',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: _waInk,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final cmd in const [
                          'STATUS',
                          'PUMP ON',
                          'PUMP OFF',
                          'SCAN',
                          'LEAF',
                          'SIREN',
                          'HELP',
                        ])
                          ActionChip(
                            label: Text(cmd),
                            onPressed: c.whatsappBusy
                                ? null
                                : () => c.sendWhatsAppCommand(cmd),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _cmdCtrl,
                            decoration: const InputDecoration(
                              hintText: 'Command (e.g. motor chalu karo)',
                            ),
                            onSubmitted: (v) {
                              if (v.trim().isNotEmpty) {
                                c.sendWhatsAppCommand(v);
                                _cmdCtrl.clear();
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: c.whatsappBusy
                              ? null
                              : () {
                                  final v = _cmdCtrl.text.trim();
                                  if (v.isNotEmpty) {
                                    c.sendWhatsAppCommand(v);
                                    _cmdCtrl.clear();
                                  }
                                },
                          icon: const Icon(Icons.send_rounded),
                          label: const Text('Send'),
                        ),
                      ],
                    ),
                    if (c.whatsappLastReply != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF4F7F1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _waLine),
                        ),
                        child: Text(
                          c.whatsappLastReply!,
                          style: const TextStyle(fontSize: 13, color: _waInk),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _waLine),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'OpenRouter Multi-Key AI & Siren Gate (70-80%)',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: _waInk,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      c.aiKeyCount > 0
                          ? 'Active rotating keys: ${c.aiKeyCount} ${c.aiKeyPreviews.join(", ")}${c.aiLastModel != null ? " (${c.aiLastModel})" : ""}'
                          : 'Paste comma-separated OpenRouter keys for automatic free-model rotation.',
                      style: const TextStyle(fontSize: 12, color: _waMuted),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _keysCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'OpenRouter API Keys (key1, key2)',
                        hintText: 'sk-or-v1-..., sk-or-v1-...',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Auto Siren Confirmation: ${(c.sirenMinConfidence * 100).round()}%',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: _waInk,
                                ),
                              ),
                              Slider(
                                min: 0.70,
                                max: 0.85,
                                divisions: 3,
                                value: c.sirenMinConfidence.clamp(0.70, 0.85),
                                label: '${(c.sirenMinConfidence * 100).round()}%',
                                onChanged: c.aiConfigBusy
                                    ? null
                                    : (v) => c.saveAiSettings(sirenMinConfidence: v),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: c.aiConfigBusy
                              ? null
                              : () async {
                                  final keys = _keysCtrl.text.trim();
                                  await c.saveAiSettings(
                                    openrouterKeys: keys.isNotEmpty ? keys : null,
                                    sirenMinConfidence: c.sirenMinConfidence,
                                  );
                                  _keysCtrl.clear();
                                },
                          child: const Text('Save AI'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (c.whatsappError != null) ...[
                const SizedBox(height: 12),
                Text(c.whatsappError!, style: const TextStyle(color: Colors.red)),
              ],
            ],
          ],
        );
      },
    );
  }
}
