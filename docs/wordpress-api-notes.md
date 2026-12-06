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
