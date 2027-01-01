"""Offline checks for the Docker Hub preflight. Never use real credentials."""
import base64
import contextlib
import io
import json
import os
from pathlib import Path
import runpy
import unittest
from unittest.mock import Mock, patch
from urllib.parse import parse_qs, urlsplit

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/check-dockerhub.py"
PAT = "synthetic-pat"
REPO = "joaopinto14/production"


def response(status, data=None):
    result = Mock(status=status)
    result.read.return_value = json.dumps(data).encode()
    return result


def grant(actions, name=REPO):
    data = {"access": [{"type": "repository", "name": name, "actions": actions}]}
    payload = base64.urlsafe_b64encode(json.dumps(data).encode()).decode().rstrip("=")
    return "header." + payload + ".signature"


class Preflight(unittest.TestCase):
    def execute(self, replies, expected=None, secret=PAT):
        output = io.StringIO()
        with patch.dict(os.environ, {"DOCKERHUB_TOKEN": secret}), \
                patch("http.client.HTTPSConnection") as connect, \
                contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            connect.return_value.getresponse.side_effect = replies
            if expected:
                with self.assertRaisesRegex(SystemExit, expected) as error:
                    runpy.run_path(str(SCRIPT), run_name="__main__")
                self.assertNotIn(PAT, str(error.exception))
            else:
                runpy.run_path(str(SCRIPT), run_name="__main__")
                self.assertIn("Confirmed pull and push", output.getvalue())
            self.assertNotIn(PAT, output.getvalue())
            self.assertNotIn("header.", output.getvalue())
            calls = connect.return_value.request.call_args_list
            self.assertTrue(all(c.args[0] in ("GET", "HEAD") for c in calls))
            return connect, calls

    def test_only_read_requests_and_no_credentials_in_paths(self):
        token = grant(["pull", "push"])
        connect, calls = self.execute([response(200, {"token": token}), response(200)])
        self.assertEqual([c.args[0] for c in connect.call_args_list],
                         ["auth.docker.io", "registry-1.docker.io"])
        auth, manifest = calls
        self.assertEqual(auth.args[0], "GET")
        url = urlsplit(auth.args[1])
        self.assertEqual(url.path, "/token")
        self.assertEqual(parse_qs(url.query), {"service": ["registry.docker.io"],
                                              "scope": [f"repository:{REPO}:pull,push"]})
        self.assertEqual(auth.kwargs["headers"]["Authorization"],
                         "Basic " + base64.b64encode(f"joaopinto14:{PAT}".encode()).decode())
        self.assertEqual(manifest.args, ("HEAD", f"/v2/{REPO}/manifests/latest"))
        self.assertEqual(manifest.kwargs["headers"]["Authorization"], "Bearer " + token)

    def test_missing_secret_never_connects(self):
        connect, _ = self.execute([], "missing or empty", " ")
        connect.assert_not_called()

    def test_unauthorized_redirect_or_rate_limit(self):
        for status in (401, 403, 302, 429, 503):
            with self.subTest(status=status):
                _, calls = self.execute([response(status, PAT)], "denied access|HTTP")
                self.assertEqual(len(calls), 1)

    def test_wrong_repository_or_insufficient_permissions(self):
        for token in (grant(["pull"]), grant(["push"]), grant([]), grant(["pull", "push"], "other/repo")):
            _, calls = self.execute([response(200, {"token": token})], "did not grant")
            self.assertEqual(len(calls), 1)

    def test_registry_rejection_fails_even_with_both_grants(self):
        self.execute([response(200, {"access_token": grant(["pull", "push"])}),
                      response(401)], "denied access")

    def test_malformed_token_and_transport_errors_do_not_leak_details(self):
        self.execute([response(200, {"token": PAT})], "Unexpected")
        self.execute([OSError(PAT)], "connection failed")

    def test_workflow_is_separate_from_release(self):
        workflows = ROOT / ".github/workflows"
        check = (workflows / "dockerhub-check.yml").read_text()
        self.assertIn("environment: release", check)
        self.assertIn("secrets.DOCKERHUB_TOKEN", check)
        self.assertIn("v[0-9]+-[0-9]+-[0-9]+-preflight-[0-9a-f]+", check)
        self.assertIn("python3 -I scripts/check-dockerhub.py", check)
        for forbidden in ("pull_request", "workflow_run", ": write", "docker push", "--push", "gh release"):
            self.assertNotIn(forbidden, check)
        self.assertIn("- 'v*.*.*'", (workflows / "release.yml").read_text())


if __name__ == "__main__":
    unittest.main()
