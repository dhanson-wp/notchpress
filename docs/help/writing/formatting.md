---
title: Text and formatting
summary: The composer takes light Markdown (bold, italic, code, links, headings, lists, quotes, code blocks, and separators), and NotchPress turns it into real WordPress blocks when you publish. Titles are part of the Post format, and Status and Aside posts show a character count.
section: writing
order: 2
since: 0.1.0
verified: 0.6.1
covers: [Sources/NPContent/Markdown.swift, Sources/NPContent/BlockSerializer.swift, Sources/NPContent/BlockMarkup.swift, Sources/NotchPress/Composer/ComposerView.swift, Sources/NotchPress/Composer/ComposerFooter.swift, Sources/NotchPress/UI/GrowingTextView.swift]
aliases: [markdown, bold, italic, headings, lists, blocks, character count, title]
related: [writing/links, writing/formats, publishing/publish]
---

# Text and formatting

The composer takes light Markdown (bold, italic, code, links, headings, lists, quotes, code blocks, and separators), and NotchPress turns it into real WordPress blocks when you publish. Titles are part of the Post format, and Status and Aside posts show a character count.

## Format your text

Type the Markdown as you write. The text box shows it as you typed it, and your site shows the formatted result.

| Type this | You get |
|---|---|
| `**bold**` | **bold** |
| `_italic_` or `*italic*` | *italic* |
| `` `code` `` | `code` |
| `[words](https://example.com)` | A link on "words" |
| `# Heading` (up to `######`) | A heading, level 1 to 6 |
| `- item` or `* item` | A bulleted list |
| `1. item` | A numbered list |
| `> text` | A quote |
| Three backticks on a line before and after | A code block |
| `---` on its own line | A separator |

A blank line starts a new paragraph. A single line break stays a line break inside the paragraph.

In a **Quote** post, the quote itself takes bold, italic, code, and links, but not headings or lists. The box for your own words after the quote takes all of it.

To type one of these characters without formatting, put a backslash in front of it, like `\*`.

## Links and web addresses

A web address in your text (starting with `http://` or `https://`) becomes a link when you publish. To put a link on words instead, see [Link text in a post](links.md).

A web address on a line by itself, from a site WordPress can embed (such as YouTube, Vimeo, Bluesky, or Spotify), becomes an embed.

## Posts are saved as real blocks

NotchPress writes each paragraph, heading, list, quote, code block, image, and gallery as its own block. The post opens cleanly in the block editor later, with nothing to convert.

## Add a title

Only the **Post** format has a title field. Pick **Post** in the format row, and a **Title** field appears above the text. Other formats, such as Status and Aside, don't show a title field.

## Watch the character count

Status and Aside posts show how many characters you've typed, next to the send button. The number changes color once you pass 500 characters. It's a guide only: NotchPress doesn't stop you from posting more.
