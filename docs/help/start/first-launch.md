---
title: Open it the first time
summary: NotchPress isn't notarized by Apple yet, so macOS blocks it the first time. Approve it once with Open Anyway in System Settings > Privacy & Security, and it opens normally from then on.
section: start
order: 2
since: 0.1.0
verified: 0.6.1
covers: [tools/release.sh, Sources/NotchPress/NotchPressApp.swift, Sources/NotchPress/Composer/WelcomeView.swift]
aliases: [gatekeeper, can't be opened, unidentified developer, open anyway, quarantine, xattr, not notarized, blocked]
related: [start/install, start/connect, help/troubleshooting]
---

# Open it the first time

NotchPress isn't notarized by Apple yet, so macOS blocks it the first time. Approve it once with Open Anyway in System Settings > Privacy & Security, and it opens normally from then on.

macOS says it can't check the app for malicious software. That's because notarization hasn't been set up for NotchPress yet (it's on the roadmap), not because anything is wrong with your download. If you want to be sure your copy is the real one, check its checksum first, as described in [Install NotchPress](install.md).

## Approve it in System Settings

1. Open NotchPress from your Applications folder. When the warning appears, click **Done**.
2. Open **System Settings** and go to **Privacy & Security**.
3. Scroll down to **Security**.
4. Click **Open Anyway** next to the message about NotchPress, and confirm.

## On macOS 14 Sonoma

On macOS 14 you can skip System Settings:

1. In Finder, open your Applications folder.
2. Control-click **NotchPress** and choose **Open**.
3. Click **Open** again in the dialog.

## Use Terminal instead

This removes the quarantine flag macOS puts on downloaded apps, which does the same thing as **Open Anyway**:

```bash
xattr -dr com.apple.quarantine /Applications/NotchPress.app
```

Then open NotchPress as usual.

## What you see next

NotchPress has no window and no Dock icon. It puts its logo in the menu bar, and the first time it runs, the notch opens with **Post from the notch** and a box for your site's address. [Connect your site](connect.md) walks you through it.

> **Note:** You only approve NotchPress once per copy. When you replace it with a newer release, macOS may ask again; approve it the same way.
