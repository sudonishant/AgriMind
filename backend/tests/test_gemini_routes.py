"""Route integration tests use mocks only, never external AI or email delivery."""
import json
import pytest
from fastapi.testclient import TestClient
import main
import alerts
from gemini_provider import GeminiProvider, GeminiProviderError


@pytest.fixture
def client(monkeypatch):
    monkeypatch.setenv('AGRIMIND_API_TOKEN', 'gemini-route-unit-token')
    monkeypatch.setenv('AGRIMIND_AI_PROVIDER', 'gemini')
    monkeypatch.setenv('GEMINI_API_KEY', 'not-a-real-gemini-key')
    monkeypatch.delenv('GEMINI_TEXT_MODEL', raising=False)
    monkeypatch.setattr(main, 'paid_route_limit', lambda *args: None)
    with TestClient(main.app) as instance:
        yield instance


HEADERS = {'X-API-Key': 'gemini-route-unit-token'}
JPEG = b'\xff\xd8\xff' + b'unit-test-image' + b'\xff\xd9'


def test_default_gemini_chat_route(client, monkeypatch):
    calls = []
    def generate(self, prompt, **kwargs):
        calls.append((prompt, kwargs))
        return 'Please provide a recent soil reading.'
    monkeypatch.setattr(GeminiProvider, 'generate', generate)
    result = client.post('/api/ai/chat', headers=HEADERS,
                         json={'prompt': 'Should I water?', 'context': 'Manual reading, not live', 'language': 'hi'})
    assert result.status_code == 200
    assert result.json()['source'] == 'Gemini'
    assert result.json()['model'] == 'gemini-3.1-flash-lite'
    assert result.json()['grounded'] is False
    assert 'simple Hindi' in calls[0][0]
    assert 'unverified' in calls[0][0]
    assert 'not-a-real-gemini-key' not in result.text


def test_gemini_error_never_uses_paid_fallback(client, monkeypatch):
    monkeypatch.setenv('OPENROUTER_API_KEY', 'legacy-key-must-never-be-used')
    def unavailable(*args, **kwargs):
        raise GeminiProviderError('provider_rejected')
    monkeypatch.setattr(GeminiProvider, 'generate', unavailable)
    def forbidden(*args, **kwargs):
        pytest.fail('Gemini failure must never trigger a legacy paid provider request')
    monkeypatch.setattr(main.requests, 'post', forbidden)
    response = client.post('/api/ai/chat', headers=HEADERS, json={'prompt': 'hello', 'language': 'en'})
    assert response.status_code == 503
    assert 'legacy-key' not in response.text
    assert 'not-a-real-gemini-key' not in response.text


def test_leaf_image_uses_gemini_and_has_no_invented_confidence(client, monkeypatch):
    captured = {}
    def generate(self, prompt, **kwargs):
        captured.update(kwargs)
        return 'Possible leaf stress; this is not a confirmed diagnosis.'
    monkeypatch.setattr(GeminiProvider, 'generate', generate)
    response = client.post('/api/leaf/diagnose', headers=HEADERS,
                           files={'image': ('leaf.jpg', JPEG, 'image/jpeg')}, data={'language': 'en'})
    assert response.status_code == 200
    body = response.json()
    assert body['diagnosed'] is True
    assert body['confidence'] is None and body['severity'] is None
    assert body['model'] == 'gemini-3.1-flash-lite'
    assert captured['jpeg'] == JPEG
    assert captured['mime_type'] == 'image/jpeg'


def test_gemini_leaf_rejects_webp_explicitly(client, monkeypatch):
    def forbidden(*args, **kwargs):
        pytest.fail('unsupported format must not invoke inference')
    monkeypatch.setattr(GeminiProvider, 'generate', forbidden)
    response = client.post('/api/leaf/diagnose', headers=HEADERS,
                           files={'image': ('leaf.webp', b'RIFF\x00\x00\x00\x00WEBPunit', 'image/webp')})
    assert response.status_code == 415


def test_gemini_human_animal_classifier_preserves_strict_schema(client, monkeypatch):
    def generate(self, prompt, **kwargs):
        assert kwargs['json_output'] is True and kwargs['jpeg'] == JPEG
        assert 'Do not identify people or faces' in prompt
        return json.dumps({'humans': True, 'animals': ['elephant', 'unknownanimal', 'elephant']})
    monkeypatch.setattr(GeminiProvider, 'generate', generate)
    assert alerts.configured_vision() is True
    assert alerts.classify_image(JPEG) == {'humans': True, 'animals': ['elephant', 'unknownanimal']}
    monkeypatch.setattr(GeminiProvider, 'generate', lambda *args, **kwargs: '{"humans":"false","animals":[]}')
    with pytest.raises(RuntimeError, match='invalid_classifier_response'):
        alerts.classify_image(JPEG)


def test_unknown_or_paid_model_configuration_is_not_ready(client, monkeypatch):
    monkeypatch.setenv('GEMINI_TEXT_MODEL', 'gemini-paid-model')
    assert alerts.configured_vision() is False
    monkeypatch.setenv('AGRIMIND_AI_PROVIDER', 'unknown')
    response = client.post('/api/ai/chat', headers=HEADERS, json={'prompt': 'hello'})
    assert response.status_code == 503
