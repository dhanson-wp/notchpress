---
title: A tour of the notch
summary: The open notch has a header strip (your site on the left; post status, Follow, Drafts, New post and Settings on the right), the format row, the writing area, and a bottom row with ways to add things and the Publish button. The menu bar icon has the same basics.
section: start
order: 5
since: 0.1.0
verified: 0.6.1
covers: [Sources/NotchPress/Composer/NotchHeader.swift, Sources/NotchPress/Composer/FormatRail.swift, Sources/NotchPress/Composer/ComposerView.swift, Sources/NotchPress/Composer/ComposerFooter.swift, Sources/NotchPress/Composer/DraftsView.swift, Sources/NotchPress/Settings/SettingsWindow.swift, Sources/NotchPress/NotchPressApp.swift]
aliases: [interface, layout, buttons, header, menu bar, settings, drafts, icons]
related: [start/first-post, publishing/drafts, writing/formats]
---

# A tour of the notch

The open notch has a header strip (your site on the left; post status, Follow, Drafts, New post and Settings on the right), the format row, the writing area, and a bottom row with ways to add things and the Publish button. The menu bar icon has the same basics.

## The header

The header sits level with the menu bar. The camera notch covers the middle, so everything is at the two ends.

| Part | Where | What it does |
|---|---|---|
| Site menu | Left | Shows the site you're posting to. Click it to switch sites, or choose **Add a site…** or **Settings…**. |
| Status | Right | Says where the post in the composer lives, such as "Only on this Mac", "Draft on site", "Published", "Scheduled", or "Waiting to send". ", edited" is added when you've changed a post that's on your site. |
| Follow | Right | Opens the Follow card, for following a blog. It lights up when your clipboard or browser tab holds a link. |
| Drafts | Right | Shows **Drafts and recent posts**. Click it again to go back to your post. |
| Trash | Right | Shows in the composer when the post can be trashed or its edits discarded. |
| New post | Right | Starts a fresh post. What you were writing stays in Drafts. |
| Settings (gear) | Right | Opens Settings. Command-comma does the same while the notch is open. |

![The open notch on Drafts, with the site address on the left and the Follow, Drafts, New post and Settings buttons on the right](../images/drafts-status.jpg)

## The format row

Under the header is a row of icons, one per post format your site supports. The selected one shows its name, such as **Status** or **Link**. A format you pick stays picked while you write. See [Post formats](../writing/formats.md).

## The composer

The writing area changes with the format: a **Post** gets a **Title**, a **Link** gets an address box and a preview, a **Quote** gets a box for who said it. Under your text is a row for categories, tags, and any other taxonomies your site has.

## The bottom row

From left to right:

- **Attach images, video, or audio** (paperclip)
- **Media library**
- **Things you copied recently** (when **Keep recent clipboard items in the notch** is on in **Settings > Capture**)
- **Grab the link from your browser's current tab**
- **AI actions** (only when you've set up an AI provider in **Settings > AI apps**)
- **Publishing options**: schedule, sticky, and options such as Jetpack Social when your site has them

On the right are **Save draft** and the send button (**Publish**, **Schedule**, **Update** and so on). The arrow next to it changes what it does.

## Drafts

**Drafts** lists posts **On this Mac**, anything **Scheduled**, and **Recent on** your site. Click one to open it. A green dot marks posts readers can see. See [Drafts and where each post lives](../publishing/drafts.md).

## Settings

Settings has a sidebar: **Sites**, **Writing**, **Capture**, **Fediverse**, **AI apps**, **Notch and displays**, **Shortcuts**, and **About**. It reopens on the pane you used last.

## The menu bar icon

The NotchPress logo in the menu bar has **Open NotchPress**, **New Post**, **Grab Current Browser Tab**, **New Post from Clipboard**, **Settings…**, and **Quit NotchPress**.

> **Note:** On a crowded menu bar, macOS can hide the icon behind the notch. Press Control-Option-N and use the gear instead.
