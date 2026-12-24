#!/usr/bin/env bash
# Sets up the key that signs your APK, so every new build installs as an update.
#   1. KEYSTORE_BASE64 + KEYSTORE_PASSWORD + KEY_ALIAS (+ KEY_PASSWORD) secrets: your own keystore.
#   2. SIGNING_PASSWORD secret only: a key is made on the first build, locked with that
#      password and saved in signing/release.jks.enc. Later builds unlock and reuse it.
#   3. No secrets: debug build only (you may have to uninstall the old version to update).
set -euo pipefail

REPO_DIR="${GITHUB_WORKSPACE:-$PWD}"
KS="${RUNNER_TEMP:-/tmp}/as2apk-release.jks"
ENC="$REPO_DIR/signing/release.jks.enc"
ENVF="${GITHUB_ENV:-/dev/null}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
OWNER="${GITHUB_REPOSITORY_OWNER:-me}"

export_secret() { echo "::add-mask::$2"; echo "$1=$2" >> "$ENVF"; }

if [ -n "${KEYSTORE_BASE64:-}" ]; then
  [ -n "${KEYSTORE_PASSWORD:-}" ] && [ -n "${KEY_ALIAS:-}" ] \
    || { echo "::error::KEYSTORE_BASE64 is set, so KEYSTORE_PASSWORD and KEY_ALIAS secrets are needed too."; exit 1; }
  printf '%s' "$KEYSTORE_BASE64" | base64 -d > "$KS"
  export_secret AS2APK_KS_PASS "$KEYSTORE_PASSWORD"
  export_secret AS2APK_KEY_PASS "${KEY_PASSWORD:-$KEYSTORE_PASSWORD}"
  echo "AS2APK_KEY_ALIAS=$KEY_ALIAS" >> "$ENVF"
  echo "AS2APK_KS=$KS" >> "$ENVF"
  echo "AS2APK_SIGNED=true" >> "$ENVF"
  echo "Signing with your keystore secret."
  exit 0
fi

if [ -n "${SIGNING_PASSWORD:-}" ]; then
  if [ "${#SIGNING_PASSWORD}" -lt 16 ]; then
    echo "::error::SIGNING_PASSWORD must be at least 16 characters. Use a long random one and save a copy."
    printf '### Build stopped\nSIGNING_PASSWORD is too short. Use at least 16 random characters.\n' >> "$SUMMARY"
    exit 1
  fi
  if [ -f "$ENC" ]; then
    openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -in "$ENC" -out "$KS" -pass env:SIGNING_PASSWORD 2>/dev/null \
      || { rm -f "$KS"; echo "::error::SIGNING_PASSWORD does not unlock signing/release.jks.enc. Use the same password as the first build."; exit 1; }
    echo "Unlocked your saved signing key."
  else
    keytool -genkeypair -noprompt -keystore "$KS" -storetype PKCS12 -alias release \
      -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=$OWNER" \
      -storepass:env SIGNING_PASSWORD -keypass:env SIGNING_PASSWORD >/dev/null 2>&1
    mkdir -p "$(dirname "$ENC")"
    openssl enc -aes-256-cbc -salt -pbkdf2 -iter 600000 -in "$KS" -out "$ENC" -pass env:SIGNING_PASSWORD
    echo "AS2APK_NEW_KEY=true" >> "$ENVF"
    echo "Made a new signing key. It will be saved, locked, in signing/release.jks.enc."
  fi
  export_secret AS2APK_KS_PASS "$SIGNING_PASSWORD"
  export_secret AS2APK_KEY_PASS "$SIGNING_PASSWORD"
  echo "AS2APK_KEY_ALIAS=release" >> "$ENVF"
  echo "AS2APK_KS=$KS" >> "$ENVF"
  echo "AS2APK_SIGNED=true" >> "$ENVF"
  exit 0
fi

echo "AS2APK_SIGNED=false" >> "$ENVF"
echo "No signing secret, so this will be a debug APK."
{ echo "> **Tip:** add a \`SIGNING_PASSWORD\` secret (16+ random characters) so new builds install over old ones without losing app data."; } >> "$SUMMARY"
