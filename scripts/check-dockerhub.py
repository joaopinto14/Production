"""Check the release PAT with a registry token request and a manifest HEAD."""
import base64
import http.client
import json
import os
from urllib.parse import urlencode

USER = "joaopinto14"
REPOSITORY = USER + "/production"


def request(host, method, path, headers):
    # No automatic redirects. Credentials are only sent to their intended host.
    connection = http.client.HTTPSConnection(host, timeout=20)
    try:
        connection.request(method, path, headers=headers)
        response = connection.getresponse()
        if response.status in (401, 403):
            raise SystemExit(f"{host} denied access. Check DOCKERHUB_TOKEN, expiry and repository permissions.")
        if response.status != 200:
            raise SystemExit(f"{host} returned HTTP {response.status}. Access could not be verified.")
        if method == "GET":
            return json.loads(response.read(65536))
    finally:
        connection.close()


def check():
    secret = os.environ.get("DOCKERHUB_TOKEN", "")
    if not secret.strip():
        raise SystemExit("DOCKERHUB_TOKEN is missing or empty in the release environment.")
    basic = base64.b64encode(f"{USER}:{secret}".encode()).decode()
    query = urlencode({"service": "registry.docker.io", "scope": f"repository:{REPOSITORY}:pull,push"})
    result = request("auth.docker.io", "GET", "/token?" + query, {"Authorization": "Basic " + basic})
    token = result.get("token") or result["access_token"]

    # A successful token exchange may grant only a subset of the requested scope.
    # Inspect the grant from Docker's TLS endpoint, then let the registry validate
    # the signed token on a read-only request. No upload session is created.
    _, payload, _ = token.split(".")
    claims = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
    allowed = any(
        grant.get("type") == "repository" and grant.get("name") == REPOSITORY
        and {"pull", "push"}.issubset(grant.get("actions", []))
        for grant in claims.get("access", [])
    )
    if not allowed:
        raise SystemExit(f"Docker Hub did not grant both pull and push for {REPOSITORY}.")
    request("registry-1.docker.io", "HEAD", f"/v2/{REPOSITORY}/manifests/latest", {
        "Authorization": "Bearer " + token,
        "Accept": "application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json",
    })
    print(f"Docker Hub authenticated. Confirmed pull and push grants for {REPOSITORY} and read latest. No upload performed.")


if __name__ == "__main__":
    try:
        check()
    except (OSError, http.client.HTTPException):
        raise SystemExit("Docker Hub connection failed. Check network and TLS, then retry.") from None
    except (KeyError, AttributeError, ValueError, TypeError):
        raise SystemExit("Unexpected Docker Hub response. Unable to verify permissions.") from None
