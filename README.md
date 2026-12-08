<h1 align="center">
  <br>
  <img src="docs/images/icon.png" alt="NotchPress" width="128">
  <br>
  NotchPress
  <br>
</h1>

<p align="center"><strong>Draft and publish to any WordPress site from your MacBook notch.</strong></p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white" alt="Swift 6.2">
  <img src="https://img.shields.io/badge/WordPress-5.6%2B-3858E9?logo=wordpress&logoColor=white" alt="WordPress 5.6 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-8FA2FF" alt="MIT license"></a>
</p>

I post to my blog a lot, and most of what I post is small: a link, a status, a photo. Opening a browser tab for each one is more friction than a two-line post deserves. So I built NotchPress. Rest your pointer on the notch, or press a hotkey, and a composer drops down. Write, hit Command-Return, and it's on your site.

It works with any WordPress site, and it only shows what your site supports.

<p align="center">
  <img src="docs/images/status.png" alt="The status composer open in the notch, with tags and a Publish button" width="820">
</p>

---

## What it does

- **A composer for every post format.** Status, link, image, gallery, video, quote, aside, audio, and standard posts each get the fields they need and nothing else.
- **Real blocks.** Posts are written as block markup, so they open cleanly in the block editor later.
- **Publish now, or later.** Schedule a post, save it as a draft on your site, or publish it privately.
- **Jetpack Social and newsletter controls**, on WordPress.com and Jetpack sites. A plain self-hosted site never sees them.
- **Capture from anywhere.** Drag links, images, video, or text onto the notch. Paste. Pick from your recent clipboard. Grab the current browser tab with a hotkey. Use "Quote in NotchPress" from the Services menu.
- **Your media library, in the notch.** Pick something you've already uploaded, or drop files in to upload them without making a post. Video goes to VideoPress where your site has it.
- **Your drafts are safe.** Everything saves on your Mac first. If your site can't be reached, the post waits and tries again.
- **Bring your own AI.** Use your own API key, a local model, or Apple's on-device model for title ideas, tags, alt text, and proofreading. Or connect Claude, ChatGPT, Cursor, and other MCP apps and let them draft for you. Nothing an AI writes gets published until you click.

<p align="center">
  <img src="docs/images/link.png" alt="The link composer with a fetched preview card" width="410">
  <img src="docs/images/publish-options.png" alt="Publishing options: schedule, sticky, and Jetpack Social" width="410">
</p>

<p align="center">
  <img src="docs/images/published.png" alt="The notch showing a Published confirmation" width="820">
</p>

## Installation

**System requirements:**

- macOS **14 Sonoma** or later. It also runs on Macs and displays without a notch: it draws a small notch at the top of the screen, waits out of sight at the top edge, or opens from the menu bar icon, your choice per display
- A WordPress site, version 5.6 or later

1. Download the `.dmg` from the [latest release](https://github.com/dhanson-wp/notchpress/releases/latest).
2. Open it and drag NotchPress into your Applications folder.
3. Open NotchPress from Applications.

### The first launch

NotchPress isn't notarized by Apple yet, so macOS stops it the first time and says it can't check the app. You only have to get past that once:

1. Try to open NotchPress, then click **Done** on the warning.
2. Open **System Settings**, go to **Privacy & Security**, and scroll down to **Security**.
3. Click **Open Anyway** next to the NotchPress message, and confirm.

On macOS 14 you can skip Settings: Control-click NotchPress in Applications, choose **Open**, and click **Open** again.

If you'd rather use Terminal, this does the same thing:

```bash
xattr -dr com.apple.quarantine /Applications/NotchPress.app
```

Every release comes with SHA-256 checksums so you can check your download, and the [changelog](CHANGELOG.md) says what's new. You can also [build it from source](#building-from-source); it takes one command.

The download connects to your site by its address, which works with any WordPress site, WordPress.com included. Signing in with a WordPress.com account is only in builds you make yourself for now; [here's why](#wordpresscom-sign-in).

## Usage

1. Launch NotchPress. It lives in your menu bar, with no Dock icon.
2. Rest your pointer on the notch, or press **Control-Option-N**.
3. Type your site's address and approve NotchPress in your browser. That's WordPress's own Application Passwords screen, so you never copy a password around.
4. Pick a format, write, and press **Command-Return**.

| Action | Shortcut |
|---|---|
| Open or close the notch | Control-Option-N |
| Grab the current browser tab | Control-Option-L |
| Send the post | Command-Return |
| Save a draft to your site | Command-S |
| Close | Escape |

You can change the first two in **Settings > Shortcuts**. **Settings > Notch and displays** picks which displays NotchPress shows on and how.

## Roadmap

- [x] Notch composer with hover, hotkey, and drag to open
- [x] Every post format
- [x] Categories, tags, and custom taxonomies
- [x] Scheduling, drafts, and private posts
- [x] Image, video, and audio uploads with alt text
- [x] VideoPress uploads on sites that have it
- [x] Media library: pick existing media, or upload without making a post
- [x] Several galleries in one post
- [x] Jetpack Social, newsletter, SEO, and ActivityPub options
- [x] Clipboard tray and grab current tab
- [x] Reopen and edit recent posts
- [x] Bring your own AI, plus a built-in MCP server
- [x] `notchpress://` links for Raycast, Alfred, and screenshot tools
- [x] A download: universal `.dmg` on GitHub releases
- [x] Every display: the notch opens on whichever display you're using
- [x] Follow a blog: in your WordPress.com Reader, and on the fediverse from your own site
- [ ] Notarized releases with auto-update
- [ ] Homebrew cask
- [ ] Share menu extension
- [ ] Shortcuts actions
- [ ] Custom post types

See [ROADMAP.md](ROADMAP.md) for more on what's done and what's next.

## Building from source

### Prerequisites

- **macOS 14 or later**
- **Xcode 26 or later** (Swift 6.2)

### Build and run

```bash
git clone https://github.com/dhanson-wp/notchpress.git
cd notchpress
./build.sh --open
```

That builds NotchPress, installs it to `~/Applications/NotchPress.app`, and opens it.

Run the tests with:

```bash
swift test --scratch-path ~/Library/Developer/NotchPress/build
```

### WordPress.com sign-in

Connecting by site address needs no setup. Signing in with a WordPress.com account does, because it requires an app secret that can't live in a public repo. To turn it on in your own build, [register a free WordPress.com app](https://developer.wordpress.com/apps/) and put its values in a `Secrets.local.json` file next to `build.sh` (git ignores it):

```json
{
  "WPCOM_CLIENT_ID": "12345",
  "WPCOM_CLIENT_SECRET": "your-secret",
  "WPCOM_REDIRECT_URI": "notchpress://oauth/callback",
  "WPCOM_BROKER_URL": ""
}
```

Downloaded copies sign in through the NotchPress sign-in service instead, which keeps the secret on a server. If you'd rather run your own, it lives with the NotchPress website in [notchpress-site](https://github.com/dhanson-wp/notchpress-site).

[docs/wpcom-oauth.md](docs/wpcom-oauth.md) has the details.

## Docs

- [URL scheme](docs/url-scheme.md): `notchpress://` links for launchers, Shortcuts, and screenshot tools
- [MCP server](docs/mcp.md): connecting Claude, ChatGPT, Cursor, and others
- [WordPress API notes](docs/wordpress-api-notes.md): what NotchPress reads and writes, with sources

## Contributing

Contributions are welcome! NotchPress is a plain Swift package, so there's no Xcode project to fight with. [CONTRIBUTING.md](CONTRIBUTING.md) covers the layout, the house rules, and how to see the UI without connecting a site.

Found a bug or have an idea? [Open an issue](https://github.com/dhanson-wp/notchpress/issues).

## Acknowledgments

NotchPress stands on good work by other people:

- **[KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts)** by Sindre Sorhus, for the hotkeys you can rebind.
- **[DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit)** by Kai Azim and **[NotchDrop](https://github.com/Lakr233/NotchDrop)** by Lakr Aream, which taught me how a notch panel should behave.
- **[Boring Notch](https://github.com/TheBoredTeam/boring.notch)**, for showing how good a notch app can feel. It's a design inspiration only; no GPL code is used here.
- **[Emil Kowalski](https://emilkowal.ski)**, whose writing on animation shaped how the notch moves.
- **[WordPress](https://wordpress.org)**, and everyone who keeps the open web publishable.

## License

MIT. See [LICENSE](LICENSE).

NotchPress is an independent project. It isn't affiliated with or endorsed by Automattic or the WordPress Foundation.
