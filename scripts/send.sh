#!/data/data/com.termux/files/usr/bin/bash
# Termux shortcut: send an AI Studio ZIP to this repo, wait for the build, save the APK.
# Usage: bash scripts/send.sh ~/storage/downloads/my-app.zip
set -euo pipefail

ZIP="${1:-}"
if [ -z "$ZIP" ]; then
  ZIP="$(ls -t "$HOME"/storage/downloads/*.zip 2>/dev/null | head -1 || true)"
  [ -n "$ZIP" ] || { echo "Usage: bash scripts/send.sh path/to/app.zip" >&2; exit 1; }
  echo "Using your newest download: $ZIP"
fi
[ -f "$ZIP" ] || { echo "File not found: $ZIP" >&2; exit 1; }

cd "$(git rev-parse --show-toplevel)"
git pull --quiet --rebase
git rm -q --ignore-unmatch drop/*.zip
cp "$ZIP" drop/
git add drop/
git commit -qm "New app ZIP: $(basename "$ZIP")"
git push -q
HEAD_SHA="$(git rev-parse HEAD)"

echo "Waiting for the build to start..."
RUN_ID=""
for _ in $(seq 1 30); do
  RUN_ID="$(gh run list --commit "$HEAD_SHA" --workflow build.yml --limit 1 --json databaseId -q '.[0].databaseId' 2>/dev/null || true)"
  [ -n "$RUN_ID" ] && [ "$RUN_ID" != "null" ] && break
  sleep 4
done
[ -n "$RUN_ID" ] && [ "$RUN_ID" != "null" ] || { echo "Build not found. Check the Actions tab on GitHub." >&2; exit 1; }

gh run watch "$RUN_ID" --exit-status
DEST="$HOME/storage/downloads/ai-studio-to-apk"
[ -d "$HOME/storage/downloads" ] || DEST="$HOME/ai-studio-to-apk"
mkdir -p "$DEST"
gh run download "$RUN_ID" -n apk -D "$DEST/run-$RUN_ID"
echo "APK saved in: $DEST/run-$RUN_ID"
ls -1 "$DEST/run-$RUN_ID"
