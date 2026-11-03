import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../theme/app_theme.dart';
import '../models/agrimind_state.dart';
import '../services/ai_service.dart';

class WildlifeLeafView extends StatelessWidget {
  final AgriMindState state;

  const WildlifeLeafView({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final s = state;
    final isHi = s.isHindi;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // P6 Section Banner
          _buildP6Banner(isHi),

          const SizedBox(height: 14),

          // P6 Active Deterrent Sentry Status
          _buildWildlifeSentryCard(s, isHi),

          const SizedBox(height: 14),

          // P6 Live Animal Encounter Simulator
          _buildWildlifeSimulator(s, isHi),

          const SizedBox(height: 20),

          // P7 Section Banner
          _buildP7Banner(isHi),

          const SizedBox(height: 14),

          // P7 Leaf Disease & Organic IPM Diagnostic
          _buildLeafDiagnosticCard(s, isHi),

          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildP6Banner(bool isHi) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(
        color: AppTheme.surfaceCard,
        borderColor: AppTheme.accentGreen.withValues(alpha: 0.4),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.accentGreen.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.nightlight_round,
              color: AppTheme.accentGreen,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "P6 • WILDLIFE DEMONSTRATION",
                  style: TextStyle(
                    color: AppTheme.accentCyan,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isHi
                      ? 'वन्यजीव परिदृश्य का डेमो'
                      : 'Wildlife scenario demonstration',
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  isHi
                      ? "यह केवल डेमो है; जीवित पहचान या वास्तविक डिटरेंट आउटपुट उपलब्ध नहीं है।"
                      : "Scenario controls only; no live animal detection or physical deterrent output is connected.",
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWildlifeSentryCard(AgriMindState s, bool isHi) {
    final active = s.wildlifeDetectionActive;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(
        color: active
            ? AppTheme.accentRed.withValues(alpha: 0.12)
            : AppTheme.surfaceDark,
        borderColor: active ? AppTheme.accentRed : AppTheme.borderLight,
        glow: active,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: active ? AppTheme.accentRed : AppTheme.accentGreen,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: active
                              ? AppTheme.accentRed
                              : AppTheme.accentGreen,
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      active
                          ? (isHi
                                ? "सिमुलेशन • ${s.detectedAnimal}"
                                : "SIMULATION ONLY: ${s.detectedAnimal}")
                          : (isHi
                                ? "डेमो सिमुलेशन • कोई लाइव सेंसर नहीं"
                                : "SIMULATION IDLE • NO LIVE DETECTION"),
                      style: TextStyle(
                        color: active
                            ? AppTheme.accentRed
                            : AppTheme.accentGreen,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                'NO LIVE DETECTION OR OUTPUT',
                style: const TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 3 Deterrence Tiers status
          Row(
            children: [
              Expanded(
                child: _buildDeterrentStatusPill(
                  "Ultrasonic Sweeps",
                  s.isUltrasonicPlaying ? 'SIMULATED' : 'NOT CONNECTED',
                  s.isUltrasonicPlaying,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildDeterrentStatusPill(
                  "Predator Audio",
                  s.isPredatorCallPlaying ? 'SIMULATED' : 'NOT CONNECTED',
                  s.isPredatorCallPlaying,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildDeterrentStatusPill(
                  "Strobe Light",
                  s.isStrobeFlashing ? 'SIMULATED' : 'NOT CONNECTED',
                  s.isStrobeFlashing,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Wildlife Logs preview
          Text(
            isHi ? 'हालिया डेमो परिदृश्य' : 'RECENT DEMO SCENARIOS',
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Column(
            children: s.wildlifeLog.take(2).map((ev) {
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceCard,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.borderSubtle),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        ev.animal,
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      'DEMO ONLY',
                      style: const TextStyle(
                        color: AppTheme.accentGreen,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildDeterrentStatusPill(String label, String status, bool isActive) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: isActive
            ? AppTheme.accentGreen.withValues(alpha: 0.15)
            : AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isActive ? AppTheme.accentGreen : AppTheme.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 9),
          ),
          const SizedBox(height: 2),
          Text(
            status,
            style: TextStyle(
              color: isActive ? AppTheme.accentGreen : AppTheme.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWildlifeSimulator(AgriMindState s, bool isHi) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(color: AppTheme.surfaceCard),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isHi ? "जानवर एनकाउंटर सिम्युलेटर" : "SIMULATE WILDLIFE VISITOR",
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () =>
                      s.simulateWildlifeEncounter("Nilgai (नीलगाय)"),
                  icon: const Icon(Icons.pets, size: 16),
                  label: const Text("Simulate Nilgai"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.surfaceCardHigh,
                    foregroundColor: AppTheme.textPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () =>
                      s.simulateWildlifeEncounter("Wild Boar (सूअर)"),
                  icon: const Icon(Icons.shield_moon_outlined, size: 16),
                  label: const Text("Simulate Boar"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.surfaceCardHigh,
                    foregroundColor: AppTheme.textPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildP7Banner(bool isHi) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(
        color: AppTheme.surfaceCard,
        borderColor: AppTheme.accentCyan.withValues(alpha: 0.4),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.accentCyan.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.eco, color: AppTheme.accentCyan, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "P7 • LEAF PHOTO REVIEW",
                  style: TextStyle(
                    color: AppTheme.accentCyan,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isHi
                      ? "पत्ती की तस्वीर का AI निरीक्षण"
                      : "AI Leaf Photo Observations",
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  isHi
                      ? "वास्तविक पत्ती की तस्वीर चुनें। AI सुझाव निश्चित निदान नहीं हैं।"
                      : "Select a real leaf photo. AI observations are not a confirmed diagnosis.",
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLeafDiagnosticCard(AgriMindState s, bool isHi) {
    return _LeafPhotoDiagnosisCard(state: s);
  }
}

class _LeafPhotoDiagnosisCard extends StatefulWidget {
  final AgriMindState state;
  const _LeafPhotoDiagnosisCard({required this.state});

  @override
  State<_LeafPhotoDiagnosisCard> createState() =>
      _LeafPhotoDiagnosisCardState();
}

class _LeafPhotoDiagnosisCardState extends State<_LeafPhotoDiagnosisCard> {
  final ImagePicker _picker = ImagePicker();
  XFile? _photo;
  bool _busy = false;
  bool _diagnosing = false;
  String? _error;
  String? _analysis;
  String? _caveat;

  bool get _isHindi => widget.state.isHindi;

  Future<void> _recoverLostPhoto() async {
    setState(() => _busy = true);
    try {
      final result = await _picker.retrieveLostData();
      if (result.exception != null) throw result.exception!;
      if (result.files != null && result.files!.isNotEmpty) {
        await _accept(result.files!.first);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _isHindi
              ? 'पिछली तस्वीर पुनः प्राप्त नहीं हुई। कृपया फिर से चुनें।'
              : 'The previous photo could not be recovered. Please choose it again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pick(ImageSource source) async {
    if (_busy || _diagnosing) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final photo = await _picker.pickImage(
        source: source,
        imageQuality: 90,
        maxWidth: 2048,
        maxHeight: 2048,
      );
      if (photo != null) await _accept(photo);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _isHindi
              ? 'तस्वीर नहीं चुनी जा सकी। कैमरा/फोटो अनुमति जाँचें।'
              : 'Could not select the photo. Check camera/photo permissions and availability.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _accept(XFile photo) async {
    final name = photo.name.replaceAll('\\', '/').split('/').last;
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    if (!{'jpg', 'jpeg', 'png', 'webp'}.contains(ext)) {
      if (mounted) {
        setState(
          () => _error = _isHindi
              ? 'केवल JPEG, PNG या WebP तस्वीर समर्थित है।'
              : 'Choose a JPEG, PNG, or WebP photo.',
        );
      }
      return;
    }
    try {
      final size = await photo.length();
      if (size == 0 || size > 5 * 1024 * 1024) {
        if (mounted) {
          setState(
            () => _error = _isHindi
                ? 'तस्वीर खाली है या 5 MB से बड़ी है।'
                : 'Photo is empty or exceeds the 5 MB limit.',
          );
        }
        return;
      }
      if (mounted) {
        setState(() {
          _photo = photo;
          _analysis = null;
          _caveat = null;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _isHindi
              ? 'तस्वीर पढ़ी नहीं जा सकी।'
              : 'The selected photo could not be read.',
        );
      }
    }
  }

  Future<void> _diagnose() async {
    final photo = _photo;
    if (photo == null || _diagnosing) return;
    setState(() {
      _diagnosing = true;
      _analysis = null;
      _error = null;
    });
    try {
      final result = await AiService.analyzeImage(
        imagePath: photo.path,
        fileName: photo.name,
        crop: widget.state.cropName,
        context: widget.state.currentField.name,
        isHindi: _isHindi,
      );
      if (mounted) {
        setState(() {
          _analysis = result['analysis'] as String;
          _caveat = result['caveat'] as String;
        });
      }
    } on AiServiceException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _isHindi
              ? 'विश्लेषण पूरा नहीं हुआ। बाद में फिर कोशिश करें।'
              : 'Analysis did not complete. Please try again later.',
        );
      }
    } finally {
      if (mounted) setState(() => _diagnosing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _recoverLostPhoto();
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final hi = _isHindi;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(color: AppTheme.surfaceCard),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hi ? 'पत्ती की वास्तविक तस्वीर' : 'REAL LEAF PHOTO',
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hi
                ? 'नमूना नाम से निदान नहीं बनता। तस्वीर तभी अपलोड होगी जब आप विश्लेषण चुनें।'
                : 'No diagnosis is inferred from a sample name. A real photo is uploaded only when you request analysis.',
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 11,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy || _diagnosing
                      ? null
                      : () => _pick(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined, size: 16),
                  label: Text(hi ? 'कैमरा' : 'Camera'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy || _diagnosing
                      ? null
                      : () => _pick(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined, size: 16),
                  label: Text(hi ? 'गैलरी' : 'Gallery'),
                ),
              ),
            ],
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          if (photo != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(photo.path),
                height: 180,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(
                  height: 80,
                  child: Center(child: Icon(Icons.broken_image_outlined)),
                ),
              ),
            ),
            Text(
              photo.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 10),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _diagnosing ? null : _diagnose,
                icon: _diagnosing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search),
                label: Text(
                  _diagnosing
                      ? (hi ? 'विश्लेषण…' : 'Analyzing…')
                      : (hi
                            ? 'पत्ती की तस्वीर का विश्लेषण करें'
                            : 'Analyze leaf photo'),
                ),
              ),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 11),
              ),
            ),
          if (_analysis != null) ...[
            const Divider(height: 20),
            Text(
              hi
                  ? 'AI दृश्य निरीक्षण (निश्चित निदान नहीं)'
                  : 'AI visual observations (not a definitive diagnosis)',
              style: const TextStyle(
                color: AppTheme.accentCyan,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _analysis!,
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _caveat ??
                  (hi
                      ? 'यह निश्चित कृषि निदान नहीं है; स्थानीय कृषि विशेषज्ञ से पुष्टि करें।'
                      : 'This is not a definitive agronomic diagnosis; confirm with a local agronomist.'),
              style: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 10,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
