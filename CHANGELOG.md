# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/2.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.6.3] - 2026-12-19

### Added

- A **Cancel** button on the "Editing a published post" banner. It leaves the post exactly as it is on your site and clears it from the notch, so opening a published post from the list no longer commits you to editing it. Changes typed here are discarded with Undo. See [Drafts and where each post lives](docs/help/publishing/drafts.md#edit-a-published-post).

## [0.6.2] - 2026-12-18

### Added

- NotchPress Help: user docs in `docs/help`, one Markdown page per task, which the website publishes at https://notchpress.space.fast/docs/ for people and as plain Markdown and `llms.txt` for AI agents.
- `tools/docs-check`, run by `tools/release.sh`, stops a release while a Help page describes code that changed since the last release and hasn't been re-checked.

### Fixed

- A post started in the notch and then published in the block editor now leaves the notch when you close it. Before, learning the post was published counted as an edit, so the copy here looked newer than the site's and stayed in the composer and Drafts as "Published, edited".

## [0.6.1] - 2026-12-12

A safety fix: NotchPress checks your site before deleting anything, so a post you published elsewhere can't be trashed by mistake.

### Added

- Drafts shows where each post lives: "Only on this Mac", "Draft on site", "Published", "Scheduled", with a green dot on posts readers can see. The composer's header says the same.
- Live posts in Drafts and the recent posts list have a View button that opens the post on your site.
- Published posts in the recent posts list can be deleted too, after a confirmation.

### Fixed

- Deleting a draft could move a live post to the site's trash, when the draft had been published from the block editor since NotchPress last looked. NotchPress now asks the site before deleting anything that's on it. If the post is published, scheduled or private, it asks first: remove only the copy in NotchPress (the post stays up), move the post to the trash, or cancel. If the site can't be reached, nothing is deleted.
- Drafts published elsewhere no longer linger in the notch. Each time the notch opens or closes (at most every 30 seconds), NotchPress checks every post it has a copy of. Once a post is live and nothing typed here is newer than the site's version, the copy here clears. If that post is in the composer, it's marked and the next open starts a fresh post. Edits newer than the site's are kept.

## [0.6.0] - 2026-12-10

Link text as you write, trash drafts you don't need, and a notch that won't quietly edit a post you already published.

### Added

- Move a draft you don't want to the trash. Hover a draft in Drafts and click the trash button, use its right-click menu, or click the trash button at the top of the composer. A draft that's also on your site goes to the site's trash; one that's only on this Mac is deleted. Undo is offered for a few seconds, and nothing is removed until then. A post that's already published is never trashed: the button discards your unsent edits instead.
- Link text in a post. Select words and press Command-K, click the Link button that appears by the selection, or right-click and choose "Add Link…", then paste or type the address. Pasting a web address over selected text links it in one step. Links show in blue while you write and publish as regular links. Put the cursor in a link and press Command-K to change or remove it.

### Fixed

- Posts without a title in Drafts' "Recent on" list now show the start of their text instead of "Untitled".
- A post opened from the recent posts list no longer lingers in the composer. If the notch opens and finds a published post that has sat there untouched for more than 10 minutes, it starts a new post instead, so the next thing you type can't update that post by mistake. Edits you haven't sent are kept.
- While the composer holds a post that's already live, a banner says so ("Editing a published post"), with View and New post buttons.
- A post saved as a draft from the notch and then published on the site is now known as published the next time the post list loads.
- Opening a post from the list reads it fresh from the site, unless you have unsent edits to it, so an old copy can't overwrite changes made elsewhere.

### Changed

- The website, its blog, and the WordPress.com sign-in service moved out of this repo into [notchpress-site](https://github.com/dhanson-wp/notchpress-site). Nothing changes for the app: it still signs in through https://notchpress.space.fast.

## [0.5.0] - 2026-12-08

Sign in with WordPress.com in the downloaded app, and open Settings right from the notch.

### Added

- The downloaded app can sign in with WordPress.com. Before, only builds made with your own WordPress.com app keys could, so following blogs in the WordPress.com Reader works in the download now too.
- Settings opens from the notch: a gear button in the header, a "Settings…" item in the site menu, and Command-comma while the notch is open. Before, the only way in was the menu bar icon, which macOS hides behind the notch when the menu bar is crowded. Settings now reopens on the pane you last used.
- The NotchPress sign-in service (`services/auth`), a small web service that holds the WordPress.com app secret so downloaded copies of NotchPress can sign in to WordPress.com. After you approve the sign-in, your browser shows a "You can close this tab" page and hands you back to NotchPress.
- Releases read the sign-in service's public settings from `tools/wpcom-public.json`.

### Changed

- **Settings > Sites** shows which WordPress.com account you're signed in to, with its picture, and an "Add sites…" button that lists that account's sites without signing in again. "Sign in with WordPress.com…" only shows when you aren't signed in.
- The list of WordPress.com sites shows each site's icon, has a search box when there are more than a few sites, and dims the ones already connected.
- The Follow card now starts with new-post emails on, and remembers whichever you picked last.

### Fixed

- After you sign in with WordPress.com, the list of sites to post to scrolls, so accounts with many sites can reach all of them. Sites already connected with WordPress.com are marked and can't be added twice. A site connected with an application password can be ticked to switch it to the WordPress.com sign-in, keeping its drafts and settings.

## [0.4.0] - 2026-12-08

Follow a blog from the notch, in your WordPress.com Reader and on the fediverse.

### Added

- Follow a blog from the notch. Drop a blog's link on the new "Follow this blog" target, press the Follow button, or open a `notchpress://follow?url=...` link, and NotchPress finds the blog's fediverse account and its feed. One press follows it in your WordPress.com Reader, with new-post emails off unless you ask for them, and opens your own site's Follow screen with the account filled in so you can confirm the fediverse follow there.
- When a blog has more than one fediverse account (the blog itself and its authors), you pick which one to follow.
- The Follow button lights up when your clipboard or the browser tab in front holds a link.
- Settings has a Fediverse pane: the WordPress.com account your Reader follows use, and whether your site can follow on the fediverse.

### Known issues

- Following in the WordPress.com Reader needs a WordPress.com sign-in, which the 0.4.0 download couldn't do. Fixed in 0.5.0.

## [0.3.0] - 2026-12-07

NotchPress follows you to every display now, and Settings has room to grow.

### Added

- NotchPress shows on every display, not just the one with the notch. It opens on whichever display your pointer is on, by hover, click, drag, or shortcut. To keep it on one display, choose that in **Settings > Notch and displays**.
- On a display without a notch you pick how it shows: a small drawn notch at the top center, nothing at all (push the pointer against the top center to open it), from the menu bar icon only, or off.

### Changed

- Settings is a sidebar window now, with Sites, Writing, Capture, Fediverse, AI apps, Notch and displays, Shortcuts, and About. Your AI provider for the composer moved under **AI apps > Advanced**.
- The menu bar icon is the NotchPress logo.
- On a display without a notch, NotchPress now draws a small notch at the top center by default. It used to show nothing until you pushed the pointer against the top edge; choose "Hidden at the top edge" to keep that.

## [0.2.0] - 2026-12-07

Dropping things onto the notch works now, and you can save a draft to your site without giving up the Publish button.

### Added

- A Save draft button beside Publish and Schedule, also on Command-S. It saves the post to your site as a draft and leaves the send button alone, so you can come back to it in Drafts and publish or schedule it later. It's hidden for posts that are already published, scheduled, or private, since saving those as drafts would take them down.
- Quote posts have a second text box under the citation for anything you want to say after the quote, with media if you like. These posts reopen in NotchPress for editing instead of sending you to the block editor.
- Pick the format by where you drop. Drag something toward the notch and the drop zone shows a tile for each format your site supports, plus "This post" when you have a post in progress and "Library" while the media library is open.

### Changed

- A format you pick by hand stays picked. Adding text, links, or media no longer switches it, except that an image post becomes a gallery when you add a second image.
- A draft you reopen from your site opens with Publish selected. The send button says Update or Reschedule only for posts that are already live.

### Fixed

- Dropping files, links, or text onto the notch now lands. In 0.1.0 the composer opened under the drag and the drop was lost.
- You can drag from Finder or another app into a post that's already open. The post stays open during the drag, and the drop goes where you aim it instead of into the text field.
- Clicks and drags near the notch reach the windows underneath. Only the visible notch catches the pointer now.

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

[Unreleased]: https://github.com/dhanson-wp/notchpress/compare/v0.6.3...HEAD
[0.6.3]: https://github.com/dhanson-wp/notchpress/compare/v0.6.2...v0.6.3
[0.6.2]: https://github.com/dhanson-wp/notchpress/compare/v0.6.1...v0.6.2
[0.6.1]: https://github.com/dhanson-wp/notchpress/compare/v0.6.0...v0.6.1
[0.6.0]: https://github.com/dhanson-wp/notchpress/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/dhanson-wp/notchpress/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/dhanson-wp/notchpress/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/dhanson-wp/notchpress/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/dhanson-wp/notchpress/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/dhanson-wp/notchpress/releases/tag/v0.1.0
