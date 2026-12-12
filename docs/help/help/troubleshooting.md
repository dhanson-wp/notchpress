---
title: Troubleshooting
summary: Fixes for common problems such as macOS blocking the first launch, a site that won't connect, WordPress.com sign-in, a notch that doesn't show, a post stuck waiting to send, Keychain errors, and AI apps that say "Open NotchPress first". Plus where to report a bug.
section: help
order: 1
since: 0.1.0
verified: 0.6.1
covers: [Sources/NPAuth/AuthError.swift, Sources/NPAuth/ApplicationPasswordFlow.swift, Sources/NPWordPress/WordPressError.swift, Sources/NotchPress/Services/AppStore+Sites.swift, Sources/NotchPress/Services/AppStore+Publishing.swift, Sources/NotchPress/Settings/DisplaySettings.swift, Sources/NotchPress/Settings/AIAppsSettings.swift, Sources/NPAI/MCP/MCPToolHost.swift, Sources/NPAI/MCP/MCPStdioBridge.swift, Sources/NotchPress/NotchPressApp.swift]
aliases: [problem, error, not working, can't connect, help, bug, fix, support]
related: [start/first-launch, start/connect, ai/mcp]
---

# Troubleshooting

Fixes for common problems such as macOS blocking the first launch, a site that won't connect, WordPress.com sign-in, a notch that doesn't show, a post stuck waiting to send, Keychain errors, and AI apps that say "Open NotchPress first". Plus where to report a bug.

## macOS won't open NotchPress

NotchPress isn't notarized by Apple yet, so macOS blocks it the first time and says it can't check the app. Approve it once:

1. Click **Done** on the warning.
2. Open **System Settings > Privacy & Security** and scroll down to **Security**.
3. Click **Open Anyway** next to the NotchPress message, and confirm.

[Open it the first time](../start/first-launch.md) also covers macOS 14 and the Terminal command.

## Your site won't connect

NotchPress shows what went wrong under the address box, in the notch or in **Settings > Sites**.

| Message starts with | What to do |
|---|---|
| "That doesn't look like a web address." | Type the address like `example.com`. |
| "Couldn't reach" | Check the spelling and your internet connection. If the site is down, try later. |
| "That site doesn't look like WordPress." | Use the address where WordPress itself is installed, for example `example.com/blog`. |
| "This WordPress site has its REST API turned off or blocked" | A security plugin or firewall is blocking it. Ask whoever runs the site to allow it. |
| "Application Passwords need the site to use HTTPS." | Turn on HTTPS for the site, then connect with its `https://` address. |
| "Application Passwords are turned off on this site" | Usually a security plugin. Turn them back on, or ask whoever runs the site. |
| "NotchPress won't send your password to" | Use the site's `https://` address. |
| "That username or Application Password didn't work." | Connect again, or make a new Application Password under **Users > Profile** on your site. |
| "The site's server is dropping sign-in details" | Your host can fix this. It's usually an Apache or CGI setting for the Authorization header. |

If the approve screen in your browser didn't work, open the **Paste an application password instead** section in **Settings > Sites**. Make an Application Password on your site, then enter the address, your username, and the password, and click **Connect with this password**.

## WordPress.com sign-in doesn't finish

- **"Sign-in was cancelled. Nothing was changed; you can try again any time."** You backed out in the browser. Click **Sign in with WordPress.com…** in **Settings > Sites** to start again.
- **"That sign-in response didn't match the request NotchPress sent"** or **"The sign-in response was incomplete."** Start signing in again from NotchPress, not from an old browser tab.
- **The browser didn't bring you back.** The page that says you can close the tab has an **Open NotchPress** button. Click it.
- **"You're signed out of this site. Sign in again in Settings to keep posting."** In **Settings > Sites**, click **Add sites…** next to your account. If the saved sign-in stopped working, NotchPress sends you to WordPress.com to sign in again. For a site connected by address, connect it again by address; it updates the existing site.

Signing in with WordPress.com needs NotchPress 0.5.0 or later. If you built NotchPress yourself, it needs your own WordPress.com app details; the [GitHub README](https://github.com/dhanson-wp/notchpress#wordpresscom-sign-in) explains. You can always connect by site address instead.

## The notch doesn't open

- **Resting the pointer does nothing.** Check **Open when the pointer rests on the notch** in **Settings > Notch and displays**. Clicking the notch, or pressing Control-Option-N, works either way.
- **It doesn't show on another display.** In **Settings > Notch and displays**, set **Show NotchPress on** to **Every display**. Then check that display's style isn't **Off**.
- **There's no notch on this display.** Pick a style for it: **Small notch**, **Hidden at the top edge** (push the pointer against the top center), or **From the menu bar icon**.
- **The shortcut does nothing.** Check it, or pick a different one, in **Settings > Shortcuts** under **Open or close the notch**.
- **You can't find the menu bar icon.** On a crowded menu bar, macOS can hide it behind the notch. Press Control-Option-N and click the gear at the top right of the notch to open Settings.

## A post says "Waiting to send"

Your site couldn't be reached when you sent it. The post is saved on your Mac, and nothing is lost.

- In Drafts it shows "Waiting to send:" and the reason.
- NotchPress tries posts waiting in Drafts again when it starts and every two minutes after that.
- A post still open in the composer waits for you. Press Command-Return to send it again.

If the error says the site couldn't be reached and your internet works, check the site in a browser. If it says your account isn't allowed to do that, ask the site's admin for a role that can, such as Author or Editor.

## "NotchPress couldn't use the Keychain"

NotchPress keeps your site sign-ins and AI keys in your Mac's Keychain. If it shows "NotchPress couldn't use the Keychain (error" and a number, [report it](https://github.com/dhanson-wp/notchpress/issues) and include that number.

## An AI app says "Open NotchPress first"

The full message is "Open NotchPress first. It needs to be running for AI apps to draft posts."

1. Open NotchPress and leave it running. You don't need to restart the AI app.
2. If it still says so, check that **Let AI apps on this Mac draft into NotchPress** is on in **Settings > AI apps**.

If the app says "NotchPress rejected the connection.", quit and reopen NotchPress. [Connect an AI app](../ai/mcp.md) has more.

## Report a bug

Open an issue at [github.com/dhanson-wp/notchpress/issues](https://github.com/dhanson-wp/notchpress/issues). Include:

- Your NotchPress version, from **Settings > About**.
- Your macOS version and Mac model, and whether the display has a notch.
- Whether your site is self-hosted or on WordPress.com, and whether it has Jetpack.
- What you did, what you expected, and what happened, with the exact message.

> **Note:** Never paste a password, Application Password, token, or API key into an issue.
