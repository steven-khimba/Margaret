#!/bin/sh
set -eu
if [ "${CONFIGURATION:-}" != "Release" ]; then
  exit 0
fi
python3 - <<'PY'
import os
import sys
from urllib.parse import urlsplit

try:
    url = urlsplit(os.environ.get("MARGARET_SERVICE_URL", ""))
    valid = (
        url.scheme == "https"
        and url.hostname
        and "." in url.hostname
        and url.hostname not in {"127.0.0.1", "0.0.0.0"}
        and not url.hostname.endswith((".localhost", ".local", ".test", ".invalid"))
        and not url.username
        and not url.password
        and not url.query
        and not url.fragment
        and url.path in {"", "/"}
    )
except ValueError:
    valid = False
if not valid:
    print("error: Set MARGARET_SERVICE_URL to the live HTTPS authentication/workspace origin before archiving. The marketing site is not a backend.", file=sys.stderr)
    sys.exit(1)
PY
