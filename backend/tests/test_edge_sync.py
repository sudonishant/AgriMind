import json
import os
import tempfile
import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient


class EdgeSyncTests(unittest.TestCase):
    def setUp(self):
        self.db_file = tempfile.NamedTemporaryFile(prefix="edge-events-", suffix=".sqlite", delete=False)
        self.db_file.close()
        self.env = patch.dict(os.environ, {"AGRIMIND_DB_PATH": self.db_file.name,
                                           "AGRIMIND_API_TOKEN": "edge-test-key"})
        self.env.start()
        import database
        import main
        self.database, self.main = database, main
        database.init_db()
        self.client = TestClient(main.app)
        self.headers = {"X-API-Key": "edge-test-key"}

    def tearDown(self):
        self.env.stop()
        try:
            os.unlink(self.db_file.name)
        except FileNotFoundError:
            pass

    @staticmethod
    def payload(**changes):
        data = {"event_id": "d9428888-122b-4d12-a4c2-b8aec96fa3c0",
                "pi_id": "farm-pi-01", "occurred_at": "2026-04-12T13:45:30Z",
                "label": "deer", "confidence": 0.93, "kind": "animal",
                "sound_commanded": False}
        data.update(changes)
        return data

    def test_auth_required_on_upload_and_history(self):
        self.assertEqual(self.client.post("/api/edge/events", json=self.payload()).status_code, 401)
        self.assertEqual(self.client.get("/api/events").status_code, 401)
        self.assertEqual(self.client.get("/api/events", headers={"X-API-Key": "bad"}).status_code, 401)

    def test_persisted_upload_exact_duplicate_and_truthful_history(self):
        self.assertEqual(self.client.get("/api/events", headers=self.headers).json(), {"events": []})
        first = self.client.post("/api/edge/events", headers=self.headers, json=self.payload())
        self.assertEqual(first.status_code, 200)
        self.assertEqual(first.json(), {"status": "stored", "event_id": self.payload()["event_id"]})
        retry_payload = self.payload(occurred_at="2026-04-12T13:45:30+00:00")
        retry = self.client.post("/api/edge/events", headers=self.headers, json=retry_payload)
        self.assertEqual(retry.status_code, 200)
        self.assertEqual(retry.json()["status"], "duplicate")
        history = self.client.get("/api/events", headers=self.headers).json()["events"]
        self.assertEqual(len(history), 1)
        self.assertEqual({key: history[0][key] for key in ("event_id", "pi_id", "label", "confidence", "kind", "sound_commanded", "source")},
                         {"event_id": self.payload()["event_id"], "pi_id": "farm-pi-01", "label": "deer",
                          "confidence": 0.93, "kind": "animal", "sound_commanded": False, "source": "edge"})
        self.assertEqual(history[0]["occurred_at"], "2026-04-12T13:45:30.000000Z")

    def test_changed_payload_reusing_id_conflicts_and_is_not_acknowledged(self):
        self.client.post("/api/edge/events", headers=self.headers, json=self.payload())
        changed = self.client.post("/api/edge/events", headers=self.headers, json=self.payload(label="fox"))
        self.assertEqual(changed.status_code, 409)
        self.assertEqual(changed.json()["detail"]["code"], "EVENT_ID_CONFLICT")
        self.assertEqual(self.client.get("/api/events", headers=self.headers).json()["events"][0]["label"], "deer")

    def test_rejects_malformed_unknown_fields_invalid_timestamp_confidence_and_bounds(self):
        invalid = [
            self.payload(extra=True),
            {key: value for key, value in self.payload().items() if key != "label"},
            self.payload(occurred_at="2026-04-12T13:45:30"),
            self.payload(occurred_at="2026-04-12T13:45:30+01:00"),
            self.payload(confidence=1.01), self.payload(confidence=-0.1),
            self.payload(confidence=True),
            self.payload(kind="dog"), self.payload(sound_commanded=1),
            self.payload(label="x" * 121), self.payload(pi_id=""),
        ]
        for event in invalid:
            response = self.client.post("/api/edge/events", headers=self.headers, json=event)
            self.assertEqual(response.status_code, 422, event)
        malformed = self.client.post("/api/edge/events", headers={**self.headers, "Content-Type": "application/json"}, content=b"{broken")
        self.assertEqual(malformed.status_code, 422)
        nonstandard = self.client.post("/api/edge/events", headers={**self.headers, "Content-Type": "application/json"},
                                       content=b'{"event_id":"d9428888-122b-4d12-a4c2-b8aec96fa3c0","pi_id":"pi","occurred_at":"2026-04-12T13:45:30Z","label":"deer","confidence":NaN,"kind":"animal","sound_commanded":false}')
        self.assertEqual(nonstandard.status_code, 422)
        self.assertEqual(self.client.get("/api/events", headers=self.headers).json(), {"events": []})

    def test_rejects_oversized_request(self):
        response = self.client.post("/api/edge/events", headers=self.headers,
                                    content=b" " * 4097)
        self.assertEqual(response.status_code, 413)

    def test_limit_is_bounded(self):
        self.assertEqual(self.client.get("/api/events?limit=501", headers=self.headers).status_code, 422)


if __name__ == "__main__":
    unittest.main()
