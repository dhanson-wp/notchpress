---
title: Delete or trash a draft safely
summary: Click the trash button on a draft, or right-click it, and Undo is offered for a few seconds before anything is removed. A draft only on your Mac is deleted, a draft on your site goes to the site's trash, and NotchPress checks your site first and asks before touching a post readers can see.
section: publishing
order: 3
since: 0.6.0
verified: 0.6.1
covers: [Sources/NotchPress/Services/AppStore+Trash.swift, Sources/NotchPress/UI/Components.swift, Sources/NotchPress/Composer/DraftsView.swift, Sources/NotchPress/Composer/NotchHeader.swift]
aliases: [delete draft, trash, undo, remove post, discard, move to trash, delete published post]
related: [publishing/drafts, publishing/publish, help/troubleshooting]
---

# Delete or trash a draft safely

Click the trash button on a draft, or right-click it, and Undo is offered for a few seconds before anything is removed. A draft only on your Mac is deleted, a draft on your site goes to the site's trash, and NotchPress checks your site first and asks before touching a post readers can see.

## Delete a draft

1. Click the Drafts button (the tray) at the top right of the notch.
2. Hold the pointer over the draft and click the trash button that appears. Or right-click the draft and choose the delete item.
3. To keep it after all, click **Undo** while it shows.

To delete the post you're writing, click the trash button at the top of the composer.

![Drafts with a Draft deleted message and an Undo button at the top of the list](../images/drafts-trash-undo.jpg)

Nothing is removed until Undo goes away, so Undo always puts the draft back just as it was.

## What gets deleted

The menu item and button name say what will happen:

| You see | Where the post is | What happens |
|---|---|---|
| **Delete draft** | Only on this Mac | The draft is deleted. |
| **Move to Trash** | A draft on your site | The draft goes to your site's trash, and the copy here is deleted. |
| **Delete…** | Published, scheduled, or private | NotchPress asks you first. |

Before it touches anything on your site, NotchPress asks the site where the post stands now, and shows **Checking** with your site's address while it waits. A draft you published from the block editor since NotchPress last looked is treated as the live post it is.

## Delete a post readers can see

When the post is published, scheduled, or private, a card says where it stands (**Live on**, **Scheduled on**, or **Private post on**, then your site's address) and asks what you want. Pick one:

- **Remove from NotchPress**: clears the copy here. The post stays up on your site. This only shows when there's a copy on your Mac.
- **Move post to Trash**: takes the post off your site and puts it in the site's trash. You can restore it from there for 30 days.
- **Cancel**: changes nothing.

![A card saying Live on fieldnotes.blog, with Cancel, Remove from NotchPress, and Move post to Trash buttons](../images/delete-live-confirm.jpg)

You can delete posts from the **Recent on** list the same way.

## If your site can't be reached

If NotchPress can't check your site, nothing is deleted, and it tells you so. If the site turns down the move to the trash, the draft comes back in Drafts, so nothing is lost.

> **Note:** If a draft goes live on your site during the few seconds Undo is offered, NotchPress leaves it up and removes only the copy here.
