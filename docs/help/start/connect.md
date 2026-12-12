---
title: Connect your site
summary: Type your site's address in the notch and approve NotchPress on WordPress's own Application Passwords screen in your browser. On WordPress.com and Jetpack sites you can also sign in with WordPress.com from Settings > Sites.
section: start
order: 3
since: 0.1.0
verified: 0.6.1
covers: [Sources/NPAuth/ApplicationPasswordFlow.swift, Sources/NPAuth/WPComOAuth.swift, Sources/NPAuth/WPComAccount.swift, Sources/NPAuth/AuthError.swift, Sources/NPAuth/CredentialStore.swift, Sources/NotchPress/Services/AppStore+Sites.swift, Sources/NotchPress/Settings/SitesSettings.swift, Sources/NotchPress/Composer/WelcomeView.swift, Sources/NotchPress/Composer/NotchHeader.swift]
aliases: [add site, application password, sign in, wordpress.com, jetpack, self-hosted, login, switch site]
related: [start/first-post, start/tour, help/troubleshooting]
---

# Connect your site

Type your site's address in the notch and approve NotchPress on WordPress's own Application Passwords screen in your browser. On WordPress.com and Jetpack sites you can also sign in with WordPress.com from Settings > Sites.

You never type your WordPress password into NotchPress. Whatever it gets from your site or WordPress.com is kept in your Mac's Keychain, and never syncs through iCloud Keychain.

## Connect by site address

This works with any WordPress site, version 5.6 or later.

1. Open the notch. The first time, it shows **Post from the notch**. Later, use **Settings > Sites > Add a site by address**.
2. Type your site's address, like `yoursite.com`, and click **Connect**.
3. Your browser opens your site's own approve screen. Log in to your site if it asks.
4. Approve NotchPress. Your browser hands you back to NotchPress, which says "Connected to" and your site's address.

You can type the address the way you'd say it. A link to your `wp-admin` or login page works too.

## Sign in with WordPress.com

In NotchPress 0.5.0 or later you can sign in with your WordPress.com account. One sign-in covers every site on that account you can write posts on, including Jetpack sites, and it's also what lets you follow blogs in the WordPress.com Reader.

1. Open **Settings > Sites**. (The first time, the notch also has a **Sign in with WordPress.com** button.)
2. Click **Sign in with WordPress.com…** and sign in in your browser.
3. When the browser says you can close the tab, go back to NotchPress.
4. Tick the sites you want to post to, then click **Add 1 site** (the number follows how many you ticked).

Later, click **Add sites…** next to your account to add more without signing in again. A site you connected by address can be ticked to switch it to the WordPress.com sign-in. It keeps its drafts and settings.

## Which way to use

| Your site | How to connect |
|---|---|
| Self-hosted WordPress | By site address |
| Self-hosted with Jetpack | Either way |
| WordPress.com | **Sign in with WordPress.com**, or by address when Application Passwords are on |

## What a self-hosted site needs

- WordPress 5.6 or later.
- HTTPS. WordPress turns Application Passwords off on sites without it.
- Application Passwords turned on. Some security plugins turn them off.
- The REST API reachable. Some security plugins and firewalls block it.
- A user account on the site that can write posts.

If something's missing, NotchPress tells you what in the notch or in **Settings > Sites**. [Troubleshooting](../help/troubleshooting.md) lists the messages.

## Use several sites

Connect as many sites as you like. To switch, click the site's address at the top left of the notch and pick another. The same menu has **Add a site…** and **Settings…**.

**Settings > Sites** lists each site with how it's connected. Use **Refresh** after you change what your site supports (a new plugin, say), or **Remove** to disconnect it.
