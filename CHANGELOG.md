# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/2.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2026-12-06

The first version you can download: a WordPress composer that drops down from your MacBook notch, so a link, a status, or a photo takes seconds to post. It isn't notarized by Apple yet, so macOS asks you to approve it once on first launch; the [install steps](https://github.com/dhanson-wp/notchpress/blob/v0.1.0/README.md#installation) walk you through it.

### Added

- A download. `NotchPress-0.1.0.dmg` runs on macOS 14 or later, on Apple silicon and Intel, and on Macs without a notch, where it hangs from the top of the screen.
- A composer in the notch. Rest your pointer on the notch, press Control-Option-N, or drag something onto it, then write and press Command-Return to publish.
- Connect any WordPress site, version 5.6 or later, by typing its address and approving NotchPress in your browser. That uses WordPress's own Application Passwords screen, so you never copy a password around.
- Every post format: status, link, image, gallery, video, quote, aside, audio, and standard. Each one shows the fields it needs and nothing else, and only the formats your site supports appear.
- Posts are written as real block markup, so they open cleanly in the block editor later.
- Publish now, schedule for later, save a draft on your site, or publish privately. You can also make a post sticky.
- Categories, tags, and custom taxonomies, picked from what's already on your site or added as you write.
- Image, video, and audio uploads with alt text. Video goes to VideoPress on sites that have it.
- Your media library in the notch. Pick something you've already uploaded, or drop files in to upload them without making a post. One post can hold several galleries.
- Jetpack Social, newsletter, SEO, and ActivityPub options on sites that have them. If you leave the SEO title or description blank, Jetpack AI can fill them in when you publish.
- Capture from anywhere: paste, pick from your recent clipboard, grab the current browser tab with Control-Option-L, or choose "Quote in NotchPress" from the Services menu.
- Drafts save on your Mac first. If your site can't be reached, the post waits and tries again.
- Reopen a recent post from the notch and edit it.
- Bring your own AI for title ideas, tags, alt text, and proofreading, with your own API key, a local model, or Apple's on-device model. Nothing an AI writes is published until you click.
- A built-in MCP server, so Claude, ChatGPT, Cursor, and other MCP apps can draft posts for you to review.
- `notchpress://` links for Raycast, Alfred, Shortcuts, and screenshot tools.

[Unreleased]: https://github.com/dhanson-wp/notchpress/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/dhanson-wp/notchpress/releases/tag/v0.1.0
