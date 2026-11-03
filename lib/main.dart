import 'package:flutter/material.dart';

import 'theme/app_theme.dart';
import 'models/agrimind_state.dart';
import 'widgets/first_time_setup_wizard.dart';
import 'widgets/visual_3d_learning_guide.dart';
import 'views/dashboard_view.dart';
import 'views/ten_problems_view.dart';
import 'views/raspberry_pi_hub_view.dart';
import 'views/live_camera_ai_view.dart';
import 'views/ai_chat_view.dart';
import 'views/safety_protection_view.dart';
import 'views/audit_log_view.dart';

void main() {
  runApp(const AgriMindApp());
}

class AgriMindApp extends StatelessWidget {
  const AgriMindApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AgriMind AI',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: const MainNavigationShell(),
    );
  }
}

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key, this.state});

  final AgriMindState? state;

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  late final AgriMindState _state;
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    _state = widget.state ?? AgriMindState();
    _state.addListener(_onStateUpdated);
  }

  void _onStateUpdated() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _state.removeListener(_onStateUpdated);
    if (widget.state == null) _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    final isHi = s.isHindi;

    final views = [
      DashboardView(
        state: s,
        onTabChange: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
      ),
      TenProblemsMasterView(
        state: s,
        onNavigateTab: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
      ),
      Visual3dLearningGuide(state: s),
      RaspberryPiHubView(state: s),
      LiveCameraAiView(state: s),
      AiChatView(state: s),
      SafetyProtectionView(state: s),
      AuditLogView(state: s),
    ];

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: Stack(
        children: [
          // Quiet ambient color keeps focus on the field, not chrome.
          Positioned(
            top: -100,
            right: -80,
            child: Container(
              width: 320,
              height: 320,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.accentGreen.withValues(alpha: 0.045),
              ),
            ),
          ),
          Positioned(
            bottom: 120,
            left: -80,
            child: Container(
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.accentCyan.withValues(alpha: 0.035),
              ),
            ),
          ),

          // Main App Content
          SafeArea(
            child: Column(
              children: [
                // Top App Bar with Official Logo
                _buildAppBar(context, s, isHi),

                // View Body
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 72),
                    child: views[_currentIndex],
                  ),
                ),
              ],
            ),
          ),

          // Bottom Glass Navigation Bar
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: _buildBottomNav(isHi),
          ),

          // First-Time Setup Wizard Modal
          if (s.showSetupWizard) FirstTimeSetupWizard(state: s),
        ],
      ),
    );
  }

  Widget _buildAppBar(BuildContext context, AgriMindState s, bool isHi) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.bgDark.withValues(alpha: 0.97),
        border: const Border(
          bottom: BorderSide(color: AppTheme.borderSubtle, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          // Official User-Provided Logo
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.asset(
              'assets/images/agrimind_logo.png',
              width: 34,
              height: 34,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        "AgriMind",
                        style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                          letterSpacing: -0.6,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.accentCyan.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          "AI",
                          style: TextStyle(
                            color: AppTheme.accentCyan,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: !s.pumpStateIsKnown
                            ? AppTheme.accentYellow
                            : s.isPumpRunning
                            ? AppTheme.accentGreen
                            : AppTheme.textMuted,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        s.fieldAreaAcres > 0
                            ? '${s.currentField.name} • ${s.fieldAreaAcres} ${isHi ? 'एकड़' : 'ac'}'
                            : (isHi
                                  ? 'खेत की जानकारी भरें'
                                  : 'Complete field setup'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(width: 8),

          // Quick Pi 5 Status Badge
          if (MediaQuery.sizeOf(context).width >= 480)
            InkWell(
              onTap: () {
                setState(() {
                  _currentIndex = 3; // Raspberry Pi 5 Hub
                });
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFC51162).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: s.isPiConnected
                        ? const Color(0xFFFF4081).withValues(alpha: 0.5)
                        : Colors.red.withValues(alpha: 0.5),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.memory_rounded,
                      size: 12,
                      color: Color(0xFFFF4081),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      "Pi 5",
                      style: TextStyle(
                        color: s.isPiConnected
                            ? const Color(0xFFFF4081)
                            : Colors.red,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Help / Setup Wizard Button
          IconButton(
            onPressed: () => s.openSetupWizard(),
            tooltip: isHi ? "सेटअप विज़ार्ड (Setup Wizard)" : "Setup Wizard",
            icon: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppTheme.surfaceCard,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.borderSubtle),
              ),
              child: const Icon(
                Icons.help_outline_rounded,
                color: AppTheme.accentCyan,
                size: 16,
              ),
            ),
          ),

          // Bilingual Language Switcher Button
          InkWell(
            onTap: () => s.toggleLanguage(),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppTheme.surfaceCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.borderLight),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.translate_rounded,
                    size: 13,
                    color: AppTheme.accentGreen,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    isHi ? "ENG" : "हिन्दी",
                    style: const TextStyle(
                      color: AppTheme.accentGreen,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNav(bool isHi) {
    // Keep the primary rail focused on pages with real, useful actions.
    final navItems = [
      {
        'index': 0,
        'icon': Icons.dashboard_outlined,
        'activeIcon': Icons.dashboard_rounded,
        'label': isHi ? 'होम' : 'Home',
      },
      {
        'index': 3,
        'icon': Icons.memory_outlined,
        'activeIcon': Icons.memory_rounded,
        'label': isHi ? 'पाई 5' : 'Pi',
      },
      {
        'index': 4,
        'icon': Icons.camera_alt_outlined,
        'activeIcon': Icons.camera_alt_rounded,
        'label': isHi ? 'कैमरा' : 'Camera',
      },
      {
        'index': 5,
        'icon': Icons.chat_bubble_outline_rounded,
        'activeIcon': Icons.chat_bubble_rounded,
        'label': isHi ? 'चैट' : 'AI Chat',
      },
      {
        'index': 6,
        'icon': Icons.security_outlined,
        'activeIcon': Icons.security_rounded,
        'label': isHi ? 'सुरक्षा' : 'Safety',
      },
      {
        'index': 7,
        'icon': Icons.receipt_long_outlined,
        'activeIcon': Icons.receipt_long_rounded,
        'label': isHi ? 'ऑडिट' : 'Audit',
      },
    ];

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark.withValues(alpha: 0.98),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.borderSubtle),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 20,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          children: navItems.map((item) {
            final tabIndex = item['index'] as int;
            final isSelected = _currentIndex == tabIndex;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: InkWell(
                onTap: () => setState(() => _currentIndex = tabIndex),
                borderRadius: BorderRadius.circular(16),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  constraints: const BoxConstraints(minWidth: 52),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppTheme.accentGreen.withValues(alpha: 0.14)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isSelected
                          ? AppTheme.accentGreen.withValues(alpha: 0.38)
                          : Colors.transparent,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isSelected
                            ? item['activeIcon'] as IconData
                            : item['icon'] as IconData,
                        size: 19,
                        color: isSelected
                            ? AppTheme.accentGreen
                            : AppTheme.textMuted,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item['label'] as String,
                        style: TextStyle(
                          color: isSelected
                              ? AppTheme.accentGreen
                              : AppTheme.textMuted,
                          fontSize: 9,
                          fontWeight: isSelected
                              ? FontWeight.w800
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}
