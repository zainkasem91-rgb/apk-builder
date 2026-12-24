#!/usr/bin/env bash
# Builds the Android project in $1 with Gradle, signs the result and copies it to ./out.
# Env: GRADLE_CMD (gradle or ./gradlew), FILE_BASE, VERSION_LABEL, AS2APK_* from signing.sh,
#      GEMINI_API_KEY (optional).
set -euo pipefail

PROJ="$1"
HERE="$(cd "$(dirname "$0")" && pwd)"
OUTDIR="${GITHUB_WORKSPACE:-$PWD}/out"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
GRADLE_CMD="${GRADLE_CMD:-gradle}"
LABEL="${VERSION_LABEL:-build}"
mkdir -p "$OUTDIR"

# --- FIX: Replace Aliyun Maven mirrors with official Google/Maven Central repos ---
for dir in "$PROJ" "$HERE"; do
  if [ -d "$dir" ]; then
    find "$dir" -type f \( -name '*.gradle' -o -name '*.gradle.kts' -o -name '*.properties' \) -exec sed -i \
      -e 's#https\?://maven\.aliyun\.com/repository/google#https://dl.google.com/dl/android/maven2#g' \
      -e 's#https\?://maven\.aliyun\.com/repository/public#https://repo1.maven.org/maven2#g' \
      -e 's#https\?://maven\.aliyun\.com/repository/central#https://repo1.maven.org/maven2#g' \
      -e 's#https\?://maven\.aliyun\.com/repository/gradle-plugin#https://plugins.gradle.org/m2#g' {} + 2>/dev/null || true
  fi
done

# local.properties: point at the runner's Android SDK and pass your Gemini key if you set one.
LP="$PROJ/local.properties"
touch "$LP"
sed -i '/^sdk\.dir=/d' "$LP"
echo "sdk.dir=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}" >> "$LP"
if [ -n "${GEMINI_API_KEY:-}" ]; then
  for k in GEMINI_API_KEY API_KEY geminiApiKey apiKey; do
    grep -q "^$k=" "$LP" && sed -i "/^$k=/d" "$LP"
    echo "$k=$GEMINI_API_KEY" >> "$LP"
  done
fi
[ -f "$PROJ/gradlew" ] && chmod +x "$PROJ/gradlew"

run_gradle() {
  ( cd "$PROJ" && $GRADLE_CMD --no-daemon --init-script "$HERE/version.init.gradle" \
      -Dorg.gradle.java.installations.fromEnv=JAVA_HOME_17_X64,JAVA_HOME_21_X64 "$@" )
}

pick_apk() { # $1 = debug|release
  find "$PROJ" -path "*/build/outputs/apk/$1/*.apk" -not -path '*androidTest*' -printf '%s\t%p\n' 2>/dev/null \
    | sort -t$'\t' -k1,1nr | awk -F'\t' '/universal/ {print $2; f=1; exit} {if (!first) first=$2} END {if (!f && first) print first}'
}

TYPE=debug
if [ "${AS2APK_SIGNED:-false}" = true ]; then
  if run_gradle assembleRelease bundleRelease; then
    TYPE=release
  else
    echo "::warning::The release build failed, so this build signs the debug version instead. Check the log above for the reason."
    echo "> Release build failed, so the APK is a signed **debug** build. See the log for why." >> "$SUMMARY"
  fi
fi
[ "$TYPE" = release ] || run_gradle assembleDebug

APK="$(pick_apk "$TYPE")"
[ -n "$APK" ] || { echo "::error::Gradle finished but no APK was found."; exit 1; }
FINAL="$OUTDIR/${FILE_BASE:-app}-${LABEL}.apk"

if [ "${AS2APK_SIGNED:-false}" = true ]; then
  BT="${ANDROID_HOME:-$ANDROID_SDK_ROOT}/build-tools/$(ls "${ANDROID_HOME:-$ANDROID_SDK_ROOT}/build-tools" | sort -V | tail -1)"
  "$BT/zipalign" -p -f 4 "$APK" "$OUTDIR/aligned.apk"
  "$BT/apksigner" sign --ks "$AS2APK_KS" --ks-pass env:AS2APK_KS_PASS \
    --ks-key-alias "$AS2APK_KEY_ALIAS" --key-pass env:AS2APK_KEY_PASS \
    --out "$FINAL" "$OUTDIR/aligned.apk"
  rm -f "$OUTDIR/aligned.apk" "$FINAL.idsig"
  "$BT/apksigner" verify "$FINAL"
  if [ "$TYPE" = release ]; then
    AAB="$(find "$PROJ" -path '*/build/outputs/bundle/release/*.aab' | head -1)"
    if [ -n "$AAB" ]; then
      cp "$AAB" "$OUTDIR/${FILE_BASE:-app}-${LABEL}.aab"
      jarsigner -sigalg SHA256withRSA -digestalg SHA-256 -keystore "$AS2APK_KS" \
        -storepass:env AS2APK_KS_PASS -keypass:env AS2APK_KEY_PASS \
        "$OUTDIR/${FILE_BASE:-app}-${LABEL}.aab" "$AS2APK_KEY_ALIAS" >/dev/null
    fi
  fi
else
  cp "$APK" "$FINAL"
fi

echo "APK_TYPE=$TYPE" >> "${GITHUB_ENV:-/dev/null}"
ls -la "$OUTDIR"
