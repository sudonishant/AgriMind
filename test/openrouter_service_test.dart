import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/services/openrouter_service.dart';

void main() {
  group('OpenRouter OAuth and free-model safeguards', () {
    test('creates the RFC 7636 S256 challenge from the verifier', () {
      const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
      expect(
        OpenRouterOAuthService.codeChallengeFor(verifier),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    test('uses OpenRouter’s free-model router, not a selectable paid model',
        () {
      expect(OpenRouterChatService.endpoint,
          'https://openrouter.ai/api/v1/chat/completions');
      expect(OpenRouterChatService.requestedModel, 'openrouter/free');
    });
  });
}
