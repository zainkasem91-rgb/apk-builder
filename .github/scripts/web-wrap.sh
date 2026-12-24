#!/usr/bin/env bash
export NPM_CONFIG_LEGACY_PEER_DEPS=true
# Builds an AI Studio web app (React/Vite or plain HTML) and wraps it in a native
# Android shell with Capacitor. Prints nothing secret. Writes android_dir to $GITHUB_OUTPUT.
# Env: KIND (web|static), ROOT, APP_NAME, APP_ID, PERMISSIONS, GEMINI_API_KEY (optional), CAP_MAJOR.
set -euo pipefail

REPO_DIR="${GITHUB_WORKSPACE:-$PWD}"
WORK="${RUNNER_TEMP:-/tmp}/ai-studio-to-apk"
WRAP="$WORK/wrap"
OUT="${GITHUB_OUTPUT:-/dev/stdout}"
CAP="${CAP_MAJOR:-9}"

fail() { echo "::error::$*"; printf '### Build stopped\n%s\n' "$*" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"; exit 1; }

# 1. Build the web app ---------------------------------------------------------------
WEB=""
if [ "$KIND" = web ]; then
  cd "$ROOT"
  if [ -n "${GEMINI_API_KEY:-}" ]; then
    # AI Studio apps read the key at build time (vite.config.ts loads GEMINI_API_KEY).
    printf 'GEMINI_API_KEY=%s\nAPI_KEY=%s\nVITE_GEMINI_API_KEY=%s\n' \
      "$GEMINI_API_KEY" "$GEMINI_API_KEY" "$GEMINI_API_KEY" > .env.local
  fi
  if [ -f package-lock.json ]; then npm ci --no-audit --no-fund || npm install --no-audit --no-fund
  else npm install --no-audit --no-fund; fi
  if node -e 'process.exit(require("./package.json").scripts?.build ? 0 : 1)'; then
    npm run build
  else
    fail "package.json has no build script. AI Studio apps normally have one (vite build)."
  fi
  for d in dist build out www public_html; do
    if [ -f "$ROOT/$d/index.html" ]; then WEB="$ROOT/$d"; break; fi
  done
  [ -n "$WEB" ] || fail "The web build finished but no index.html was found in dist/ or build/."
  rm -f "$ROOT/.env.local"
else
  WEB="$ROOT"
fi
# Absolute asset paths like /assets/x.js work, because Capacitor serves the app from the site root.

# 2. Wrap it with Capacitor ----------------------------------------------------------
rm -rf "$WRAP"; mkdir -p "$WRAP/www"
( cd "$WEB" && tar --exclude=node_modules --exclude=.git --exclude='.env*' -cf - . ) | tar -xf - -C "$WRAP/www"
cd "$WRAP"
cat > package.json <<'JSON'
{ "name": "as2apk-wrapper", "private": true, "version": "1.0.0" }
JSON
npm install --no-audit --no-fund "@capacitor/cli@$CAP" "@capacitor/core@$CAP" "@capacitor/android@$CAP"
npx cap init "$APP_NAME" "$APP_ID" --web-dir www
npx cap add android
npx cap sync android

RES="$WRAP/android/app/src/main/res"
MANIFEST="$WRAP/android/app/src/main/AndroidManifest.xml"

# 3. Permissions the app asked for (camera, microphone, location) ---------------------
add_perm() { grep -q "android.permission.$1\"" "$MANIFEST" || sed -i "s#<uses-permission android:name=\"android.permission.INTERNET\" />#&\n    <uses-permission android:name=\"android.permission.$1\" />#" "$MANIFEST"; }
for p in ${PERMISSIONS:-}; do
  case "$p" in
    camera)      add_perm CAMERA ;;
    microphone)  add_perm RECORD_AUDIO; add_perm MODIFY_AUDIO_SETTINGS ;;
    geolocation) add_perm ACCESS_COARSE_LOCATION; add_perm ACCESS_FINE_LOCATION ;;
  esac
done

# 4. App icon and splash: your icon.png, or a letter icon made from the app name -------
IM=""; command -v magick >/dev/null && IM=magick; [ -z "$IM" ] && command -v convert >/dev/null && IM=convert
if [ -n "$IM" ]; then
  ICON="$REPO_DIR/icon.png"
  if [ ! -f "$ICON" ]; then
    ICON="$WORK/letter-icon.png"
    LETTER="$(printf '%s' "$APP_NAME" | grep -oE '[[:alnum:]]' | head -1 | tr '[:lower:]' '[:upper:]')"
    COLORS=('#4F46E5' '#0EA5E9' '#10B981' '#F59E0B' '#EF4444' '#8B5CF6' '#EC4899' '#14B8A6')
    N=$(( $(printf '%s' "$APP_NAME" | cksum | cut -d' ' -f1) % ${#COLORS[@]} ))
    $IM -size 512x512 "xc:${COLORS[$N]}" -gravity center -fill white -pointsize 300 \
      -annotate +0+10 "${LETTER:-A}" "$ICON" 2>/dev/null || ICON=""
  fi
  if [ -n "$ICON" ]; then
    for pair in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
      d="$RES/mipmap-${pair%%:*}"; s="${pair##*:}"
      for f in ic_launcher ic_launcher_round ic_launcher_foreground; do
        $IM "$ICON" -resize "${s}x${s}!" -depth 8 "$d/$f.png" 2>/dev/null || true
      done
    done
    rm -rf "$RES/mipmap-anydpi-v26"   # use the plain icon instead of Capacitor's adaptive one
    while IFS= read -r sp; do
      size="$($IM identify -format '%wx%h' "$sp" 2>/dev/null || identify -format '%wx%h' "$sp")"
      w="${size%x*}"; h="${size#*x}"; m=$(( (w < h ? w : h) / 3 ))
      $IM -size "$size" xc:white \( "$ICON" -resize "${m}x${m}" \) -gravity center -composite -depth 8 "$sp" 2>/dev/null || true
    done < <(find "$RES" -name 'splash.png')
  fi
else
  echo "::notice::ImageMagick not found, keeping the default icon."
fi

echo "android_dir=$WRAP/android" >> "$OUT"
