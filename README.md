# AI Studio to APK

**Turn your Google AI Studio app into a real Android APK. From your phone. Free.**

Upload the ZIP that AI Studio gives you. A few minutes later, a signed APK is waiting on your Releases page (and on Telegram, if you want). No laptop, no USB cable, no Android Studio, no $25 Play account.

---

## Why this exists

Google AI Studio can build Android apps and web apps for you. But it gives you no APK to download. To get the app onto a phone, AI Studio wants a USB cable and a computer, or a Google Play developer account and an internal testing track. If you build everything on your phone, you are stuck.

This repo fixes that with one free GitHub Actions workflow.

## Get your APK in 3 steps (all in your phone's browser)

1. **Make your copy.** Tap **Use this template → Create a new repository**. Pick **Private** if your app's code should stay secret.
2. **Upload your app.** In AI Studio, download your project as a ZIP. In your new repo, open the **drop** folder, tap **Add file → Upload files**, pick the ZIP and tap **Commit changes**.
3. **Install it.** The build starts by itself. Open the **Actions** tab to watch it, then open **Releases** and tap the `.apk`.

That's it. Every new ZIP you upload makes a new build.

## What it can build

| You have | What happens |
|---|---|
| An AI Studio **Android app** (Kotlin + Jetpack Compose ZIP) | Built with Gradle, exactly as AI Studio wrote it |
| An AI Studio **web app** (React + Vite, ZIP or GitHub export) | Built, then wrapped in a native Android app with [Capacitor](https://capacitorjs.com) |
| A plain **HTML** app | Wrapped in a native Android app |

Web apps also get:
- **Camera, microphone and location permissions**, added when your app uses them (read from AI Studio's `metadata.json` and your code).
- **An app icon.** Put an `icon.png` (512×512) in the repo root, or get a clean letter icon made from your app's name.

## Updates that keep your data: add one secret

Without a signing key, each build is a debug APK, and you may have to uninstall the old version before installing the new one.

Fix it once:

1. In your repo, open **Settings → Secrets and variables → Actions → New repository secret**.
2. Name: `SIGNING_PASSWORD`. Value: a long random password (16+ characters). **Save a copy in your password manager.**

On the next build, a signing key is made for you, locked with that password and saved in `signing/release.jks.enc`. Every build after that is signed with the same key, so new versions install over old ones. You also get a signed `.aab` for the Play Store.

> Keep that password safe. If you lose it, you can't update your app on phones that already have it. If someone gets it **and** can read your repo, they can sign apps as you. Use a long random password, or keep the repo private.

Already have a keystore? Add `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS` and `KEY_PASSWORD` secrets instead, and those win.

## Gemini API key

If your app calls Gemini, add your key as a secret named `GEMINI_API_KEY`. The build passes it to your app the same way AI Studio does.

> **Any key inside an APK can be pulled out by anyone who has the APK.** Before you share your app, open your key's settings in Google Cloud, limit it to the Gemini API, and set a spending cap. For Android apps, Firebase AI Logic avoids putting the key in the app at all.

The build warns you if it finds a key written straight into your project files.

## Settings (optional)

Edit `config.env` right on GitHub:

| Setting | What it does |
|---|---|
| `APP_NAME` | Name under the icon |
| `APP_ID` | Package id, like `com.yourname.myapp`. Choose once and never change it |
| `VERSION_NAME` | Version shown in Settings → Apps |
| `VERSION_CODE_OFFSET` | Raise it if Play Console says a versionCode was already used |
| `GRADLE_VERSION` | Force a Gradle version for Android projects |

Every build gets a higher `versionCode` by itself, so updates always install.

## Get every APK on Telegram

Make a bot with [@BotFather](https://t.me/BotFather), send it any message, then add two secrets: `TELEGRAM_BOT_TOKEN` and `TELEGRAM_CHAT_ID`. Each build sends you the APK, or a link to the error if it failed.

In Termux, `bash scripts/telegram.sh` finds your chat id and saves both secrets for you.

## Other ways to send your app

- **Exported your web app to GitHub?** Copy this repo's `.github` folder and `config.env` into that repo. It builds the app that's already there.
- **A link to your ZIP?** Open **Actions → Build APK → Run workflow** and paste a direct download link.
- **Termux:** `bash scripts/send.sh ~/storage/downloads/my-app.zip` uploads the ZIP, waits for the build and saves the APK to your Downloads folder. `bash scripts/set-signing-password.sh` makes a strong `SIGNING_PASSWORD` for you.
- **A folder instead of a ZIP:** put the project files in a folder named `project`.

## How it works

1. Finds your newest ZIP (or the `project` folder) and unpacks it.
2. Works out whether it's an Android project or a web app.
3. Android: builds it with the right Gradle and Java versions. Web: runs `npm run build` and wraps the result with Capacitor.
4. Signs the APK (and AAB), checks the signature, and publishes a GitHub Release with SHA-256 checksums. Only the 10 newest builds are kept.

## FAQ

**Is it really free?** Public repos get GitHub Actions for free. Private repos get a monthly allowance of free minutes on GitHub's free plan, which covers a lot of builds.

**Can I put it on the Play Store?** Yes. With a signing key set up, each build also gives you a signed `.aab` to upload in Play Console.

**iPhone?** No, this makes Android apps only.

**My build failed.** Open the failed run in the **Actions** tab. For a missing file or secret, the summary at the top says what to fix. Otherwise, open the red step to read its log. If it's a bug here, open an issue and attach the log (remove any secrets).

**Is this made by Google?** No. This is an independent open source project. It is not affiliated with or endorsed by Google. "Google AI Studio" and "Android" are trademarks of Google LLC.

## Credits

Made by [Ishan Nayak](https://github.com/ISHANX007), who builds and ships Android apps from a phone. If you like this, see [Ship From Phone](https://github.com/ISHANX007/ship-from-phone) to build your own Android projects the same way.

If it saved you time, a ⭐ helps other people find it.

MIT License.
