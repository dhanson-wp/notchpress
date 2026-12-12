---
title: Post formats
summary: NotchPress has a composer for each WordPress post format (Status, Link, Image, Gallery, Video, Quote, Post, Aside, and Audio), and each one shows only the fields it needs. Only the formats your site supports appear, and you switch format with the row of icons at the top of the notch.
section: writing
order: 1
since: 0.1.0
verified: 0.6.1
covers: [Sources/NotchPress/Composer/FormatRail.swift, Sources/NotchPress/Composer/ComposerView.swift, Sources/NotchPress/Composer/MediaTray.swift, Sources/NotchPress/Store/AppStore.swift, Sources/NotchPress/Settings/WritingSettings.swift, Sources/NPContent/Capture.swift, Sources/NPContent/BlockSerializer.swift, Sources/NPCore/Site.swift]
aliases: [post format, status post, link post, gallery, quote post, aside, standard post, format picker]
related: [writing/formatting, writing/links, publishing/publish]
---

# Post formats

NotchPress has a composer for each WordPress post format (Status, Link, Image, Gallery, Video, Quote, Post, Aside, and Audio), and each one shows only the fields it needs. Only the formats your site supports appear, and you switch format with the row of icons at the top of the notch.

![The status composer in the notch, with the row of format icons at the top, the text, tags, and a Publish button](../images/status-composer.jpg)

## What each format gives you

| Format | What you fill in |
|---|---|
| **Status** | Text ("What's happening?"), with a character count. |
| **Link** | The address ("Paste or type a link"), a preview card NotchPress fetches for it, and optional text about why it's worth a click. |
| **Image** | An image, with alt text and a caption, and optional text. |
| **Gallery** | Several images, each with alt text and a caption, and optional text. You can start more than one gallery in a post. |
| **Video** | A video file and optional text. On sites with VideoPress, the video goes to VideoPress. |
| **Quote** | The quote, who said it or where it's from, and an optional box for your own words after the quote. |
| **Post** | A title and the text. This is WordPress's standard format, and the excerpt is in the publishing options. |
| **Aside** | Short text ("A quick aside…"), with a character count. |
| **Audio** | An audio file and optional text. |

Any format can hold media: once you attach something, the media tray shows. Click a thumbnail to write its alt text and caption.

![The link composer with a pasted address, a fetched preview card, and a line of text under it](../images/link-composer.jpg)

## Only your site's formats appear

When you connect a site, NotchPress asks it which post formats it supports and only shows those. **Post** is always there, because every WordPress site has it.

## Switch format

1. Open the notch.
2. Click a format icon in the row at the top. The selected one shows its name.

What you've written comes along. Leaving a link post puts the link into the text if the text was empty, and leaving a quote post keeps what you wrote after the quote.

A format you pick by hand stays picked. Adding text, links, or media won't change it, except that an **Image** post becomes a **Gallery** when you add a second image.

> **Tip:** When you drag something toward the notch, the drop zone shows a tile for each format. Drop on the one you want.

## Choose the format new posts start with

Open **Settings > Writing** and pick a format under **Start new posts as**. You can choose Status, Link, Post, Image, Quote, or Aside.
