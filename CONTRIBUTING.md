# Contributing to AI Studio to APK

Thanks for helping! Bug reports, docs fixes and code are all welcome.

If you made your own repo from this template, you can delete this file.

## Ground rules

- **Browser only for users.** Users must be able to get an APK with nothing but a phone browser.
- **Never commit secrets.** `SIGNING_PASSWORD`, keystores and API keys go in GitHub secrets only.
- **Don't break existing ZIPs.** Android (Kotlin + Compose), web (React + Vite) and plain HTML projects must all keep building.

## Testing a change

1. Make your own repo from this template.
2. Upload a real AI Studio ZIP to the `drop` folder and check that the APK in Releases installs.
3. If you changed signing, test one build with `SIGNING_PASSWORD` and one without.

## Reporting a broken ZIP

Open a bug report with the failing step from the Actions tab. Please don't attach a ZIP with private code or keys in it.

## Pull requests

1. Fork and create a branch.
2. Describe what changed and which kind of ZIP you tested with.
3. Keep one change per pull request.

By contributing you agree that your work is released under the MIT license.
