"""Exercise private, persistent artifact tickets without contacting Cloud."""
import importlib.machinery
import importlib.util
import json
from pathlib import Path
import tempfile
import time
import unittest
from datetime import datetime, timezone
from unittest.mock import patch

PATH = Path(__file__).resolve().parents[1] / "tools/komodo-credential-helper"
URI = "https://api.elide.cloud/v1/bundles/files/komodo/1.2.3/linux_x86_64"


def load_helper(state):
    loader = importlib.machinery.SourceFileLoader("helper", str(PATH))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    loader.exec_module(module)
    module.STATE = state
    return module


class TicketsTest(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory()
        self.addCleanup(self.scratch.cleanup)
        self.state = Path(self.scratch.name) / "private"
        self.helper = load_helper(self.state)
        with self.helper.locked():
            self.helper.save(dict(access_token="fixture-access", refresh_token="fixture-refresh", expires_in=3600))
        self.expiry = int(time.time()) + 72 * 3600
        self.ticket = {
            "headers": {"Authorization": [f"Bearer {self.expiry}." + "a" * 64 + "." + "b" * 43]},
            "expires": datetime.fromtimestamp(self.expiry, timezone.utc).isoformat(),
        }

    def test_ticket_survives_restart_and_two_days_without_network(self):
        with patch.object(self.helper, "post", return_value=self.ticket) as post:
            first = self.helper.get(URI)
            post.assert_called_once()
        restarted = load_helper(self.state)
        with patch.object(restarted, "post", side_effect=AssertionError("unexpected network")):
            with patch.object(restarted.time, "time", return_value=self.expiry - 24 * 3600):
                self.assertEqual(first, restarted.get(URI))
        for file in [self.state / "session", *self.state.glob("ticket-*")]:
            self.assertEqual(file.stat().st_mode & 0o777, 0o600)

    def test_other_artifact_cannot_reuse_ticket(self):
        with patch.object(self.helper, "post", return_value=self.ticket) as post:
            self.helper.get(URI)
            self.helper.get(URI.replace("1.2.3", "1.2.4"))
            self.assertEqual(post.call_count, 2)

    def test_expired_ticket_is_replaced(self):
        with patch.object(self.helper, "post", return_value=self.ticket):
            self.helper.get(URI)
        cache, = self.state.glob("ticket-*")
        expired = dict(self.ticket, expires="2000-01-01T00:00:00Z")
        cache.write_text(json.dumps(expired))
        with patch.object(self.helper, "post", return_value=self.ticket) as post:
            self.helper.get(URI)
            post.assert_called_once()

    def test_cache_expiry_never_exceeds_signed_expiry(self):
        result = self.helper.ticket_response(dict(self.ticket, expires="2099-01-01T00:00:00Z"))
        expiry = datetime.fromisoformat(result["expires"].replace("Z", "+00:00")).timestamp()
        self.assertEqual(expiry, self.expiry - 60)

    def test_wrong_host_never_receives_credentials(self):
        with patch.object(self.helper, "post", side_effect=AssertionError("unexpected network")):
            self.assertEqual(self.helper.get(URI.replace("api.elide.cloud", "example.invalid")), {"headers": {}})


if __name__ == "__main__":
    unittest.main(verbosity=2)
