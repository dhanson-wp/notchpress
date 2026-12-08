# The notchpress:// URL scheme

Any app, script, bookmarklet, or Shortcut can hand something to NotchPress by opening a `notchpress://` link. NotchPress opens the composer with whatever you sent; it never publishes on its own. The person always reviews the draft and presses the button.

## The basics

- The command is the part right after `notchpress://`, such as `new` or `shot`. Commands and parameter names aren't case sensitive.
- Parameters go in the query string. Percent-encode every value (`encodeURIComponent` in JavaScript, `URLComponents` in Swift).
- Encode spaces as `%20`. A `+` is read as a plain plus sign, not a space, so encode a real plus as `%2B` if your tool might turn it into a space.
- Empty parameters are ignored. If a parameter appears twice, the first one wins.
- Text values are capped at 100,000 characters.
- Links in `url` parameters must be `http` or `https`. Anything else (`javascript:`, `file:`, and so on) is dropped.
- A link NotchPress can't read does nothing. It won't show an error to the person.

## Start a post: `new`

```
notchpress://new?format=link&url=https%3A%2F%2Fexample.com%2Fpost&text=Worth%20a%20read
```

| Parameter | What it does |
|---|---|
| `format` | A WordPress post format: `standard`, `status`, `link`, `image`, `gallery`, `video`, `audio`, `quote`, `aside`, or `chat`. Unknown values are ignored, and NotchPress picks a format the site supports. |
| `text` | The body. Line breaks (`%0A`) are kept. Light Markdown works: `**bold**`, `_italic_`, `` `code` ``, `[links](https://example.com)`, `# headings`, `- lists`, and `> quotes`. |
| `url` | A link to share. On a link post it becomes the post's link; otherwise it's added to the body. |
| `title` | The post title. |
| `site` | Which site to post to, as a host (`example.com`) or a site URL (`https://example.com/blog/`). `www.` is ignored. If it doesn't match a connected site, the person picks one. |
| `tags` | Comma-separated tag names, such as `tags=wordpress,notch%20apps`. New tags are created when the post is sent. |

## Quote something: `quote`

```
notchpress://quote?text=Selected%20text&url=https%3A%2F%2Fexample.com%2Farticle&title=The%20article
```

Starts a quote post. `text` is required; without it the link is ignored. `url` and `title` describe where the quote came from and become the citation.

Here's a bookmarklet that quotes the current selection:

```js
javascript:location.href='notchpress://quote?text='+encodeURIComponent(getSelection())+'&url='+encodeURIComponent(location.href)+'&title='+encodeURIComponent(document.title)
```

## Hand over a screenshot or recording: `shot`

This is the hand-off for screenshot and screen recording tools (PressShot was the first). The usual flow: your tool uploads the file to the person's WordPress site, then opens this link so NotchPress can start a post with the media already attached. Nothing gets uploaded twice.

```
notchpress://shot?site=example.com&media_id=1234&url=https%3A%2F%2Fexample.com%2Fwp-content%2Fuploads%2Fshot.png&path=%2FUsers%2Fme%2FDesktop%2Fshot.png&kind=image&width=2880&height=1800
```

| Parameter | What it does |
|---|---|
| `site` | The site the file was uploaded to, as a host or site URL. |
| `media_id` | The attachment ID WordPress returned from the upload. |
| `url` | The uploaded file's URL (the `source_url` from the media endpoint). |
| `path` | The file on this Mac, as an absolute path (`/Users/...`, `~/...`) or a `file://` URL. NotchPress shows it as the preview and uses it if the upload can't be found. |
| `kind` | `image` (the default) or `recording`. Any other value makes the link invalid. |
| `width`, `height` | Pixel size, if you know it. Optional. |

You need either `media_id` and `url` together, or `path`. If you haven't uploaded anything, send just `path` and NotchPress uploads the file when the post is sent. A link with `media_id` but no `url`, or a relative path, is ignored.

## Follow a blog: `follow`

```
notchpress://follow?url=https%3A%2F%2Fexample.com%2F2026%2F12%2Fa-post%2F
```

| Parameter | What it does |
|---|---|
| `url` | The blog's address, or any page or post on it. `http` or `https` only. |

Opens the Follow card with what NotchPress found for that blog, such as its fediverse account and its feed. Nothing is followed until the person presses Follow. Without `url` (or with one NotchPress can't use), the card opens empty so they can paste an address.

## Bring NotchPress forward: `open`

```
notchpress://open
```

Opens the composer. No parameters.

## Sign-in callbacks

NotchPress uses two more addresses for signing in. They're listed here so nobody reuses them; other apps shouldn't open them.

- `notchpress://oauth/callback` receives the WordPress.com sign-in result.
- `notchpress://auth/app-password` receives the result of WordPress's Application Password approval screen.

## For Swift developers

The `NPContent` module has a builder, so you don't have to assemble query strings by hand:

```swift
let link = NotchPressURL.url(for: .shot(ShotHandoff(
    site: "example.com",
    mediaID: 1234,
    mediaURL: URL(string: "https://example.com/wp-content/uploads/shot.png"),
    localFile: URL(fileURLWithPath: "/Users/me/Desktop/shot.png"),
    kind: .image
)))
NSWorkspace.shared.open(link)
```

`NotchPressURL.parse(_:)` reads a link back into an `IncomingCommand`, which is handy for testing what you send.

Building something that talks to NotchPress? Open an issue and tell us about it; we'd love to list it here.
