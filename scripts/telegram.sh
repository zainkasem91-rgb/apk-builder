#!/data/data/com.termux/files/usr/bin/bash
# Optional: get every new APK sent to you on Telegram.
# 1. Make a bot with @BotFather and copy its token.
# 2. Send your bot any message, then run this script.
set -euo pipefail

read -rsp "Bot token from @BotFather: " TOKEN; echo
CHAT_ID="$(curl -s "https://api.telegram.org/bot${TOKEN}/getUpdates" \
  | grep -o '"chat":{"id":-\{0,1\}[0-9]*' | head -1 | grep -o -- '-\{0,1\}[0-9]*$' || true)"
if [ -z "$CHAT_ID" ]; then
  echo "No chat found. Send your bot a message first, then run this again." >&2
  exit 1
fi
printf '%s' "$TOKEN"   | gh secret set TELEGRAM_BOT_TOKEN
printf '%s' "$CHAT_ID" | gh secret set TELEGRAM_CHAT_ID
echo "Done. Every build will send the APK (or the error) to chat $CHAT_ID."
