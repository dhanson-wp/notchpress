# Fediverse following (research spike)

Can NotchPress turn "follow this blog" into one step? You drop a blog URL on the notch, and NotchPress finds the blog's fediverse handle, follows it from your site's ActivityPub actor, and follows it in your WordPress.com Reader so it can land in a Blogroll block.

Checked on December 7, 2026 against `trunk` of Automattic/wordpress-activitypub (9.5.0, commit `0e26088`), Automattic/jetpack, and Automattic/wp-calypso, plus live reads of derekhanson.blog and crixu.blog. Every request against the live sites was an anonymous read, apart from one anonymous `POST` that was rejected before it did anything (used to see if a route exists).

## The short version

- **Reader follow:** easy. One call, works with the token NotchPress already has, and takes any feed URL.
- **Finding the actor:** reliable with a fallback chain. WebFinger on the bare domain fails for author-only blogs, but posts and author archives always point at their actor.
- **ActivityPub follow:** the hard part. There's no REST endpoint today that follows *as the blog actor* with WordPress.com OAuth or an Application Password. Your site is blog-actor-only, so the one REST follow route there is returns 403 for you.
- **Blogroll:** it doesn't read your Reader follows live. It reads them once, in the editor, as suggestions. Following in the Reader makes a blog easy to pick; it doesn't put it on the page.

Feasibility call: **ship it in two halves.** Reader follow plus actor discovery is buildable now. The ActivityPub follow needs either the plugin's Client-to-Server mode (its own OAuth, which has to be turned on and tested on WordPress.com) or a small upstream change. Until then, NotchPress can hand off to your site's own Follow screen with the actor filled in, which is one click instead of a copy, paste, and search.

## 1. Following from your site's ActivityPub actor

### What's there

| Route | Auth | Follows as | Notes |
|---|---|---|---|
| `POST activitypub/1.0/admin/actors/{id}/follow` | Any logged-in WordPress user (cookie, Application Password). Explicitly refuses the plugin's own OAuth tokens (`OAuth_Server::deny_if_oauth()`). | The **current user's** actor, never the blog actor | `{id}` is the post ID of an already-cached remote actor (`ap_actor` post type), not a handle or URL. Needs the "Following" UI option (`activitypub_following_ui`) on. Hidden from the REST index (`show_in_index => false`). |
| `POST activitypub/1.0/actors/{user_id}/outbox` with a `Follow` activity | The plugin's **own** OAuth 2 server only (`check_oauth_permission()` requires one of its tokens with `write` scope) | Whoever `{user_id}` is. `0` is the blog actor, allowed when the token's user has `manage_options` (`user_can_act_as_blog()`) | This is ActivityPub Client-to-Server (C2S). The object can be an actor URL or handle; the plugin resolves and caches it (`Handler\Outbox\Follow` calls `follow()`). Only exists when **Settings > ActivityPub > Advanced > Client-to-Server** is on (option `activitypub_api`). |
| wp-admin Following screens | Browser session plus a nonce | Blog actor on **Settings > ActivityPub > Following**, user actor on **Users > Following** | Form field `activitypub-profile` takes a handle or URL. Not callable from an app. |
| `GET activitypub/1.0/interactions?uri={object}&intent=follow` | Browser session | Same as above | Redirects to the right Following screen with `resource=` filled in. This is your FEP-3b86 template. |
| `wp activitypub follow <url-or-handle>` | WP-CLI | `--user`'s actor | Handy for testing, not for the app. |

Sources:
[class-actions-controller.php](https://github.com/Automattic/wordpress-activitypub/blob/trunk/includes/rest/admin/class-actions-controller.php),
[class-outbox-controller.php](https://github.com/Automattic/wordpress-activitypub/blob/trunk/includes/rest/class-outbox-controller.php),
[trait-verification.php](https://github.com/Automattic/wordpress-activitypub/blob/trunk/includes/rest/trait-verification.php),
[oauth/class-server.php](https://github.com/Automattic/wordpress-activitypub/blob/trunk/includes/oauth/class-server.php),
[handler/outbox/class-follow.php](https://github.com/Automattic/wordpress-activitypub/blob/trunk/includes/handler/outbox/class-follow.php),
[table/class-following.php](https://github.com/Automattic/wordpress-activitypub/blob/trunk/includes/wp-admin/table/class-following.php),
[class-interaction-controller.php](https://github.com/Automattic/wordpress-activitypub/blob/trunk/includes/rest/class-interaction-controller.php),
[docs/how-to/client-to-server.md](https://github.com/Automattic/wordpress-activitypub/blob/trunk/docs/how-to/client-to-server.md).

### What that means for derekhanson.blog

- It's on Atomic (`x-ac: … _atomic_dca`), with the plugin active.
- `acct:derek@derekhanson.blog` resolves to `?author=0`, the **blog actor**. The only user, `dhansondesigns`, has no actor (WebFinger 404), so the site runs blog-only.
- The admin follow route exists (an anonymous `POST` got `rest_invalid_param`, not `rest_no_route`). But it follows as the logged-in user, and `user_can_activitypub()` is false for you, so it would return 403 even with good auth.
- No `oauth/*` routes are registered, so C2S is off (or the installed version predates it; `actors/autocomplete`, added recently, is also missing).

### Auth, plainly

- **WordPress.com OAuth (what NotchPress uses):** reaches the admin route through `public-api.wordpress.com` on Jetpack and Atomic sites, *if* that proxy passes through the `activitypub/1.0` namespace (not tested). Even then, the blog-actor problem above stands. It can't drive the C2S outbox, which only accepts the plugin's own tokens.
- **Application Passwords (self-hosted):** work with the admin route, since they log in a real user. Fine for sites where your user has an actor. Same blog-actor wall otherwise.
- **The plugin's own OAuth (C2S):** the only path today that follows as the blog actor. It's a separate sign-in per site: discover the endpoints from the actor document, register a client (dynamic registration at `oauth/clients`, or by hand under **Users > Profile > Connected Applications**), and run an authorization-code flow. NotchPress already has the loopback and custom-scheme callback plumbing from `docs/wpcom-oauth.md`, so the app side isn't scary. The unknown is WordPress.com: whether the Client-to-Server setting shows up on Atomic, and whether a non-WordPress.com `Authorization: Bearer` header reaches the site intact through WordPress.com's edge.

## 2. Finding the actor from a URL

Tested on crixu.blog, which has no blog actor:

| Try | crixu.blog |
|---|---|
| WebFinger `acct:crixu.blog@crixu.blog` | 404 |
| WebFinger `resource=https://crixu.blog/` | 404 |
| Homepage with `Accept: application/activity+json` | HTML (blog actor disabled) |
| Homepage `<link rel="alternate" type="application/activity+json">` | none |
| A post page's `<link rel="alternate" type="application/activity+json">` | `https://crixu.blog/?p=777` |
| That post's JSON, `attributedTo` | `https://crixu.blog/?author=118291525` |
| The author archive (`/author/crixu4491/`) link tag or content negotiation | the same actor, `preferredUsername: crixu4491`, `webfinger: crixu4491@crixu.blog` |
| WebFinger `resource=https://crixu.blog/author/crixu4491/` | `acct:crixu4491@crixu.blog` |

So the chain I'd build, stopping at the first hit:

1. **It's already a handle** (`@user@host` or `user@host`): WebFinger it.
2. **Fetch the URL as ActivityPub** (`Accept: application/activity+json`). If it's an actor type (`Person`, `Service`, `Organization`, `Group`, `Application`), done. If it's an object, follow `attributedTo` (it can be an array; take the first `Person`).
3. **Read the HTML** for `<link rel="alternate" type="application/activity+json">` and repeat step 2 on its `href`.
4. **Bare homepage that gave nothing:** try WebFinger for `acct:{host}@{host}` and `resource=https://{host}/` (that's how the plugin names blog actors). Then grab the newest item from the feed (the `<link rel="alternate" type="application/rss+xml">`, or `/feed/`) and run step 2 on it. On WordPress, `wp/v2/users` lists author archive URLs, which also work.
5. **Several authors:** collect the distinct `attributedTo` values from the last few feed items and let you pick. crixu.blog has two users, so this isn't hypothetical.

Read the handle from the actor's `webfinger` field when it's there (the plugin sets it); otherwise build `preferredUsername@host` and confirm it with WebFinger. Mastodon's `<meta name="fediverse:creator">` is a cheap extra hint for non-WordPress blogs.

Keep the feed URL you found along the way. The Reader wants it.

## 3. Following in the WordPress.com Reader

`POST https://public-api.wordpress.com/rest/v1.1/read/following/mine/new` with a body of `url` (a site or feed URL) and an optional `source`. That's exactly what Calypso sends: [api-core/src/read-follows/mutators.ts](https://github.com/Automattic/wp-calypso/blob/trunk/packages/api-core/src/read-follows/mutators.ts). It answers with `subscribed` and a `subscription` object; following something you already follow is a no-op.

- **Non-WordPress.com feeds:** yes. The Reader is a feed reader, and Calypso's follow takes a `feedUrl`. Send the feed URL rather than the homepage when you have it, so the Reader doesn't have to guess.
- **Auth:** NotchPress's `scope=global` token should cover it, since it's a user endpoint (`/read/…`, `/me/…`) with no site in the path. Not tested yet.
- **Side effect:** following turns on new-post emails at your default frequency. Worth a toggle, or at least a line in the UI.

## 4. Where the Blogroll block gets its list

It doesn't read your Reader follows on the front end. The block saves static `jetpack/blogroll-item` blocks (id, name, icon, url, description, feed_url, is_non_wpcom_site).

Your follows only show up in the **editor**:

- A new Blogroll block fills itself from `GET /wpcom/v2/following/recommendations`, which on Jetpack sites calls `/me/following/recommendations` on WordPress.com as you.
- The "add a site" search inside the block looks through `GET /wpcom/v2/following/mine` (your Reader subscriptions, from `/me/following`).
- A site option, `Blogroll Recommendations`, mirrors the items. When the editor opens a Blogroll, it inserts anything in that option that's missing from the block.

Sources:
[use-recommendations.js](https://github.com/Automattic/jetpack/blob/trunk/projects/plugins/jetpack/extensions/blocks/blogroll/use-recommendations.js),
[use-subscriptions.js](https://github.com/Automattic/jetpack/blob/trunk/projects/plugins/jetpack/extensions/blocks/blogroll/use-subscriptions.js),
[use-site-recommendations.js](https://github.com/Automattic/jetpack/blob/trunk/projects/plugins/jetpack/extensions/blocks/blogroll/use-site-recommendations.js),
[blogroll.php](https://github.com/Automattic/jetpack/blob/trunk/projects/plugins/jetpack/extensions/blocks/blogroll/blogroll.php),
[class-wpcom-rest-api-v2-endpoint-following.php](https://github.com/Automattic/jetpack/blob/trunk/projects/plugins/jetpack/_inc/lib/core-api/wpcom-endpoints/class-wpcom-rest-api-v2-endpoint-following.php).

So "it shows up in the Blogroll" needs one more step after the Reader follow. Two options, both untested:

- **Append an item to the page that holds the Blogroll.** NotchPress already edits posts. Store the page (or synced pattern) ID once, then insert a `jetpack/blogroll-item` block inside its `jetpack/blogroll`. Shows up on the front end right away.
- **Add to the `Blogroll Recommendations` option** through `wp/v2/settings`. Lighter, but it only appears after someone opens and saves that block in the editor.

## Feasibility

| Piece | Call | Why |
|---|---|---|
| Find the actor from any blog URL | Buildable now | Plain HTTP; the chain above covers author-only blogs. |
| Reader follow | Buildable now | One documented-in-practice endpoint, existing token. |
| Blogroll | Buildable, with a choice | Needs a "which page is my blogroll" setting and block-markup editing. |
| ActivityPub follow as the blog actor | Blocked for now | No route accepts WordPress.com OAuth or Application Passwords *and* follows as the blog. C2S can, but needs its own sign-in and isn't on for your site. |

Ways past the block, cheapest first:

1. **Hand off.** Open `https://derekhanson.blog/wp-json/activitypub/1.0/interactions?uri={actor}&intent=follow` in the browser. It lands on your Following screen with the actor filled in; you click Follow. Works today with nothing new upstream.
2. **C2S.** Turn on Client-to-Server, add a second sign-in in NotchPress for the plugin's OAuth, and post `{"type":"Follow","object":"<actor>"}` to `actors/0/outbox`. Real one-step, standard protocol, and it'd work with other C2S servers too. Needs the WordPress.com questions below answered.
3. **Upstream.** Propose an `actor` (or `user_id`) parameter on `admin/actors/{id}/follow` that allows `0` when `user_can_act_as_blog()`, plus a way to cache a remote actor by URL over REST. Small, mirrors what the wp-admin screen already does, and would make Application Passwords and WordPress.com OAuth both work. Matthias Pfefferle and the ActivityPub team would know if there's a reason it's user-only.

## Open questions

- Does `public-api.wordpress.com/activitypub/1.0/sites/{blogID}/…` proxy to Atomic and Jetpack sites at all? A `GET` of `activitypub/1.0/actors/0/following` with your token would settle it.
- Does the Client-to-Server toggle appear under **Settings > ActivityPub > Advanced** on your Atomic site, and does a plugin-issued Bearer token survive WordPress.com's edge?
- Does the global OAuth token have access to `read/following/mine/new`? Expect yes; confirm with one call.
- Should NotchPress follow the author actor or the blog actor when a site has both? I'd default to the blog actor and show the authors as alternatives.
- For the Blogroll, page edit or option? Page edit is the one that actually shows up without a trip to the editor.
- Should the email-notification side effect of the Reader follow be on or off by default?

## UX sketch

Drop a URL (or paste one, or grab the current tab) and the notch opens a **Follow** card instead of the composer:

```
┌─────────────────────────────────────────────┐
│  [icon]  Crixus Blog                        │
│          crixu.blog                         │
│                                             │
│  Fediverse   @crixu4491@crixu.blog  ▾       │
│  Reader      crixu.blog/feed/               │
│                                             │
│  [✓] Follow on the fediverse                │
│  [✓] Follow in Reader   (no emails ▾)       │
│  [ ] Add to Blogroll    (Links page)        │
│                                             │
│                              [ Follow ]     │
└─────────────────────────────────────────────┘
```

- The handle row is a menu when discovery found more than one author, or a blog actor and authors.
- If no actor turns up, the fediverse row says "No fediverse account found" and unchecks itself; the Reader follow still works.
- While the ActivityPub follow is a hand-off, its row reads "Opens your site to confirm." After Follow, the Reader and Blogroll steps run in place, and the browser opens to your Following screen.
- Each row gets its own check or error after Follow, so a partial success is obvious. A follow sent to a locked account shows "Requested" rather than "Following," since the plugin tracks pending follows.
- Drag targets: dropping a URL on the notch's edge could offer "Post about this" or "Follow this blog," which keeps the current drop-to-compose behavior intact.
