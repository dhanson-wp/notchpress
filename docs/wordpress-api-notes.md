# WordPress API notes

What NPWordPress relies on, where each fact came from, and what's still a guess. Checked against the
`trunk` branches of Automattic/jetpack, Automattic/wordpress-activitypub, and WordPress/wordpress-develop
in December 2026.

## Routing

| Site kind | URL | Auth |
|---|---|---|
| WordPress.com and Jetpack-connected | `https://public-api.wordpress.com/{namespace}/sites/{blogID}/{path}` | `Authorization: Bearer <token>` |
| Self-hosted | `{apiRoot}{namespace}/{path}` | HTTP Basic, username plus Application Password |
| Self-hosted without pretty permalinks | `https://host/?rest_route=/{namespace}/{path}&other=params` | HTTP Basic |

- **Verified:** the `wpcom/v2/sites/{id}/publicize/connections` shape is the pattern Calypso's own e2e helper matches
  (`wpcom/v2/(sites/{id}/)?publicize/connections`):
  https://github.com/Automattic/wp-calypso/blob/trunk/packages/calypso-e2e/src/lib/utils/social-connections-manager.ts
- **Verified:** core reads `$_GET['_method']` (and `X-HTTP-Method-Override`) to set the request method, so
  `GET wp/v2/posts?_method=OPTIONS` returns the schema when a host blocks `OPTIONS`:
  https://github.com/WordPress/wordpress-develop/blob/trunk/src/wp-includes/rest-api/class-wp-rest-server.php
- **Guess:** that `OPTIONS` (or the `_method` fallback) on `public-api.wordpress.com/wp/v2/sites/{id}/posts`
  returns the full schema including registered meta. If it doesn't, discovery falls back to the v1.1
  `jetpack_modules` list (see below).

## Discovery

| Capability | Self-hosted | WordPress.com | Status |
|---|---|---|---|
| Sign-in check | `GET wp/v2/users/me?context=edit` (first request) | same | Verified (core) |
| Can publish / upload | `capabilities.publish_posts`, `capabilities.upload_files` on `users/me` (edit context) | same, else v1.1 `capabilities` | Verified |
| Post formats | `OPTIONS wp/v2/posts` → `schema.properties.format.enum` | same | Verified (core) |
| Custom fields | `schema.properties.meta.properties` | same | Verified (core) |
| Taxonomies | `GET wp/v2/taxonomies?type=post` (only `show_in_rest` ones are listed; keep those with `rest_base`) | same | Verified (core) |
| Timezone | REST index `timezone_string`, `gmt_offset`; else `GET wp/v2/settings` → `timezone` | v1.1 `options.timezone`, `options.gmt_offset` | Verified |
| Jetpack | index `namespaces` has `jetpack/v4` | always true | Verified / design choice |
| Jetpack Social | posts schema has field `jetpack_publicize_connections` or meta `jetpack_publicize_message`; route `/wpcom/v2/publicize/connections` if no schema | same; or v1.1 `jetpack_modules` has `publicize`; off when `options.publicize_permanently_disabled` | Verified (keys); fallback is a guess |
| Newsletter | meta `_jetpack_newsletter_access` registered | same; or module `subscriptions` | Verified (keys) |
| Jetpack SEO | meta `jetpack_seo_html_title` registered | same; or module `seo-tools` | Verified |
| ActivityPub | meta `activitypub_content_warning` registered; or namespace `activitypub/1.0` | meta only | Verified |
| VideoPress | namespace `videopress/v1` or route `/wpcom/v2/videopress/meta` | v1.1 `options.videopress_enabled`, or module `videopress` | Verified (fields); the route check is a guess |

Registered meta is the most reliable signal: it's exactly what the post endpoints will accept, and it
looks the same on both site kinds.

Sources:
- v1.1 site fields (`jetpack`, `jetpack_modules`, `capabilities.publish_posts`/`upload_files`, `options.timezone`,
  `options.gmt_offset`, `options.videopress_enabled`, `options.publicize_permanently_disabled`):
  https://github.com/Automattic/jetpack/blob/trunk/projects/plugins/jetpack/json-endpoints/class.wpcom-json-api-get-site-endpoint.php
  and https://github.com/Automattic/jetpack/blob/trunk/projects/plugins/jetpack/sal/class.json-api-site-base.php
  and https://developer.wordpress.com/docs/api/1.1/get/sites/%24site/
- REST index `gmt_offset` / `timezone_string`:
  https://github.com/WordPress/wordpress-develop/blob/trunk/src/wp-includes/rest-api/class-wp-rest-server.php

## Post meta and fields NotchPress sets

All verified in source.

| Feature | Key | Type and values | Source |
|---|---|---|---|
| Social on/off | `jetpack_publicize_feature_enabled` (meta) | boolean, default true | [class-publicize-base.php](https://github.com/Automattic/jetpack/blob/trunk/projects/packages/publicize/src/class-publicize-base.php) |
| Social message | `jetpack_publicize_message` (meta) | string | same |
| Social connections | `jetpack_publicize_connections` (post field, not meta) | `[{ "connection_id": "123", "enabled": false }]`; `id` is deprecated in favor of `connection_id`; ignored once the post is published | [class-connections-post-field.php](https://github.com/Automattic/jetpack/blob/trunk/projects/packages/publicize/src/rest-api/class-connections-post-field.php) |
| Newsletter access | `_jetpack_newsletter_access` (meta) | `everybody` (or empty), `subscribers`, `paid_subscribers`; other values are rejected | [subscriptions.php](https://github.com/Automattic/jetpack/blob/trunk/projects/plugins/jetpack/extensions/blocks/subscriptions/subscriptions.php) |
| Don't email | `_jetpack_dont_email_post_to_subs` (meta) | boolean; must be set in the request that publishes (or before a scheduled date); default follows the site's newsletter setting, so NotchPress always sends it | same |
| SEO title | `jetpack_seo_html_title` (meta) | string | [class-jetpack-seo-posts.php](https://github.com/Automattic/jetpack/blob/trunk/projects/plugins/jetpack/modules/seo-tools/class-jetpack-seo-posts.php) |
| SEO description | `advanced_seo_description` (meta) | string | same |
| Fediverse content warning | `activitypub_content_warning` (meta) | string | [class-post-types.php](https://github.com/Automattic/wordpress-activitypub/blob/trunk/includes/class-post-types.php) |
| Fediverse visibility | `activitypub_content_visibility` (meta) | `""` (public), `quiet_public`, `private`, `local`. **Public is an empty string, not `public`.** | same, plus [constants.php](https://github.com/Automattic/wordpress-activitypub/blob/trunk/includes/constants.php) |

Bookkeeping meta that's hidden from the generic custom-field list: `jetpack_social_options`,
`jetpack_social_post_already_shared`, `_jetpack_newsletter_tier_id`,
`_jetpack_memberships_contains_paywalled_content`, `_jetpack_memberships_contains_paid_content`, any `_wpas_*`,
and core's `footnotes`.

## Jetpack Social connections

- `GET wpcom/v2/publicize/connections` (self-hosted) or `wpcom/v2/sites/{id}/publicize/connections` (WordPress.com).
  Optional `test_connections` boolean. Items have `connection_id`, `display_name`, `external_handle`,
  `profile_picture`, `service_name`, `service_label`, `shared`, `status` (`ok`, `broken`, `must_reauth`, or null).
  Verified: [class-connections-controller.php](https://github.com/Automattic/jetpack/blob/trunk/projects/packages/publicize/src/rest-api/class-connections-controller.php)
- The list has no per-connection "on by default" flag. NotchPress treats a connection as on by default unless its
  status is `broken` or `must_reauth`. That's a design choice, not an API fact.

## Media

- `POST wp/v2/media` with the file as the raw body, `Content-Type` set to the MIME type, and
  `Content-Disposition: attachment; filename="..."` (plus `filename*=UTF-8''...` for non-ASCII names). Core.
- Then `POST wp/v2/media/{id}` with `alt_text` and `caption`. Core.
- VideoPress GUID: field `jetpack_videopress_guid` on attachments (videos only), with `jetpack_videopress.guid`
  read as a fallback. Verified:
  [attachment-field-videopress](https://github.com/Automattic/jetpack/blob/trunk/projects/packages/videopress/src/class-wpcom-rest-api-v2-attachment-field-videopress.php).
  **Guess:** whether the GUID is already set in the upload response, or only after VideoPress finishes processing.
  On some sites it may arrive later, so callers should re-read the attachment if they need it.

## Terms

- `POST wp/v2/{rest_base}` with `name`. When the term exists the reply is `400` with
  `{"code":"term_exists","data":{"status":400,"term_id":<id>}}`. Verified:
  [class-wp-rest-terms-controller.php](https://github.com/WordPress/wordpress-develop/blob/trunk/src/wp-includes/rest-api/endpoints/class-wp-rest-terms-controller.php)

## Dates

- `date_gmt` is sent as `yyyy-MM-ddTHH:mm:ss` with no zone suffix, which core reads as GMT.
- On read, `date_gmt`/`modified_gmt` are preferred; `date`/`modified` are read in the site's zone when GMT is
  missing. WordPress.com v1.1 dates with an offset (`+00:00`) also parse.

## VideoPress uploads

A plain `POST wp/v2/media` on a Jetpack or WordPress.com site with VideoPress stores the file as an ordinary video (`video/mp4`, empty `jetpack_videopress_guid`). To land in VideoPress, NotchPress follows the same steps as Jetpack's own uploader:

| Step | Request | Status |
|---|---|---|
| Get an upload token | Jetpack site: `POST wpcom/v2/videopress/upload-jwt`. WordPress.com sign-in: `POST wpcom/v2/sites/{id}/media/videopress-upload-jwt`. Reply: `upload_token`, `upload_url`, `upload_blog_id`. | Verified ([endpoint source](https://github.com/Automattic/jetpack/blob/trunk/projects/packages/videopress/src/class-wpcom-rest-api-v2-endpoint-videopress.php)); the WordPress.com route is unverified against a live site |
| Announce the upload | `POST https://public-api.wordpress.com/rest/v1.1/video-uploads/{blog_id}/` with `Tus-Resumable: 1.0.0`, `Upload-Length`, `Upload-Metadata` (filename, filetype), and `x-videopress-upload-token`. Reply: `Location`, `x-videopress-upload-key-token`. | Verified ([uploader source](https://github.com/Automattic/jetpack/blob/trunk/projects/packages/videopress/src/client/lib/resumable-file-uploader/index.ts)) |
| Send the pieces | `POST` to the `Location` with `X-HTTP-Method-Override: PATCH`, `Upload-Offset`, `Content-Type: application/offset+octet-stream`, and the key token, 10 MB at a time. | Verified (same source) |
| Read the result | The last reply carries `x-videopress-upload-guid`, `x-videopress-upload-media-id`, and `x-videopress-upload-src-url`. | Verified (same source) |

The site's own credential is sent only to the site, for the token. The upload service sees only the token.

The `videopress/video` block markup NotchPress writes was checked in a block editor with Jetpack VideoPress active and is valid.

## Following

What the Follow card relies on. The research behind it is in [fediverse-following-spike.md](fediverse-following-spike.md).

### WordPress.com Reader

These belong to the WordPress.com account, not to a site, so there's no site in the path. They work whenever a WordPress.com account is connected, even when the active site is self-hosted.

| Call | Details | Status |
|---|---|---|
| Follow | `POST https://public-api.wordpress.com/rest/v1.1/read/following/mine/new` with `url` (the feed URL when NotchPress found one, else the site URL) and `source=notchpress`, bearer token. | Verified: [read-follows/mutators.ts](https://github.com/Automattic/wp-calypso/blob/trunk/packages/api-core/src/read-follows/mutators.ts). The mutator sends only `url`, `source`, `sub_id`, `email_id`, and `blog_id`. |
| Follow, the reply | `subscribed: true` on success, plus a `subscription` object. Following something you already follow is also a success. | Verified (same source) |
| Follow, the blog ID | Read from `subscription.blog_ID`, with `blog_id` and `blogId` accepted too, as a number or a numeric string. | **Guess** until a live call. With no blog ID, NotchPress reports "emails unchanged" instead of failing. |
| Follow, the token | That NotchPress's `scope=global` token can call it. | Worked in use on December 7, 2026: a blog followed from the Follow card showed up in the Reader. NotchPress doesn't log the request, so the reply itself wasn't captured. |
| Signing in from the Follow card | WordPress.com OAuth with a Native app and the redirect `notchpress://oauth/callback`, started from the Reader row. The account is kept for the Reader without adding a site. | Verified: signed in on December 7, 2026. The browser tab stays on the WordPress.com page afterward; that's expected with a custom-scheme redirect. |
| Turn off new-post emails | `POST https://public-api.wordpress.com/rest/v1.2/read/site/{blog_id}/post_email_subscriptions/delete` with an empty body. Success is `subscribed: false`. | Verified (same source). No body parameter on the follow call does this; following turns emails on at the account's default unless that default is none. |

### Finding a blog's fediverse account

All anonymous reads of the blog being followed. At most eight requests per lookup.

| Call | Details | Status |
|---|---|---|
| WebFinger for a handle | `GET https://{host}/.well-known/webfinger?resource=acct:{user}@{host}`. The actor is the `rel=self` link with type `application/activity+json`. | Verified ([RFC 7033](https://www.rfc-editor.org/rfc/rfc7033); live read of derekhanson.blog) |
| WebFinger for a blog actor | `resource=https://{host}/`, then `resource=acct:{host}@{host}`. | Verified: live reads. `https://derekhanson.blog/` resolves to `derek@derekhanson.blog`, actor `https://derekhanson.blog/?author=0`. crixu.blog, which has no blog actor, answers 404 to both. |
| A page as ActivityPub | `GET` the URL with `Accept: application/activity+json`. An actor has type `Person`, `Service`, `Organization`, `Group`, or `Application`. Anything else names its authors in `attributedTo`, which can be a string, an object with an `id`, or an array. | Verified: live read of crixu.blog. The array form comes from the ActivityStreams vocabulary and is tested with a made-up fixture. |
| The link tag | `<link rel="alternate" type="application/activity+json">` on posts and author archives. | Verified: live read of crixu.blog |
| The handle | The actor's `webfinger` field when it has one (the ActivityPub plugin sets it), else `preferredUsername@host`. | Verified: live read of crixu.blog (`crixu4491@crixu.blog`) |
| `<meta name="fediverse:creator">` | Read as a handle hint when nothing else turned up. | Verified: derekhanson.blog's home page sets it to `derek@derekhanson.blog`. |
| The feed | `<link rel="alternate">` with type `application/rss+xml` or `application/atom+xml`, else `/feed/`. | Verified for WordPress; `/feed/` is a **guess** elsewhere. |

### Following on the fediverse (hand-off)

| Call | Details | Status |
|---|---|---|
| The Follow template | WebFinger for your own site (`resource=https://{host}/`, then `acct:{host}@{host}`); the link with rel `https://w3id.org/fep/3b86/Follow` carries a `template`. On the ActivityPub plugin it's `{site}/wp-json/activitypub/1.0/interactions?uri={object}&intent=follow`. | Verified: live read of derekhanson.blog, and [class-interaction-controller.php](https://github.com/Automattic/wordpress-activitypub/blob/trunk/includes/rest/class-interaction-controller.php) |
| Opening it | NotchPress fills the template's variable with the percent-encoded actor URL and opens it in the browser. The route is public and rate limited; the wp-admin Following screen it redirects to needs your browser session. | Verified in source, and the filled-in link was built from the live template. Opening it in a browser from NotchPress hasn't been tried yet. |
| The blog's Following screen, opened directly | When your site's own actor is the blog (its WebFinger `self` link is `?author=0` or ends in `/actors/0`), NotchPress skips the template and opens `{wp-admin}/options-general.php?page=activitypub&tab=following&resource={actor}`. wp-admin is taken to sit beside the REST root the template points at, else `{site}/wp-admin/`. | Verified on December 8, 2026: opened from NotchPress on derekhanson.blog, it landed on the Following screen with the account filled in, and pressing Follow there answered "Account followed." (the follow then shows as Pending until the other side accepts). The address is the one the plugin itself builds for the blog actor ([class-interaction-controller.php](https://github.com/Automattic/wordpress-activitypub/blob/trunk/includes/rest/class-interaction-controller.php)). A site whose WordPress files live in a different folder from its home address is a further guess. |
| Why not the template on a blog-actor site | The interactions route picks the screen with `user_can_activitypub( get_current_user_id() )`. A link opened in the browser carries no REST nonce, so WordPress treats the request as signed out: user 0, which is also the blog actor's ID. With the blog actor on, the route therefore always redirects to `users.php?page=activitypub-following-list`. On a blog-only site that Users screen is never registered, and wp-admin answers "Sorry, you are not allowed to access this page." | Verified in source, and seen on derekhanson.blog on December 8, 2026. It's a plugin bug worth reporting upstream. A site with user actors only still gets the template, where the Users screen is the right one. |
| Actor, never a post | `intent=follow` is ignored when `uri` is a post. | Verified in source |
| The Following setting | The hand-off needs `activitypub_following_ui` on (**Settings > ActivityPub > Advanced**). Off, the link ends on a 400 page: "This Interaction type is not supported yet!" It's forced on for WordPress.com and Jetpack-connected sites. | Verified in source. It can't be read over REST, so on a self-hosted site without Jetpack NotchPress shows a hint instead of checking. |
| No template | A site whose WebFinger has no Follow template doesn't get the fediverse row. | Design choice |
