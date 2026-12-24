#!/data/data/com.termux/files/usr/bin/bash
# Termux shortcut: make a strong random SIGNING_PASSWORD and save it as a repo secret.
# Save the printed password somewhere safe. Without it you can't update your app later.
set -euo pipefail
PW="$(head -c 24 /dev/urandom | base64 | tr -d '/+=' | cut -c1-28)"
printf '%s' "$PW" | gh secret set SIGNING_PASSWORD
echo "SIGNING_PASSWORD saved. Copy it to your password manager now:"
echo "$PW"
