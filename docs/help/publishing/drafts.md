---
title: Drafts and where each post lives
summary: Everything you write saves on your Mac first, and Drafts shows where each post lives now ("Only on this Mac", "Draft on site", "Published", or "Scheduled"), with a green dot on posts readers can see. You can reopen any draft or recent post to keep working on it, and a banner tells you when you're editing a post that's already live.
section: publishing
order: 2
since: 0.1.0
verified: 0.6.2
covers: [Sources/NotchPress/Composer/DraftsView.swift, Sources/NotchPress/Composer/Banners.swift, Sources/NotchPress/Services/AppStore+Trash.swift, Sources/NotchPress/Composer/NotchHeader.swift, Sources/NotchPress/Store/AppStore.swift, Sources/NotchPress/Services/AppStore+Publishing.swift, Sources/NotchPress/UI/Components.swift, Sources/NPCore/Draft.swift]
aliases: [drafts, saved posts, recent posts, edit published post, post status, only on this mac, draft on site]
related: [publishing/publish, publishing/delete, help/troubleshooting]
---

# Drafts and where each post lives

Everything you write saves on your Mac first, and Drafts shows where each post lives now ("Only on this Mac", "Draft on site", "Published", or "Scheduled"), with a green dot on posts readers can see. You can reopen any draft or recent post to keep working on it, and a banner tells you when you're editing a post that's already live.

## Open Drafts

Click the Drafts button (the tray) at the top right of the notch. Click it again to go back to your post. Drafts has up to three lists:

| List | What's in it |
|---|---|
| **On this Mac** | Posts you started here that haven't been sent, and posts with edits you haven't sent yet. |
| **Scheduled** | Posts on your site waiting for their publish time. Right-click one and choose **Publish now** to publish it straight away. |
| **Recent on** your site | The latest posts on your site, from NotchPress or anywhere else. |

Click any post to open it in the composer.

![Drafts with three posts On this Mac, marked Only on this Mac, Published edited here, and Draft on site edited here, and a Recent on fieldnotes.blog list below with green dots on the published posts](../images/drafts-status.jpg)

## Read a post's status

Each post shows where it lives, as of the last time NotchPress checked your site:

| Status | Meaning |
|---|---|
| **Only on this Mac** | It hasn't been sent to your site. |
| **Draft on site** | Your site has it as a draft. |
| **Published** | It's live on your site. |
| **Scheduled** | It will go live at its set time. |
| **Private** | It's published as a private post. |
| **Waiting to send** | Your site couldn't be reached. NotchPress tries again on its own. |

A green dot marks posts readers can see, or will see once their time comes. "edited here" after the status means you changed the post in NotchPress and haven't sent the change yet. The top of the composer shows the same status for the post you're writing.

Posts that are live have a View button (an arrow in a box) that opens the post on your site. You can also right-click and choose **Open on the site**.

## Edit a published post

Click a post in **Recent on** your site. NotchPress reads it fresh from your site, so you're always editing the latest version. If you have unsent edits to it, you pick up where you left off instead.

While the composer holds a live post, a banner says **Editing a published post** (or a scheduled or private post). Sending updates the post on your site. Click **View** to see it, **Cancel** to leave it exactly as it is on your site and clear it from the notch, or **New post** to start something new and keep your copy in Drafts. If you'd typed changes, Cancel throws them away, with Undo for a few seconds in case you didn't mean to.

![The Editing a published post banner above a status post, with View, Cancel and New post buttons, and an Update button at the bottom](../images/editing-published.jpg)

If a post uses blocks NotchPress can't edit safely, it opens in the block editor instead.

> **Note:** If you open a published post and leave it alone for more than 10 minutes, the next time the notch opens it starts a new post, so you can't update the old one by mistake. Edits you haven't sent are kept.

## When copies clear

Once you publish or schedule a post from NotchPress, it lives on your site and leaves **On this Mac**.

If you saved a draft here and then published it somewhere else, such as the block editor, NotchPress notices. Each time the notch opens or closes (at most every 30 seconds), it checks every post it has a copy of. Once a post is live and nothing you typed here is newer than the site's version, the copy here clears. If that post is open in the composer, the banner says so, and the copy clears when you close the notch, so the next open starts a fresh post. Edits newer than the site's are always kept.
