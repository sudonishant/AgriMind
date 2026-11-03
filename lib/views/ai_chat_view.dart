import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../models/agrimind_state.dart';
import '../services/ai_service.dart';
import '../services/farm_context.dart';
import '../widgets/ai_processing_bot.dart';
import 'gemini_live_call_view.dart';

class ChatMessage {
  final String text;
  final bool isUser;
  final String timestamp;

  ChatMessage({
    required this.text,
    required this.isUser,
    required this.timestamp,
  });
}

class AiChatView extends StatefulWidget {
  final AgriMindState state;

  const AiChatView({super.key, required this.state});

  @override
  State<AiChatView> createState() => _AiChatViewState();
}

class _AiChatViewState extends State<AiChatView> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _isLoading = false;

  final List<ChatMessage> _messages = [
    ChatMessage(
      text: "नमस्ते! AgriMind खेती से जुड़े सवालों में मदद कर सकता है। AI उत्तर तभी उपलब्ध होंगे जब सुरक्षित backend सेवा configure हो।",
      isUser: false,
      timestamp: "अभी",
    ),
  ];

  Future<void> _sendMessage(String text) async {
    if (_isLoading || text.trim().isEmpty) return;
    if (text.trim().length > 4000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Question is too long (maximum 4,000 characters).'),
        ),
      );
      return;
    }
    _controller.clear();

    final userMsg = ChatMessage(text: text, isUser: true, timestamp: "अभी");

    setState(() {
      _messages.add(userMsg);
      _isLoading = true;
    });

    _scrollToBottom();

    final isHi = widget.state.isHindi;
    final contextInfo = buildFarmAiContext(widget.state);

    String reply;
    try {
      reply = await AiService.chatWithAgriMind(
        prompt: text,
        currentContext: contextInfo,
        isHindi: isHi,
      );
    } on AiServiceException catch (error) {
      reply = isHi
          ? 'AI सेवा अभी उपलब्ध नहीं है: ${error.message}'
          : 'AI service unavailable: ${error.message}';
    } catch (_) {
      reply = isHi
          ? 'AI सेवा में त्रुटि हुई। कृपया बाद में फिर कोशिश करें।'
          : 'The AI service failed. Please try again later.';
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
        _messages.add(
          ChatMessage(text: reply, isUser: false, timestamp: "अभी"),
        );
      });
      _scrollToBottom();

      // Optional on-device speech; it does not depend on or claim a cloud voice.
      try {
        await widget.state.audio.speak(text: reply, isHindi: isHi);
      } catch (_) {
        // Text remains available when the device TTS engine is unsupported.
      }
      if (mounted && widget.state.audio.lastError != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(widget.state.audio.lastError!)));
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final isHi = s.isHindi;

    return Column(
      children: [
        // Top AI Status Bar with Logo and Active Khet
        _buildTopHeader(s, isHi),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Text(
            isHi
                ? 'संदेश/खेत की जानकारी AI सेवा को भेजी जाती है। Gemini फ्री टियर डेटा सुधार के लिए उपयोग कर सकता है; सीमाएँ लागू हैं। निजी जानकारी न भेजें।'
                : 'Messages and farm context go to the AI provider. Gemini free tier may use data to improve products; quotas apply. Avoid sensitive details.',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
          ),
        ),

        // Messages List
        Expanded(
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            itemCount: _messages.length,
            itemBuilder: (context, idx) {
              return _buildMessageItem(_messages[idx], s, isHi);
            },
          ),
        ),

        if (_isLoading)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: AiProcessingBot(
                message: isHi ? 'AI जवाब सोच रही है…' : 'AI is thinking…',
              ),
            ),
          ),

        // Quick Preset Prompts
        _buildPresetChips(isHi),

        // Input Field
        _buildInputRow(isHi),
      ],
    );
  }

  Widget _buildTopHeader(AgriMindState s, bool isHi) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark,
        border: const Border(bottom: BorderSide(color: AppTheme.borderSubtle)),
      ),
      child: Row(
        children: [
          Image.asset('assets/images/agrimind_logo.png', width: 34, height: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 2,
                  children: [
                    const Text(
                      "AgriMind AI Advisor",
                      style: TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceCard,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        "AI AVAILABILITY UNKNOWN",
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  "${s.currentField.name} • ${s.cropName}",
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('openGeminiLiveCall'),
            tooltip: isHi ? 'लाइव बातचीत' : 'Live conversation',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => GeminiLiveCallView(state: s),
              ),
            ),
            icon: const Icon(Icons.call, color: AppTheme.accentGreen),
          ),
        ],
      ),
    );
  }

  Widget _buildPresetChips(bool isHi) {
    final chips = isHi
        ? [
            "फसल को पानी की जरूरत कैसे पहचानें?",
            "मिट्टी की जांच कैसे करवानी चाहिए?",
            "पत्ती पर पीले धब्बे दिखें तो क्या जांचें?",
          ]
        : [
            "How can I tell if my crop needs water?",
            "How should I get my soil tested?",
            "What should I check if leaves have yellow spots?",
          ];

    return Container(
      height: 38,
      margin: const EdgeInsets.only(bottom: 6),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: chips.length,
        itemBuilder: (context, idx) {
          return InkWell(
            onTap: () => _sendMessage(chips[idx]),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.surfaceCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.borderSubtle),
              ),
              child: Center(
                child: Text(
                  chips[idx],
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMessageItem(ChatMessage msg, AgriMindState s, bool isHi) {
    final isUser = msg.isUser;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            Image.asset(
              'assets/images/agrimind_logo.png',
              width: 28,
              height: 28,
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isUser ? AppTheme.accentGreen : AppTheme.surfaceCard,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(isUser ? 16 : 4),
                  bottomRight: Radius.circular(isUser ? 4 : 16),
                ),
                border: Border.all(
                  color: isUser ? Colors.transparent : AppTheme.borderLight,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    msg.text,
                    style: TextStyle(
                      color: isUser ? Colors.black : AppTheme.textPrimary,
                      fontSize: 13,
                      height: 1.4,
                      fontWeight: isUser ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  if (!isUser) ...[
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        InkWell(
                          onTap: () =>
                              s.audio.speak(text: msg.text, isHindi: isHi),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.volume_up_rounded,
                                size: 14,
                                color: AppTheme.accentGreen,
                              ),
                              SizedBox(width: 4),
                              Text(
                                "सुनें (Audio)",
                                style: TextStyle(
                                  color: AppTheme.accentGreen,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputRow(bool isHi) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: const BoxDecoration(
        color: AppTheme.surfaceDark,
        border: Border(top: BorderSide(color: AppTheme.borderSubtle)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: AppTheme.surfaceCard,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: AppTheme.borderSubtle),
              ),
              child: TextField(
                controller: _controller,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  hintText: isHi
                      ? "खेती से जुड़ा कोई भी सवाल पूछें..."
                      : "Ask any farming or soil question...",
                  hintStyle: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                  ),
                  border: InputBorder.none,
                ),
                onSubmitted: _sendMessage,
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: () => _sendMessage(_controller.text),
            icon: Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: AppTheme.accentGreen,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.send_rounded,
                color: Colors.black,
                size: 16,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
