---
title: Publish, schedule or save a draft
summary: Press Command-Return to send a post, and use the arrow on the send button to choose whether it publishes now, schedules, saves as a draft on your site, or publishes privately. Command-S saves a draft to your site without changing that choice, and the publishing options hold scheduling, sticky posts, and Jetpack Social and newsletter settings where your site has them.
section: publishing
order: 1
since: 0.1.0
verified: 0.6.1
covers: [Sources/NotchPress/Composer/ComposerFooter.swift, Sources/NotchPress/Composer/OptionsPanel.swift, Sources/NotchPress/Services/AppStore+Publishing.swift, Sources/NPCore/Draft.swift]
aliases: [publish, schedule, save draft, command-return, command-s, private post, sticky, jetpack social, newsletter]
related: [publishing/drafts, publishing/delete, writing/formats]
---

# Publish, schedule or save a draft

Press Command-Return to send a post, and use the arrow on the send button to choose whether it publishes now, schedules, saves as a draft on your site, or publishes privately. Command-S saves a draft to your site without changing that choice, and the publishing options hold scheduling, sticky posts, and Jetpack Social and newsletter settings where your site has them.

## Publish now

1. Write your post.
2. Press Command-Return, or click **Publish**.

The notch closes, and a moment later it shows **Published** with your site's address. The post is on your site.

![The notch showing a Published confirmation with the site's address](../images/published.jpg)

## Choose what the send button does

Click the arrow on the right of the send button and pick one:

| Choice | The button says | What happens |
|---|---|---|
| **Publish now** | **Publish** | The post goes live. |
| **Schedule…** | **Schedule** | The post goes out at the time you pick. |
| **Save as a draft on the site** | **Save draft** | The post is saved on your site as a draft. |
| **Publish privately** | **Publish privately** | The post is published as a private post on your site. |

When you edit a post that's already live, the button says **Update**, or **Reschedule** for a scheduled post.

## Save a draft to your site

Click **Save draft** next to the send button, or press Command-S. The post is saved on your site as a draft, and the send button keeps its choice, so you can come back later from Drafts and publish or schedule it.

**Save draft** is hidden for posts that are already published, scheduled, or private, since saving those as drafts would take them down.

## Schedule a post

1. Click the publishing options button (the sliders) at the bottom of the composer.
2. Under **When**, click **In an hour**, **Tomorrow 9 AM**, or **Pick a time** and set the date and time.
3. Press Command-Return, or click **Schedule**.

The notch shows **Scheduled** with the date and time. If the time has already passed when you send, NotchPress asks you to pick a new time.

## Make a post sticky

In the publishing options, turn on **Stick to the top of the blog**.

![The publishing options open under a status post: When with Now, In an hour, Tomorrow 9 AM, and Pick a time, the sticky switch, and Jetpack Social sharing to Mastodon and Bluesky](../images/publish-options.jpg)

## Share to social networks and email subscribers

These options are for WordPress.com sites and self-hosted sites with Jetpack. A plain self-hosted site doesn't show them. The publishing options show each group when your site has it:

- **Jetpack Social**: **Share when published** sends the post to your connected accounts. Click an account to skip it, and add a **Message** if you don't want to use the post itself.
- **Newsletter**: **Email this post to subscribers**, and **Who can read it**: Everyone, Subscribers, or Paid subscribers.

Other groups appear when your site supports them: **Fediverse** for sites with ActivityPub, **Search** for Jetpack SEO, **Excerpt** for Post format posts, and any custom fields your site offers.

## If your site can't be reached

Your post is always saved on your Mac first. If the site can't be reached, the post waits in Drafts as "Waiting to send" and NotchPress tries again every couple of minutes.
