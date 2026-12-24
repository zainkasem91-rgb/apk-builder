#!/usr/bin/env bash
# Finds your AI Studio project (ZIP link, newest ZIP in drop/, or the project/ folder),
# unpacks it, works out what kind of app it is and writes the build settings to $GITHUB_OUTPUT.
set -euo pipefail

REPO_DIR="${GITHUB_WORKSPACE:-$PWD}"
WORK="${RUNNER_TEMP:-/tmp}/ai-studio-to-apk"
OUT="${GITHUB_OUTPUT:-/dev/stdout}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
RUN="${GITHUB_RUN_NUMBER:-1}"
REPO_FULL="${GITHUB_REPOSITORY:-me/my-app}"

say()  { echo "$*"; }
fail() { echo "::error::$*"; printf '### Build stopped\n%s\n' "$*" >> "$SUMMARY"; exit 1; }

# Read KEY="value" from config.env without running it as code.
cfg() {
  local f="$REPO_DIR/config.env"
  [ -f "$f" ] || return 0
  sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\"\{0,1\}\([^\"#]*\)\"\{0,1\}.*$/\1/p" "$f" | tail -1 | sed 's/[[:space:]]*$//'
}

rm -rf "$WORK"; mkdir -p "$WORK/src"
SRC="$WORK/src"

# 1. Find the input --------------------------------------------------------------
INPUT=""
if [ -n "${ZIP_URL:-}" ]; then
  case "$ZIP_URL" in https://*) ;; *) fail "The ZIP link must start with https://";; esac
  say "Downloading ZIP from the link you gave"
  curl -fsSL --max-filesize 200000000 --retry 2 -o "$WORK/input.zip" "$ZIP_URL" \
    || fail "Could not download the ZIP from that link. It must be a direct download link."
  INPUT="$WORK/input.zip"
fi

if [ -z "$INPUT" ]; then
  newest=""; newest_t=0
  while IFS= read -r -d '' z; do
    t="$(git -C "$REPO_DIR" log -1 --format=%ct -- "$z" 2>/dev/null || true)"
    [ -n "$t" ] || t="$(stat -c %Y "$z")"
    if [ "$t" -ge "$newest_t" ]; then newest_t="$t"; newest="$z"; fi
  done < <(find "$REPO_DIR/drop" -maxdepth 1 -type f -iname '*.zip' -print0 2>/dev/null | sort -z)
  if [ -n "$newest" ]; then
    INPUT="$newest"
    say "Using ZIP: ${newest#"$REPO_DIR"/}"
  fi
fi

if [ -n "$INPUT" ]; then
  unzip -tq "$INPUT" >/dev/null 2>&1 || fail "That file is not a valid ZIP. Download the project again from AI Studio."
  unzip -q -o "$INPUT" -d "$SRC"
  rm -rf "$SRC/__MACOSX"; find "$SRC" -name .DS_Store -delete
elif [ -d "$REPO_DIR/project" ] && [ -n "$(find "$REPO_DIR/project" -mindepth 1 -maxdepth 1 ! -name '.gitkeep' ! -name 'README.md' -print -quit)" ]; then
  say "Using the project/ folder"
  cp -a "$REPO_DIR/project/." "$SRC/"
elif [ -f "$REPO_DIR/package.json" ] || [ -f "$REPO_DIR/settings.gradle.kts" ] || [ -f "$REPO_DIR/settings.gradle" ] || [ -f "$REPO_DIR/index.html" ]; then
  say "Using the app in the repo itself"
  tar -C "$REPO_DIR" --exclude=./.git --exclude=./.github --exclude=./drop --exclude=./signing --exclude=./out \
    --exclude=./node_modules -cf - . | tar -xf - -C "$SRC"
elif [ "${GITHUB_EVENT_NAME:-}" = push ]; then
  echo "::notice::Nothing to build yet. Upload your AI Studio ZIP into the drop folder."
  printf '### Nothing to build yet\nUpload your AI Studio ZIP into the **drop** folder and the build starts by itself.\n' >> "$SUMMARY"
  echo "kind=none" >> "$OUT"
  exit 0
else
  fail "No app found. Upload your AI Studio ZIP into the drop folder, or put the project files in a folder called project."
fi

# 2. Detect the kind of app ------------------------------------------------------
shallowest() { # print the shallowest match for a name pattern
  find "$SRC" -maxdepth 5 \( -name node_modules -o -name build -o -name .git \) -prune -o -type f \( "$@" \) -print \
    | awk -F/ '{ print NF "\t" $0 }' | sort -n | head -1 | cut -f2-
}
G="$(shallowest -name settings.gradle.kts -o -name settings.gradle)"
P="$(shallowest -name package.json)"
H="$(shallowest -name index.html)"
depth() { [ -n "$1" ] && awk -F/ '{print NF}' <<<"$1" || echo 999; }

KIND=""; ROOT=""
if [ -n "$G" ] && [ "$(depth "$G")" -le "$(depth "$P")" ]; then KIND=android; ROOT="$(dirname "$G")"
elif [ -n "$P" ]; then KIND=web; ROOT="$(dirname "$P")"
elif [ -n "$H" ]; then KIND=static; ROOT="$(dirname "$H")"
else fail "This ZIP has no Android project (settings.gradle) and no web app (package.json or index.html)."
fi
REL="${ROOT#"$SRC"}"; say "Detected: $KIND app in ${REL:-/}"

# 3. Warn about API keys left in the files (values are never printed) ---------------
LEAKS="$(grep -rIlE 'AIza[0-9A-Za-z_-]{35}' "$ROOT" --exclude-dir=node_modules --exclude-dir=.git 2>/dev/null | sed "s#^$ROOT/##" | head -5 || true)"
if [ -n "$LEAKS" ]; then
  echo "::warning::A Google API key is written inside your project files. If this repo is public, anyone can copy it."
  { echo "### ⚠️ API key found in your files"
    echo "These files contain a Google API key. If this repo is public, delete the key in AI Studio and make a new one, then save it as the GEMINI_API_KEY secret instead:"
    echo "$LEAKS" | sed 's/^/- /'
  } >> "$SUMMARY"
fi

# 4. Names and versions ------------------------------------------------------------
OWNER="${REPO_FULL%%/*}"; REPO="${REPO_FULL##*/}"
json_get() { python3 -I -c 'import json,sys
try: print(json.load(open(sys.argv[1])).get(sys.argv[2]) or "")
except Exception: print("")' "$1" "$2"; }

APP_NAME="$(cfg APP_NAME)"; APP_ID="$(cfg APP_ID)"; VERSION_NAME="$(cfg VERSION_NAME)"
OFFSET="$(cfg VERSION_CODE_OFFSET)"; [[ "$OFFSET" =~ ^[0-9]+$ ]] || OFFSET=0
VERSION_CODE=$(( RUN + OFFSET ))
GRADLE_VERSION="$(cfg GRADLE_VERSION)"
PERMS=""

if [ "$KIND" = android ]; then
  if [ -z "$APP_NAME" ]; then
    S="$(find "$ROOT" -path '*/src/main/res/values/strings.xml' -not -path '*/build/*' | head -1)"
    [ -n "$S" ] && APP_NAME="$(sed -n 's/.*name="app_name"[^>]*>\([^<]*\)<.*/\1/p' "$S" | head -1)"
  fi
  [ -n "$APP_NAME" ] || APP_NAME="$(sed -n 's/.*rootProject\.name *= *["'\'']\([^"'\'']*\).*/\1/p' "$G" | head -1)"
  if [ -z "$GRADLE_VERSION" ] && [ -f "$ROOT/gradle/wrapper/gradle-wrapper.properties" ]; then
    GRADLE_VERSION="$(sed -n 's/.*gradle-\([0-9][0-9.a-z-]*\)-\(bin\|all\)\.zip.*/\1/p' "$ROOT/gradle/wrapper/gradle-wrapper.properties" | head -1)"
  fi
  if [ -z "$GRADLE_VERSION" ]; then
    AGP="$( { grep -hoE '^[[:space:]]*(agp|androidGradlePlugin|android-gradle-plugin|androidGradle)[[:space:]]*=[[:space:]]*"[0-9.]+' "$ROOT"/gradle/libs.versions.toml 2>/dev/null;
              grep -rhoE 'com\.android\.(application|library)"\)?[[:space:]]+version[[:space:]]+"[0-9.]+|com\.android\.tools\.build:gradle:[0-9.]+' "$ROOT" --include='*.gradle*' 2>/dev/null; } \
            | grep -oE '[0-9]+\.[0-9.]+' | head -1 || true)"
    case "${AGP%%.*}" in
      ""|8) GRADLE_VERSION=8.14.3 ;;
      7)    GRADLE_VERSION=7.6.4 ;;
      *)    GRADLE_VERSION=current ;;
    esac
    say "Android Gradle Plugin ${AGP:-unknown}, using Gradle $GRADLE_VERSION"
  fi
else
  META="$ROOT/metadata.json"
  if [ -z "$APP_NAME" ] && [ -f "$META" ]; then APP_NAME="$(json_get "$META" name)"; fi
  if [ -z "$APP_NAME" ] && [ -f "$ROOT/package.json" ]; then
    APP_NAME="$(json_get "$ROOT/package.json" name | sed 's/^@[^/]*\///; s/[-_]/ /g')"
  fi
  # Camera, microphone and location, from AI Studio's metadata.json or from the code itself.
  if [ -f "$META" ]; then
    PERMS="$(python3 -I -c 'import json,sys
try: print(" ".join(json.load(open(sys.argv[1])).get("requestFramePermissions") or []))
except Exception: print("")' "$META")"
  fi
  if grep -rqE 'getUserMedia|mediaDevices' "$ROOT" --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' --include='*.html' --exclude-dir=node_modules 2>/dev/null; then
    if grep -rqE 'video[[:space:]]*:' "$ROOT" --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' --include='*.html' --exclude-dir=node_modules 2>/dev/null; then PERMS="$PERMS camera"; fi
    if grep -rqE 'audio[[:space:]]*:' "$ROOT" --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' --include='*.html' --exclude-dir=node_modules 2>/dev/null; then PERMS="$PERMS microphone"; fi
  fi
  if grep -rqE 'navigator\.geolocation' "$ROOT" --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' --include='*.html' --exclude-dir=node_modules 2>/dev/null; then
    PERMS="$PERMS geolocation"
  fi
  if [ -z "$APP_NAME" ] && [ -f "$ROOT/index.html" ]; then
    APP_NAME="$(tr -d '\n' < "$ROOT/index.html" | sed -n 's/.*<title>\([^<]*\)<\/title>.*/\1/p' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  fi
  PERMS="$(tr ' ' '\n' <<<"$PERMS" | sed '/^$/d' | sort -u | tr '\n' ' ' | sed 's/ $//')"
  if [ -z "$APP_ID" ]; then
    seg() { local s; s="$(tr 'A-Z' 'a-z' <<<"$1" | sed 's/[^a-z0-9]/_/g; s/__*/_/g; s/^_//; s/_$//')"
            [[ "$s" =~ ^[a-z] ]] || s="a$s"
            case "$s" in abstract|assert|boolean|break|byte|case|catch|char|class|const|continue|default|do|double|else|enum|extends|final|finally|float|for|goto|if|implements|import|instanceof|int|interface|long|native|new|package|private|protected|public|return|short|static|super|switch|synchronized|this|throw|throws|transient|try|void|volatile|while|true|false|null) s="${s}_app";; esac
            echo "$s"; }
    APP_ID="io.github.$(seg "$OWNER").$(seg "$REPO")"
  fi
  [ -n "$VERSION_NAME" ] || VERSION_NAME="1.0.$RUN"
fi
[ -n "$APP_NAME" ] || APP_NAME="$REPO"
APP_NAME="$(tr -d '\r\n' <<<"$APP_NAME" | cut -c1-50)"

if [ -n "$APP_ID" ] && ! [[ "$APP_ID" =~ ^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$ ]]; then
  fail "APP_ID in config.env must look like com.yourname.myapp (letters, numbers, dots)."
fi

JAVA_VERSION=21
case "$GRADLE_VERSION" in [1-7].*|8.[0-4]|8.[0-4].*) JAVA_VERSION=17 ;; esac

FILE_BASE="$(tr ' ' '-' <<<"$APP_NAME" | sed 's/[^A-Za-z0-9._-]//g; s/--*/-/g')"
[ -n "$FILE_BASE" ] || FILE_BASE=app

{
  echo "kind=$KIND"
  echo "root=$ROOT"
  echo "app_name=$APP_NAME"
  echo "app_id=$APP_ID"
  echo "version_code=$VERSION_CODE"
  echo "version_name=$VERSION_NAME"
  echo "gradle_version=${GRADLE_VERSION:-current}"
  echo "java_version=$JAVA_VERSION"
  echo "permissions=$PERMS"
  echo "file_base=$FILE_BASE"
} >> "$OUT"

{ echo "### $APP_NAME"
  echo "- Kind: **$KIND** app"
  if [ -n "$APP_ID" ]; then echo "- Package: \`$APP_ID\`"; fi
  echo "- versionCode: $VERSION_CODE${VERSION_NAME:+, versionName: $VERSION_NAME}"
  if [ -n "$PERMS" ]; then echo "- Permissions added: $PERMS"; fi
} >> "$SUMMARY"
