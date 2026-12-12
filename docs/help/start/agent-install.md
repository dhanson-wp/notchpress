---
title: Let your AI agent install it
summary: Paste one prompt into an AI agent that can run commands on your Mac, such as Claude Code, Codex, Cursor or Gemini CLI. It checks your macOS version, downloads the latest release, verifies the checksum, installs NotchPress, asks before removing the quarantine flag, and helps you connect your site without ever asking for your password.
section: start
order: 6
since: 0.1.0
verified: 0.6.1
covers: [tools/release.sh, Sources/NPAuth/ApplicationPasswordFlow.swift]
aliases: [claude code, codex, cursor, gemini cli, agent, automatic install, prompt, terminal]
related: [start/install, start/first-launch, ai/mcp]
---

# Let your AI agent install it

Paste one prompt into an AI agent that can run commands on your Mac, such as Claude Code, Codex, Cursor or Gemini CLI. It checks your macOS version, downloads the latest release, verifies the checksum, installs NotchPress, asks before removing the quarantine flag, and helps you connect your site without ever asking for your password.

This works in any agent that can run commands on your Mac. The same prompt is on the NotchPress home page.

## The prompt

Copy all of this and paste it into your agent:

```text
Install NotchPress on my Mac for me. It's a free, open source app for posting to WordPress from the MacBook notch: https://github.com/dhanson-wp/notchpress

1. Check that this Mac runs macOS 14 or later.
2. Find the newest release at https://api.github.com/repos/dhanson-wp/notchpress/releases/latest. Download its .dmg and its .sha256 file, and check that the checksum matches before going on.
3. Mount the .dmg, copy NotchPress.app into /Applications, then unmount it.
4. NotchPress isn't notarized by Apple yet. Ask me first, then run:
   xattr -dr com.apple.quarantine /Applications/NotchPress.app
5. Open NotchPress and help me connect my WordPress site. I type the site's address in NotchPress and approve it in my browser. Never ask me for my WordPress password.

Tell me what you did after each step, and stop if anything looks wrong.
```

## What each step does

1. **Checks your macOS version.** NotchPress needs macOS 14 or later, so there's no point going on without it.
2. **Downloads the release and checks it.** The agent asks GitHub for the newest release and downloads two files: the `.dmg` and a file named like `NotchPress-0.6.1.sha256`, which lists the SHA-256 checksums of the release's `.dmg` and `.zip`. It works out the checksum of the `.dmg` it downloaded and compares it with the one in that file. If they differ, the download is damaged or isn't the real one, and the agent stops.
3. **Installs the app.** It opens the disk image, copies NotchPress into your Applications folder, and closes the disk image. That's the same as dragging it there yourself.
4. **Asks before removing the quarantine flag.** macOS marks downloaded apps, and blocks NotchPress because it isn't notarized by Apple yet. This command removes that mark from NotchPress only. It's the same as clicking **Open Anyway** in **System Settings > Privacy & Security**. The agent asks you first, so you decide.
5. **Helps you connect your site.** You type your site's address in NotchPress and approve it on your site's own screen in your browser. Your password stays between you and your site.

## Why it's safe

- It only downloads from NotchPress's own GitHub releases, and checks the checksum before installing.
- It asks before the one step that changes a macOS safety setting, and that change applies to NotchPress alone.
- It never needs your WordPress password. NotchPress doesn't either: it uses WordPress's Application Passwords, approved in your browser.
- It reports after every step and stops if anything looks wrong, so you can follow along.

Prefer to do it by hand? See [Install NotchPress](install.md) and [Open it the first time](first-launch.md).

> **Tip:** Once NotchPress is installed, AI apps that speak MCP, such as Claude Code, Codex and Cursor, can draft posts into it. See [Connect an AI app](../ai/mcp.md).
