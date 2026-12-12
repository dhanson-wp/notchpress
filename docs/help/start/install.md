---
title: Install NotchPress
summary: Download the .dmg from the latest GitHub release, open it, and drag NotchPress into your Applications folder. It needs macOS 14 or later and a WordPress site running 5.6 or later.
section: start
order: 1
since: 0.1.0
verified: 0.6.1
covers: [tools/release.sh, Sources/NPCore/DisplayPlacement.swift, Sources/NotchPress/Settings/DisplaySettings.swift]
aliases: [download, dmg, setup, system requirements, checksum, sha256, update, upgrade]
related: [start/first-launch, start/connect, start/agent-install]
---

# Install NotchPress

Download the .dmg from the latest GitHub release, open it, and drag NotchPress into your Applications folder. It needs macOS 14 or later and a WordPress site running 5.6 or later.

## Check what you need

| You need | Details |
|---|---|
| macOS | 14 Sonoma or later, on Apple silicon or Intel |
| A WordPress site | WordPress 5.6 or later, self-hosted or on WordPress.com |

NotchPress is free and open source (MIT license).

## Download and install

1. Go to the [latest release](https://github.com/dhanson-wp/notchpress/releases/latest) and download the `.dmg` file, for example `NotchPress-0.6.1.dmg`.
2. Open the `.dmg`.
3. Drag **NotchPress** onto the **Applications** folder in the same window.
4. Eject the disk image.
5. Open NotchPress from your Applications folder.

The first time you open it, macOS stops it because it isn't notarized by Apple yet. [Open it the first time](first-launch.md) shows how to get past that once.

NotchPress lives in your menu bar. It has no Dock icon.

## Check your download (optional)

Each release also has a file named like `NotchPress-0.6.1.sha256`. It lists the SHA-256 checksums of that release's `.dmg` and `.zip`.

1. Download the `.sha256` file into the same folder as the `.dmg`.
2. In Terminal, go to that folder and run `shasum -a 256 NotchPress-0.6.1.dmg` (use the version you downloaded).
3. Compare the result with the line for the `.dmg` in the `.sha256` file. They should match exactly.

If they don't match, delete the download and get it again.

## Use it on a Mac or display without a notch

NotchPress works on every Mac running macOS 14 or later, and on external displays. On a display without a notch it draws a small notch at the top center by default. You can change that per display in **Settings > Notch and displays**: **Small notch**, **Hidden at the top edge**, **From the menu bar icon**, or **Off**.

## Update to a newer version

There's no auto-update yet. To update:

1. Quit NotchPress from its menu bar icon (**Quit NotchPress**).
2. Download the newer `.dmg` from the [latest release](https://github.com/dhanson-wp/notchpress/releases/latest).
3. Drag NotchPress into Applications and choose to replace the old copy.

Your sites and drafts are kept in your user Library, not inside the app, so they stay put. The [changelog](https://github.com/dhanson-wp/notchpress/blob/main/CHANGELOG.md) says what's new in each version.

> **Tip:** If you'd rather build NotchPress yourself, the [GitHub README](https://github.com/dhanson-wp/notchpress#building-from-source) has the steps. It takes one command and needs Xcode 26 or later.
