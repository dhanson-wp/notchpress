# NotchPress

Draft and publish to any WordPress site from your MacBook notch.

NotchPress is a native macOS app (Swift and SwiftUI, macOS 14 or later). Rest the pointer on the notch or press a hotkey and a composer drops down. It reads what each site supports (post formats, taxonomies, custom fields, Jetpack Social, newsletter options) and only shows what applies. On a Mac without a notch it hangs from the top center of the screen.

> Status: early development. It posts to real sites, but expect rough edges.

![The status composer open in the notch](docs/demo-status.png)

## What it does

- **A composer per post format.** Status, link, image, gallery, video, quote, aside, audio, and standard posts, each with the fields that format needs.
- **Real block markup.** Posts are written as blocks, so they open cleanly in the block editor later.
- **Scheduling everywhere.** Publish now, schedule, save a draft on the site, or publish privately.
- **Jetpack Social and newsletter controls** on WordPress.com and Jetpack sites. A plain self-hosted site never sees them.
- **Capture from anywhere.** Drag links, images, video, or text onto the notch. Paste. Pull from a tray of recent clipboard items. Grab the current browser tab with a hotkey. Use the Services menu ("Quote in NotchPress").
- **Drafts stay safe.** Everything saves on your Mac first. A post that can't reach its site waits and retries.
- **Bring your own AI.** Use your own API key, a local model, or Apple's on-device model for title ideas, tags, alt text, and proofreading. Or connect Claude, ChatGPT, Cursor, and other MCP apps through the built-in MCP server. An AI app can draft freely, but publishing waits for your click unless you turn that off.
- **Screenshot hand-off.** Screenshot tools can pass a capture to the notch with a `notchpress://shot` link. See [docs/url-scheme.md](docs/url-scheme.md).

## Works with

- WordPress.com and Jetpack-connected sites (WordPress.com sign-in)
- Any WordPress 5.6+ site (Application Passwords, approved in your browser)

## Build it

You need Xcode 26 or later (Swift 6.2).

```bash
./build.sh --open
```

That builds a release copy, installs it to `~/Applications/NotchPress.app`, and opens it. Look for the icon in the menu bar, or rest the pointer on the notch.

```bash
swift test --scratch-path ~/Library/Developer/NotchPress/build
```

### WordPress.com sign-in

Connecting by site address works with no setup. WordPress.com sign-in needs a WordPress.com app, and the app's secret stays out of this repo. To use it in your own build, [register a free app](https://developer.wordpress.com/apps/) and put its values in `Secrets.local.json` (ignored by git) next to `build.sh`:

```json
{
  "WPCOM_CLIENT_ID": "12345",
  "WPCOM_CLIENT_SECRET": "…",
  "WPCOM_REDIRECT_URI": "http://127.0.0.1:52700/callback",
  "WPCOM_BROKER_URL": ""
}
```

[docs/wpcom-oauth.md](docs/wpcom-oauth.md) has the details, including how to keep the secret on a small sign-in service instead of in the app.

## Shortcuts

| Action | Default |
|---|---|
| Open or close the notch | Control-Option-N |
| Grab the current browser tab | Control-Option-L |
| Send the post | Command-Return |
| Close | Escape |

Change the first two in Settings.

## Docs

- [URL scheme](docs/url-scheme.md): `notchpress://` links for Raycast, Alfred, Shortcuts, and screenshot tools
- [MCP server](docs/mcp.md): connecting Claude, ChatGPT, Cursor, and others
- [WordPress API notes](docs/wordpress-api-notes.md): what NotchPress reads and writes, with sources
- [Contributing](CONTRIBUTING.md)

## Credits

- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) by Sindre Sorhus (MIT) for the rebindable hotkeys.
- The notch shape and panel approach learned from [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit) by Kai Azim (MIT) and [NotchDrop](https://github.com/Lakr233/NotchDrop) by Lakr Aream (MIT). No code from GPL notch apps is used.

## License

MIT. See [LICENSE](LICENSE).
