import os, sys, tempfile
from unittest.mock import patch
import pytest

DB = tempfile.NamedTemporaryFile(suffix='.sqlite', delete=False).name
os.environ['AGRIMIND_DB_PATH'] = DB
os.environ['AGRIMIND_API_TOKEN'] = 'unit-api-key'
os.environ['AGRIMIND_MODE'] = 'simulation'
for key in ['OPENROUTER_API_KEY', 'OPENROUTER_VISION_MODEL', 'SMTP_HOST', 'SMTP_PORT', 'SMTP_USERNAME', 'SMTP_PASSWORD', 'SMTP_FROM', 'AGRIMIND_PI_EDGE_URL', 'AGRIMIND_PI_TOKEN']:
    os.environ.pop(key, None)
sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))
import alerts, main
from fastapi.testclient import TestClient


@pytest.fixture(scope='module')
def client():
    with TestClient(main.app) as test_client:
        yield test_client


@pytest.fixture(autouse=True)
def clean(monkeypatch):
    monkeypatch.setenv('AGRIMIND_API_TOKEN', 'unit-api-key')
    with main.connection() as conn:
        conn.execute('DELETE FROM alert_deliveries')
        conn.execute('DELETE FROM alert_subscriptions')
    yield


def auth():
    return {'X-API-Key': 'unit-api-key'}


def ready_env(monkeypatch):
    values = {
        'AGRIMIND_AI_PROVIDER': 'openrouter', 'SMTP_HOST': 'smtp.example.test',
        'SMTP_PORT': '465', 'SMTP_USERNAME': 'user', 'SMTP_PASSWORD': 'test-only',
        'SMTP_FROM': 'alerts@example.test', 'SMTP_SECURITY': 'ssl',
        'OPENROUTER_API_KEY': 'test-key', 'OPENROUTER_VISION_MODEL': 'vision-test',
    }
    for key, value in values.items():
        monkeypatch.setenv(key, value)


def test_owner_auth_and_no_verification_claim(client):
    assert client.get('/api/alerts/settings').status_code == 401
    assert client.post('/api/alerts/settings', json={
        'recipient_email': 'owner@example.org', 'enabled': True, 'consent_periodic_ai': True,
    }).status_code == 401
    response = client.get('/api/alerts/settings', headers=auth())
    assert response.status_code == 200
    body = response.json()
    assert body['enabled'] is False and body['monitor_active'] is False
    assert 'recipient_verified' not in body and 'verified' not in body
    assert not any('password' in key.lower() or 'key' in key.lower() for key in body)
    assert 'unit-api-key' not in response.text


def test_no_otp_endpoints_or_phone_sms_surface(client):
    headers = auth()
    assert client.post('/api/auth/email/request-otp', headers=headers, json={'email': 'owner@example.org'}).status_code == 404
    assert client.post('/api/auth/email/verify-otp', headers=headers, json={'email': 'owner@example.org', 'otp': '123456'}).status_code == 404
    assert client.get('/api/auth/email/status', headers=headers, params={'email': 'owner@example.org'}).status_code == 404


def test_authenticated_recipient_opt_in_needs_consent_and_valid_email(client):
    headers = auth()
    payload = {'recipient_email': 'owner@example.org', 'enabled': True, 'consent_periodic_ai': True}
    response = client.post('/api/alerts/settings', headers=headers, json=payload)
    assert response.status_code == 200
    assert response.json()['enabled'] is True
    assert response.json()['recipient_email'] == 'owner@example.org'
    assert 'recipient_verified' not in response.json()
    assert client.get('/api/alerts/settings', headers=headers, params={'email': 'owner@example.org'}).json()['enabled'] is True
    no_consent = {**payload, 'recipient_email': 'no-consent@example.org', 'consent_periodic_ai': False}
    assert client.post('/api/alerts/settings', headers=headers, json=no_consent).status_code == 422
    bad_email = {**payload, 'recipient_email': 'bad\r\nBcc:evil@example.net'}
    assert client.post('/api/alerts/settings', headers=headers, json=bad_email).status_code == 422
    assert client.post('/api/alerts/settings', headers=headers, json={**payload, 'unexpected': True}).status_code == 422
    assert client.post('/api/alerts/settings', headers=headers, json={**payload, 'enabled': False, 'consent_periodic_ai': False}).status_code == 200


def _settings(email='owner@example.org', *, enabled=True, consent=True):
    with main.connection() as conn:
        conn.execute('INSERT OR REPLACE INTO alert_subscriptions(recipient_email,enabled,consent_periodic_ai) VALUES(?,?,?)', (email, int(enabled), int(consent)))


def test_email_alert_delivery_requires_only_saved_enabled_consented_valid_address(monkeypatch):
    ready_env(monkeypatch)
    _settings()
    sent = []
    monkeypatch.setattr(alerts, 'send_mail', lambda to, subject, body: sent.append((to, body)))
    monkeypatch.setattr(alerts, 'classify_image', lambda image: {'humans': True, 'animals': ['unknownanimal', 'okapi']})
    result = alerts.service.check(lambda: b'actualtestjpeg', recipient_email='owner@example.org', manual=True)
    assert result['emails_sent'] == 3
    assert {item[0] for item in sent} == {'owner@example.org'}
    assert any('Human' in item[1] for item in sent)
    assert any('unknownanimal' in item[1] for item in sent)
    assert alerts.service.check(lambda: b'actualtestjpeg', recipient_email='owner@example.org', manual=True)['emails_sent'] == 0


def test_alert_delivery_rejects_unsaved_invalid_unconsented_and_disabled_recipients(monkeypatch):
    ready_env(monkeypatch)
    _settings('disabled@example.org', enabled=False)
    _settings('unconsented@example.org', consent=False)
    sent = []
    monkeypatch.setattr(alerts, 'send_mail', lambda *args: sent.append(args))
    for email, expected in [
        ('absent@example.org', 'alerts_disabled'),
        ('disabled@example.org', 'alerts_disabled'),
        ('unconsented@example.org', 'alerts_disabled'),
        ('not-an-email', 'recipient_not_configured'),
    ]:
        with pytest.raises(RuntimeError, match=expected):
            alerts.service.check(lambda: b'frame', recipient_email=email, manual=True)
    assert sent == []


def test_bad_classifier_and_unavailable_fail_not_false_negative(monkeypatch):
    ready_env(monkeypatch)
    _settings()
    sent = []
    monkeypatch.setattr(alerts, 'send_mail', lambda *args: sent.append(args))
    monkeypatch.setattr(alerts, 'classify_image', lambda image: (_ for _ in ()).throw(RuntimeError('invalid_classifier_response')))
    with pytest.raises(RuntimeError, match='invalid_classifier_response'):
        alerts.service.check(lambda: b'x', recipient_email='owner@example.org', manual=True)
    monkeypatch.setattr(alerts, 'classify_image', lambda image: (_ for _ in ()).throw(RuntimeError('vision_unavailable')))
    with pytest.raises(RuntimeError, match='vision_unavailable'):
        alerts.service.check(lambda: b'x', recipient_email='owner@example.org', manual=True)
    assert not sent


def test_real_classifier_strict_schema_rejects_bad_json(monkeypatch):
    ready_env(monkeypatch)

    class Response:
        status_code = 200
        def json(self):
            return {'choices': [{'message': {'content': 'not json'}}]}

    monkeypatch.setattr(alerts.requests, 'post', lambda *args, **kwargs: Response())
    with pytest.raises(RuntimeError, match='invalid_classifier_response'):
        alerts.classify_image(b'\xff\xd8\xffx\xff\xd9')


def test_failed_smtp_not_deduplicated(monkeypatch):
    ready_env(monkeypatch)
    _settings()
    monkeypatch.setattr(alerts, 'classify_image', lambda image: {'humans': False, 'animals': ['fox']})
    monkeypatch.setattr(alerts, 'send_mail', lambda *args: (_ for _ in ()).throw(RuntimeError('smtp_delivery_failed')))
    with pytest.raises(RuntimeError, match='smtp_delivery_failed'):
        alerts.service.check(lambda: b'x', recipient_email='owner@example.org', manual=True)
    with main.connection() as conn:
        assert conn.execute('SELECT count(*) FROM alert_deliveries').fetchone()[0] == 0


def test_no_real_camera_never_classifies_or_emails(client, monkeypatch):
    calls = []
    monkeypatch.setattr(alerts, 'classify_image', lambda image: calls.append('vision'))
    monkeypatch.setattr(alerts, 'send_mail', lambda *args: calls.append('smtp'))
    response = client.post('/api/alerts/check-now', headers=auth(), json={'recipient_email': 'owner@example.org'})
    assert response.status_code == 503 and response.json()['detail']['code'] == 'CAMERA_UNAVAILABLE'
    assert not calls


def test_scoped_settings_do_not_expose_or_overwrite_other_subscribers(client):
    headers = auth()
    for email in ('first@example.org', 'second@example.org'):
        response = client.post('/api/alerts/settings', headers=headers, json={
            'recipient_email': email, 'enabled': True, 'consent_periodic_ai': True,
        })
        assert response.status_code == 200
    assert client.get('/api/alerts/settings', headers=headers).json()['recipient_email'] == ''
    assert client.get('/api/alerts/settings', headers=headers, params={'email': 'first@example.org'}).json()['enabled'] is True
    assert client.get('/api/alerts/settings', headers=headers, params={'email': 'second@example.org'}).json()['enabled'] is True


def test_periodic_fans_out_once_to_saved_enabled_consented_valid_emails(monkeypatch):
    ready_env(monkeypatch)
    for email in ('one@example.org', 'two@example.org'):
        _settings(email)
    calls, sent = [], []
    monkeypatch.setattr(alerts, 'classify_image', lambda image: (calls.append(image) or {'humans': False, 'animals': ['unknownanimal']}))
    monkeypatch.setattr(alerts, 'send_mail', lambda to, subject, body: sent.append(to))
    result = alerts.service.check(lambda: b'real-frame-by-fixture', recipient_email=None, manual=False)
    assert len(calls) == 1 and result['emails_sent'] == 2 and set(sent) == {'one@example.org', 'two@example.org'}


def test_old_otp_tables_are_ignored_not_used_to_assert_ownership(monkeypatch):
    # A pre-existing installation can retain legacy SQLite tables; their rows
    # neither grant ownership status nor gate alert delivery.
    with main.connection() as conn:
        conn.execute('CREATE TABLE IF NOT EXISTS verified_emails(email TEXT PRIMARY KEY, verified_at TEXT NOT NULL)')
        conn.execute("INSERT OR REPLACE INTO verified_emails VALUES('old@example.org','legacy timestamp')")
    ready_env(monkeypatch)
    _settings('old@example.org')
    sent = []
    monkeypatch.setattr(alerts, 'send_mail', lambda to, subject, body: sent.append(to))
    monkeypatch.setattr(alerts, 'classify_image', lambda image: {'humans': True, 'animals': []})
    result = alerts.service.check(lambda: b'frame', recipient_email='old@example.org', manual=True)
    assert result['emails_sent'] == 1 and sent == ['old@example.org']
    assert not hasattr(alerts, 'is_verified')
