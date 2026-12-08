---
title: Introducing NotchPress
date: 2026-12-06
tag: Release
version: 0.1.0
summary: The first version you can download. A WordPress composer drops down from your MacBook's notch, so a link, a status, or a photo takes seconds to post.
---
Most of what people post is short. A link worth sharing, a one-line thought, a photo from the afternoon. Opening a browser tab, signing in, and waiting for the editor to load is a lot of ceremony for that.

NotchPress is a Mac app that puts a WordPress composer in the notch at the top of your MacBook's screen. Rest your pointer on the notch, press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd>, or drag something onto it, and the composer drops down. Write, press <kbd>⌘</kbd><kbd>↩</kbd>, and it's on your site.

Version 0.1.0 is out today, free and open source under the MIT license.

![The status composer open in the notch, with tags and a Publish button]({root}assets/status.jpg)

## What's in 0.1.0

- **Any WordPress site.** Type your site's address and approve NotchPress in your browser. It uses WordPress's own Application Passwords screen, so you never copy a password around. WordPress 5.6 or later.
- **Every post format.** Status, link, image, gallery, video, quote, aside, audio and standard. Each one shows only the fields it needs, and only the formats your site supports appear.
- **Real blocks.** Posts are written as block markup, so they open cleanly in the block editor later.
- **Publish your way.** Publish now, schedule for later, save a draft on your site, or publish privately.
- **Your categories and tags,** custom taxonomies included, picked from what's already on your site or added as you write.
- **Media.** Upload images, video and audio with alt text, or pick from your media library without leaving the notch. Video goes to VideoPress on sites that have it.
- **Jetpack.** Social sharing, newsletter, SEO and ActivityPub options show up on sites that have them.
- **Capture from anywhere.** Paste, pick from your recent clipboard, grab the browser tab in front, or choose "Quote in NotchPress" from the Services menu in any app.
- **Drafts are safe.** Everything saves on your Mac first. If your site can't be reached, the post waits and tries again.
- **Bring your own AI** for title ideas, tags, alt text and proofreading, with your own API key, a local model, or Apple's on-device model. And a built-in MCP server lets Claude, ChatGPT, Cursor and other AI apps draft posts for you to review. Nothing an AI writes is published until you click.

## Installing it

Download the .dmg, open it, and drag NotchPress into Applications. NotchPress isn't notarized by Apple yet, so macOS stops it the first time you open it. Click **Done**, then go to **System Settings › Privacy & Security** and click **Open Anyway**. You only do that once. The [install steps]({root}#install) on the home page walk through it.

NotchPress runs on macOS 14 or later, on Apple silicon and Intel. On a Mac without a notch it hangs from the top of the screen.

> **Tip:** Press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>L</kbd> while you're reading something in your browser. NotchPress grabs the tab in front, fetches its title and preview card, and hands you a link post ready to publish.

The code is on [GitHub](https://github.com/dhanson-wp/notchpress). If something breaks, [open an issue](https://github.com/dhanson-wp/notchpress/issues).
