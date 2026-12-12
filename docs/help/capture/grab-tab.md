---
title: Grab the current browser tab
summary: Press Control-Option-L and NotchPress reads the page in your browser's current tab and starts a link post with its address and title. It works with Safari, Chrome, and most Chromium browsers, and macOS asks once per browser for permission.
section: capture
order: 1
since: 0.1.0
verified: 0.6.1
covers: [Sources/NotchPress/Capture/BrowserTab.swift, Sources/NotchPress/Services/AppStore+Capture.swift, Sources/NotchPress/Settings/ShortcutsSettings.swift, Sources/NotchPress/NotchPressApp.swift, Sources/NotchPress/Composer/ComposerFooter.swift]
aliases: [control-option-l, browser tab, share link, safari, chrome, automation permission, hotkey]
related: [writing/formats, writing/links, help/troubleshooting]
---

# Grab the current browser tab

Press Control-Option-L and NotchPress reads the page in your browser's current tab and starts a link post with its address and title. It works with Safari, Chrome, and most Chromium browsers, and macOS asks once per browser for permission.

## Grab a tab

1. In your browser, go to the page you want to share.
2. Press Control-Option-L.
3. The notch opens with a link post: the page's address in the link field and a preview card with its title. Add your own words if you like.
4. Press Command-Return to publish.

You can also click the grab-tab button (a link with a plus) at the bottom of the composer, or choose **Grab Current Browser Tab** from the NotchPress menu bar icon.

## What it adds

If the composer is empty, NotchPress starts a link post with the page's address and title, then fetches the page's preview.

If you're already writing something, the link is added to that post instead. A link post that doesn't have a link yet gets it in its link field. Any other post gets the address as a new paragraph at the end of the text.

If the notch is closed and the post in it is a link post that already has a link, the grab starts a new link post. The old one stays in Drafts.

## Supported browsers

| Works | Doesn't work |
|---|---|
| Safari, Safari Technology Preview, Orion, Google Chrome, Chrome Canary, Chromium, Arc, Dia, Brave, Microsoft Edge, Vivaldi, Opera | Firefox, Zen |

NotchPress uses the browser in front. If that isn't a browser, it uses the one you used last, then any other one that's open. Firefox and Zen don't let other apps read their tabs, so drag the link onto the notch instead.

## Allow NotchPress to read your tabs

The first time you grab a tab from a browser, macOS asks whether NotchPress may control that browser. Allow it. macOS asks once for each browser.

If you said no, NotchPress shows a message telling you where to turn it on. To turn it back on:

1. Open **System Settings > Privacy & Security > Automation**.
2. Find NotchPress and turn on the browser you use.

## Change the shortcut

Open **Settings > Shortcuts** and click the field next to **Grab the current browser tab**, then press the keys you want.
