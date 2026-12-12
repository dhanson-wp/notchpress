# Contributing

Thanks for looking. NotchPress is a Swift package with a script that wraps the binary in an app bundle, so every file is plain text and there's no Xcode project to keep in sync.

## Layout

| Target | What lives there |
|---|---|
| `NPCore` | Shared models: `Site`, `Draft`, `SiteCapabilities`. No networking, no UI. |
| `NPWordPress` | The REST client: discovery, posts, media, terms, Jetpack fields. |
| `NPAuth` | WordPress.com OAuth, Application Passwords, Keychain. |
| `NPContent` | Block markup in both directions, link previews, capture rules, the URL scheme. |
| `NPAI` | AI providers, composer actions, the MCP server. |
| `NotchPress` | The app: notch panel (`Shell/`), state (`Store/`), views (`Composer/`), wiring (`Services/`). |

The website at notchpress.space.fast, its blog, and the WordPress.com sign-in service downloaded builds use live in a separate repo, [notchpress-site](https://github.com/dhanson-wp/notchpress-site).

The library targets have no UI and are covered by tests with stubbed networking. Keep new logic there when you can.

## Build and test

```bash
./build.sh --debug --open
swift test --scratch-path ~/Library/Developer/NotchPress/build
```

To run the live checks against a real site (a local [Studio](https://developer.wordpress.com/studio/) site works well):

```bash
NP_E2E_SITE=http://localhost:8881 NP_E2E_USER=admin NP_E2E_PASS_FILE=/path/to/app-password.txt swift test --filter IntegrationTests --scratch-path ~/Library/Developer/NotchPress/build
```

They create a few drafts and one upload, then delete them.

## Looking at the UI without a site

```bash
~/Applications/NotchPress.app/Contents/MacOS/NotchPress --demo link --open
```

`--demo <format>` uses a made-up site and throwaway storage. Add `--demo-options` to open the publishing options.

The README images are drawn offscreen, so they never include anyone's desktop:

```bash
~/Applications/NotchPress.app/Contents/MacOS/NotchPress --snapshot "$PWD/docs/images"
```

## House rules

- **Motion comes from `Shell/Motion.swift`.** Don't write a one-off animation in a view. Springs for the notch shell, the shared ease-out curve inside it, exits faster than entrances, nothing scaled from zero, and Reduce Motion respected.
- **Only show what the site supports.** Every Jetpack, ActivityPub, or custom-field control is gated on `SiteCapabilities`.
- **Secrets go in the Keychain** through `CredentialStore`, never in `UserDefaults`, files, logs, or error messages.
- **Plain language** in everything a person reads. Sentence case. No jargon in error messages: say what happened and what to do.
- **No GPL code.** boring.notch and similar apps are design references only.

## Help pages

The user help at [notchpress.space.fast/docs](https://notchpress.space.fast/docs/) is written here, in [docs/help](docs/help), one Markdown file per task. The website builds it from the latest release tag, and it's also served as plain Markdown and in `llms.txt` for AI agents, so each page has to make sense on its own.

- **Change a feature, change its page** in the same pull request, and link the page from your CHANGELOG line (`https://notchpress.space.fast/docs/<section>/<page>/`).
- **Front matter:** `title`, `summary`, `section` (its folder), `order`, `since`, `verified` (the last version someone checked the page against), `covers` (the source files it describes), `aliases` (other words people search for), `related`.
- **Screenshots** go in `docs/help/images` as compressed JPGs, around 200 KB, with alt text that says what they show.
- **Check it:** `tools/docs-check` checks links, images and front matter. `tools/release.sh` runs `tools/docs-check <version>`, which also stops when a page's `covers` files changed since the last release and its `verified` wasn't bumped.

## Not here yet

The Share menu extension and Shortcuts actions need an Xcode project (app extensions and App Intents metadata). Notarized releases, auto-update, and a Homebrew cask come with that.

## Cutting a release

```bash
tools/release.sh 0.2.0
```

That builds a universal app from the last commit (not your working copy), stamps the version, and writes a `.dmg`, a `.zip`, and their SHA-256 checksums to `~/Library/Developer/NotchPress/dist`. It doesn't touch the copy in `~/Applications`, and it never includes WordPress.com app secrets.

Without a signing identity the app is ad hoc signed. To sign and notarize, set `SIGN_IDENTITY` to a Developer ID Application identity and `NOTARY_PROFILE` to a `notarytool` keychain profile; the header of [tools/release.sh](tools/release.sh) has the one-time setup. Credentials stay in your keychain, never in the repo.

Before you run it, move the notes under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md) to a dated version heading and make sure `CFBundleShortVersionString` in `Info.plist.in` matches. The changelog follows [Keep a Changelog](https://keepachangelog.com/en/2.0.0/), and that version's section becomes the GitHub release notes. Then tag the commit as `v0.2.0` and attach the three files to the release.
