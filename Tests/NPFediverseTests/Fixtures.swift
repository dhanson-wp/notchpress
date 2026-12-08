import Foundation

/// Replies recorded with anonymous `curl` GETs on December 7, 2026, trimmed to the parts discovery
/// reads (the head tags of each page, three feed items, and the main fields of each JSON document).
/// Values are as the sites returned them. Fixtures marked synthetic were written by hand.
enum Fixtures {
    // MARK: derekhanson.blog (blog actor only)

    /// `GET https://derekhanson.blog/.well-known/webfinger?resource=https://derekhanson.blog/`, 200, verbatim.
    /// The same body came back for `acct:derek@derekhanson.blog` and `acct:derekhanson.blog@derekhanson.blog`.
    static let derekWebFinger = #"""
    {"subject":"acct:derek@derekhanson.blog","aliases":["https:\/\/derekhanson.blog\/?author=0","https:\/\/derekhanson.blog","https:\/\/derekhanson.blog\/"],"links":[{"rel":"self","type":"application\/activity+json","href":"https:\/\/derekhanson.blog\/?author=0"},{"rel":"http:\/\/webfinger.net\/rel\/profile-page","type":"text\/html","href":"https:\/\/derekhanson.blog\/?author=0"},{"rel":"http:\/\/ostatus.org\/schema\/1.0\/subscribe","template":"https:\/\/derekhanson.blog\/wp-json\/activitypub\/1.0\/interactions?uri={uri}"},{"rel":"https:\/\/w3id.org\/fep\/3b86\/Create","template":"https:\/\/derekhanson.blog\/wp-json\/activitypub\/1.0\/interactions?uri={inReplyTo}&intent=create"},{"rel":"https:\/\/w3id.org\/fep\/3b86\/Follow","template":"https:\/\/derekhanson.blog\/wp-json\/activitypub\/1.0\/interactions?uri={object}&intent=follow"}]}
    """#

    /// `GET https://derekhanson.blog/?author=0` with `Accept: application/activity+json`, 200, trimmed.
    static let derekActor = #"""
    {"@context":["https://www.w3.org/ns/activitystreams"],"id":"https://derekhanson.blog/?author=0","type":"Person","name":"Derek Hanson","icon":{"type":"Image","url":"https://i0.wp.com/derekhanson.blog/wp-content/uploads/2026/09/cropped-derek-sepia-profile-image.png?fit=512%2C512&ssl=1"},"url":"https://derekhanson.blog","preferredUsername":"derek","inbox":"https://derekhanson.blog/wp-json/activitypub/1.0/actors/0/inbox","outbox":"https://derekhanson.blog/wp-json/activitypub/1.0/actors/0/outbox","manuallyApprovesFollowers":false,"webfinger":"derek@derekhanson.blog"}
    """#

    /// `GET https://derekhanson.blog/`, 200 `text/html`, head tags only. The site answers HTML
    /// even when asked for `application/activity+json`, and has no ActivityPub `<link>` on the home page.
    static let derekHome = #"""
    <!DOCTYPE html>
    <html lang="en-US">
    <head>
    <meta charset="UTF-8" />
    <title>Derek Hanson | Writing, WordPress, and AI</title>
    <link rel="alternate" type="application/rss+xml" title="Derek Hanson &raquo; Feed" href="https://derekhanson.blog/feed/" />
    <link rel="alternate" type="application/rss+xml" title="Derek Hanson &raquo; Comments Feed" href="https://derekhanson.blog/comments/feed/" />
    <link rel="alternate" title="JSON" type="application/json" href="https://derekhanson.blog/wp-json/wp/v2/pages/2" />
    <meta property="fediverse:creator" name="fediverse:creator" content="derek@derekhanson.blog" />
    <meta property="og:title" content="Derek Hanson | Writing, WordPress, and AI" />
    <meta property="og:site_name" content="Derek Hanson" />
    <link rel="icon" href="https://i0.wp.com/derekhanson.blog/wp-content/uploads/2026/09/cropped-derek-sepia-profile-image.png?fit=32%2C32&#038;ssl=1" sizes="32x32" />
    <link rel="apple-touch-icon" href="https://i0.wp.com/derekhanson.blog/wp-content/uploads/2026/09/cropped-derek-sepia-profile-image.png?fit=180%2C180&#038;ssl=1" />
    </head>
    <body></body>
    </html>
    """#

    // MARK: crixu.blog (authors only, no blog actor)

    /// Both site WebFinger lookups (`acct:crixu.blog@crixu.blog` and `resource=https://crixu.blog/`), 404, verbatim.
    static let crixuWebFinger404 = #"""
    {"type":"about:blank","title":"activitypub_user_not_found","detail":"Actor not found","status":404,"metadata":{"code":"activitypub_user_not_found","message":"Actor not found","data":{"status":404}}}
    """#

    /// `GET https://crixu.blog/.well-known/webfinger?resource=acct:crixu4491@crixu.blog`, 200, verbatim.
    static let crixuAuthorWebFinger = #"""
    {"subject":"acct:crixu4491@crixu.blog","aliases":["https:\/\/crixu.blog\/?author=118291525","https:\/\/crixu.blog\/author\/crixu4491\/","https:\/\/crixu.blog\/@crixu4491"],"links":[{"rel":"self","type":"application\/activity+json","href":"https:\/\/crixu.blog\/?author=118291525"},{"rel":"http:\/\/webfinger.net\/rel\/profile-page","type":"text\/html","href":"https:\/\/crixu.blog\/?author=118291525"},{"rel":"http:\/\/ostatus.org\/schema\/1.0\/subscribe","template":"https:\/\/crixu.blog\/wp-json\/activitypub\/1.0\/interactions?uri={uri}"},{"rel":"https:\/\/w3id.org\/fep\/3b86\/Create","template":"https:\/\/crixu.blog\/wp-json\/activitypub\/1.0\/interactions?uri={inReplyTo}&intent=create"},{"rel":"https:\/\/w3id.org\/fep\/3b86\/Follow","template":"https:\/\/crixu.blog\/wp-json\/activitypub\/1.0\/interactions?uri={object}&intent=follow"}]}
    """#

    /// `GET https://crixu.blog/`, 200 `text/html` whatever the `Accept`, head tags only.
    static let crixuHome = #"""
    <!DOCTYPE html>
    <html lang="en-US">
    <head>
    <meta charset="UTF-8" />
    <title>Crixus Blog  &#8211; A wild Lucas appeared</title>
    <link rel="alternate" type="application/rss+xml" title="Crixus Blog  &raquo; Feed" href="https://crixu.blog/feed/" />
    <link rel="alternate" type="application/rss+xml" title="Crixus Blog  &raquo; Comments Feed" href="https://crixu.blog/comments/feed/" />
    <meta property="og:title" content="Crixus Blog " />
    <meta property="og:site_name" content="Crixus Blog " />
    <link rel="icon" href="https://s0.wp.com/i/webclip.png" sizes="32x32" />
    <link rel="apple-touch-icon" href="https://s0.wp.com/i/webclip.png" />
    </head>
    <body></body>
    </html>
    """#

    /// `GET https://crixu.blog/feed/`, 200 `application/rss+xml`, first three items with their main tags.
    static let crixuFeed = #"""
    <?xml version="1.0" encoding="UTF-8"?><rss version="2.0" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:atom="http://www.w3.org/2005/Atom">
    <channel>
    	<title>Crixus Blog </title>
    	<atom:link href="https://crixu.blog/feed/" rel="self" type="application/rss+xml" />
    	<link>https://crixu.blog</link>
    	<description>A wild Lucas appeared</description>
    	<image>
    	<url>https://s0.wp.com/i/webclip.png</url>
    	<title>Crixus Blog </title>
    	<link>https://crixu.blog</link>
    	</image>
    	<item>
    		<title>Rebuild to learn?</title>
    		<link>https://crixu.blog/2026/12/07/rebuild-to-learn/</link>
    		<dc:creator><![CDATA[Lucas Radke]]></dc:creator>
    		<pubDate>Mon, 07 Dec 2026 16:59:58 +0000</pubDate>
    		<guid isPermaLink="false">https://crixu.blog/?p=777</guid>
    	</item>
    	<item>
    		<title>What’s the most important lesson a failure has ever taught you about yourself?</title>
    		<link>https://crixu.blog/2026/12/06/whats-the-most-important-lesson-a-failure-has-ever-taught-you-about-yourself/</link>
    		<dc:creator><![CDATA[Lucas Radke]]></dc:creator>
    		<pubDate>Sun, 06 Dec 2026 06:43:18 +0000</pubDate>
    		<guid isPermaLink="false">https://crixu.blog/2026/12/06/whats-the-most-important-lesson-a-failure-has-ever-taught-you-about-yourself/</guid>
    	</item>
    	<item>
    		<title>The blog got a notebook (and a few new tricks)</title>
    		<link>https://crixu.blog/2026/12/04/the-blog-got-a-notebook-and-a-few-new-tricks/</link>
    		<dc:creator><![CDATA[Lucas Radke]]></dc:creator>
    		<pubDate>Fri, 04 Dec 2026 15:12:49 +0000</pubDate>
    		<guid isPermaLink="false">https://crixu.blog/?p=744</guid>
    	</item>
    </channel>
    </rss>
    """#

    static let crixuPost1URL = "https://crixu.blog/2026/12/07/rebuild-to-learn/"
    static let crixuPost2URL = "https://crixu.blog/2026/12/06/whats-the-most-important-lesson-a-failure-has-ever-taught-you-about-yourself/"
    static let crixuPost3URL = "https://crixu.blog/2026/12/04/the-blog-got-a-notebook-and-a-few-new-tricks/"

    /// Each post with `Accept: application/activity+json`, 200, trimmed to the main fields.
    static let crixuPost1 = #"""
    {"@context":["https://www.w3.org/ns/activitystreams"],"id":"https://crixu.blog/?p=777","type":"Note","attributedTo":"https://crixu.blog/?author=118291525","url":"https://crixu.blog/2026/12/07/rebuild-to-learn/","published":"2026-12-07T16:59:58Z"}
    """#
    static let crixuPost2 = #"""
    {"@context":["https://www.w3.org/ns/activitystreams"],"id":"https://crixu.blog/?p=764","type":"Note","attributedTo":"https://crixu.blog/?author=118291525","url":"https://crixu.blog/2026/12/06/whats-the-most-important-lesson-a-failure-has-ever-taught-you-about-yourself/","published":"2026-12-06T06:43:18Z"}
    """#
    static let crixuPost3 = #"""
    {"@context":["https://www.w3.org/ns/activitystreams"],"id":"https://crixu.blog/?p=744","type":"Note","attributedTo":"https://crixu.blog/?author=118291525","url":"https://crixu.blog/2026/12/04/the-blog-got-a-notebook-and-a-few-new-tricks/","published":"2026-12-04T15:12:49Z"}
    """#

    /// `GET https://crixu.blog/?author=118291525` with `Accept: application/activity+json`, 200, trimmed.
    static let crixuActor = #"""
    {"@context":["https://www.w3.org/ns/activitystreams"],"id":"https://crixu.blog/?author=118291525","type":"Person","name":"Lucas Radke","icon":{"type":"Image","url":"https://secure.gravatar.com/avatar/9ec9b20b4afbb5da5163c8bb1bc7500ca7fe6196722d26b026a387a2c9262e26?s=120&d=identicon&r=g"},"url":"https://crixu.blog/author/crixu4491/","preferredUsername":"crixu4491","inbox":"https://crixu.blog/wp-json/activitypub/1.0/actors/118291525/inbox","manuallyApprovesFollowers":false,"webfinger":"crixu4491@crixu.blog"}
    """#

    // MARK: Synthetic

    /// Synthetic: a post written by two people, with `attributedTo` mixing a string and an object.
    static let twoAuthorPost = #"""
    {"@context":"https://www.w3.org/ns/activitystreams","id":"https://duo.example/?p=1","type":"Article",
     "attributedTo":["https://duo.example/@ana",{"type":"Person","id":"https://duo.example/@ben"}]}
    """#
    static let anaActor = #"""
    {"id":"https://duo.example/@ana","type":"Person","name":"Ana","preferredUsername":"ana","icon":"https://duo.example/ana.png"}
    """#
    static let benActor = #"""
    {"id":"https://duo.example/@ben","type":["Person"],"name":"Ben","preferredUsername":"ben","webfinger":"acct:ben@duo.example"}
    """#

    /// Synthetic: a home page with an Atom feed and no fediverse account.
    static let feedOnlyHome = #"""
    <html><head><title>Quiet &amp; Calm</title>
    <link rel="alternate" type="application/atom+xml" href="/feed.atom">
    <link rel="icon" href="/favicon.ico">
    </head><body></body></html>
    """#
    static let feedOnlyAtom = #"""
    <?xml version="1.0" encoding="utf-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom"><title>Quiet</title>
    <entry><title>One</title><link rel="alternate" href="https://quiet.example/one"/></entry>
    <entry><title>Two</title><link href="https://quiet.example/two"/></entry>
    </feed>
    """#

    /// Synthetic: a plain page with no feed and no account.
    static let plainHome = #"""
    <html><head><title>Just a page</title></head><body>Hello</body></html>
    """#
}
