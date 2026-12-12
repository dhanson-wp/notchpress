---
title: Link text in a post
summary: Select words and press Command-K, click the Link button that appears by the selection, or right-click and choose "Add Link…", then paste or type the address. Pasting a web address over selected text links it in one step, and Command-K on a link lets you change or remove it.
section: writing
order: 3
since: 0.6.0
verified: 0.6.1
covers: [Sources/NotchPress/UI/GrowingTextView.swift, Sources/NPContent/MarkdownLink.swift, Sources/NPContent/Markdown.swift]
aliases: [hyperlink, command-k, add link, remove link, edit link, anchor text, paste link]
related: [writing/formatting, writing/formats, capture/grab-tab]
---

# Link text in a post

Select words and press Command-K, click the Link button that appears by the selection, or right-click and choose "Add Link…", then paste or type the address. Pasting a web address over selected text links it in one step, and Command-K on a link lets you change or remove it.

## Add a link

1. Select the words you want to link.
2. Press Command-K, click the **Link** button that appears by the selection, or right-click and choose **Add Link…**.
3. A field opens under the text. If you copied a web address, it's already filled in. Otherwise, paste or type the address.
4. Press Return or click **Add**.

![Selected words in a status post, with a small Link button showing Command-K just below them](../images/link-button.jpg)

![The link field under the post text, holding a web address, with an Add button](../images/link-field.jpg)

You don't have to type the whole address. `example.com/page` gets `https://` added, and an email address becomes a mail link.

If nothing is selected, Command-K links the word the cursor is in. Press Escape to close the field without adding a link.

## Paste a link over words

Copy a web address, select the words in your post, and paste. The words become a link to that address, instead of being replaced by it.

## See your links while you write

Links show in blue while you write, with the address next to them dimmed. They're written in Markdown, as `[words](address)`, and publish as regular links.

![A post with two linked phrases shown in blue, each followed by its address in gray](../images/links-in-post.jpg)

## Change or remove a link

1. Click anywhere in the link.
2. Press Command-K, or right-click and choose **Edit Link…**.
3. Change the address and click **Update**, or click **Remove** to keep the words and drop the link.

You can also right-click a link and choose **Remove Link**. To point a link somewhere else in one step, select its words and paste a new address over them.
