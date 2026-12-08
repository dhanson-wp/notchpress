---
title: "NotchPress 0.5.0: follow blogs, and sign in with WordPress.com"
date: 2026-12-08
tag: Release
version: 0.5.0
summary: Follow a blog in your WordPress.com Reader and on the fediverse by dropping its link on the notch. And the download can now sign in with WordPress.com.
---
NotchPress started as a way to post. Versions 0.4.0 and 0.5.0 add the other half of blogging: following the people you read.

## Follow a blog from the notch

Drop a blog's link on the new **Follow this blog** target, press the Follow button, or open a `notchpress://follow?url=…` link. NotchPress finds the blog's fediverse account and its feed, and one press follows it in your WordPress.com Reader. It also opens your own site's Follow screen with the account filled in, so you can confirm the fediverse follow there.

- When a blog has more than one fediverse account, like the blog itself and each of its authors, you pick which one to follow.
- The Follow button lights up when your clipboard or the browser tab in front holds a link.
- New-post emails start on, and NotchPress remembers whichever you picked last.
- **Settings › Fediverse** shows which WordPress.com account your Reader follows use, and whether your site can follow on the fediverse.

## Sign in with WordPress.com

Following in the Reader needs a WordPress.com sign-in, and until now only builds made with your own WordPress.com app keys could do that. NotchPress is open source, so the copy you download can't carry an app secret.

Version 0.5.0 fixes that with a small sign-in service that lives right here on notchpress.space.fast. It holds the secret and does the one step that needs it, trading your sign-in code for a token. It keeps nothing, and the code is [in the repo](https://github.com/dhanson-wp/notchpress/tree/main/services/auth) like everything else. After you approve the sign-in, your browser shows a "You can close this tab" page and hands you back to NotchPress.

**Settings › Sites** now shows which WordPress.com account you're signed in to, with an **Add sites…** button that lists that account's sites without signing in again. Sites you connected with an application password can be switched to the WordPress.com sign-in, keeping their drafts and settings.

## Settings from the notch

Settings opens from the notch now: a gear in the header, a **Settings…** item in the site menu, and <kbd>⌘</kbd><kbd>,</kbd> while the notch is open. Before, the only way in was the menu bar icon, which macOS hides behind the notch when the menu bar is crowded.

> **Tip:** Reading a blog you like? With its tab in front, open the notch and press Follow. NotchPress picks the link up from the browser, so there's nothing to copy.

Download 0.5.0 from the [home page]({root}), or see everything that changed in the [changelog](https://github.com/dhanson-wp/notchpress/blob/main/CHANGELOG.md).
