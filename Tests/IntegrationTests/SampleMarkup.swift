// Writes one sample of every kind of markup the serializer makes, for checking in a real block editor.
// Runs only when NP_DUMP_MARKUP is set to a file path.

import Foundation
import NPContent
import NPCore
import Testing

@Test func dumpSampleMarkup() throws {
    guard let path = ProcessInfo.processInfo.environment["NP_DUMP_MARKUP"] else { return }
    var caps = SiteCapabilities()
    caps.postFormats = PostFormat.allCases
    caps.hasVideoPress = false
    let site = Site(name: "Sample", url: URL(string: "https://example.com")!, kind: .selfHosted, capabilities: caps)
    func image(_ id: Int, alt: String = "Alt \"quoted\" & more", caption: String = "") -> MediaAttachment {
        MediaAttachment(kind: .image, filename: "a\(id).png", mimeType: "image/png", remoteID: id, remoteURL: URL(string: "https://example.com/wp-content/uploads/a\(id).png"),
                        remoteSiteID: site.id, alt: alt, caption: caption, width: 800, height: 600, state: .uploaded)
    }
    var out: [String] = []

    var standard = Draft(siteID: site.id, format: .standard)
    standard.body = """
    # Heading one

    ## Heading two

    A paragraph with **bold**, _italic_, `code`, a [link](https://example.com/?a=1&b=2), and a bare https://wordpress.org link.
    Second line of the same paragraph.

    - First item
    - Second item with **bold**

    1. One
    2. Two

    > A quoted line -- with dashes
    > and a second line.

    ```
    <?php echo "code & <tags>"; [shortcode]
    ```

    ---

    https://www.youtube.com/watch?v=dQw4w9WgXcQ

    Emoji 🎉 and <angle> brackets.
    """
    out.append(BlockSerializer.content(for: standard, site: site))

    var gallery = Draft(siteID: site.id, format: .gallery)
    gallery.media = [image(11, caption: "First -- caption"), image(12), image(13, alt: "")]
    gallery.body = "Gallery caption text."
    out.append(BlockSerializer.content(for: gallery, site: site))

    var single = Draft(siteID: site.id, format: .image)
    single.media = [image(21, caption: "A <b>caption</b> & more")]
    out.append(BlockSerializer.content(for: single, site: site))

    var video = Draft(siteID: site.id, format: .video)
    video.media = [MediaAttachment(kind: .video, filename: "v.mp4", mimeType: "video/mp4", remoteID: 31, remoteURL: URL(string: "https://example.com/wp-content/uploads/v.mp4"), remoteSiteID: site.id, caption: "Video caption", state: .uploaded)]
    video.body = "About the video."
    out.append(BlockSerializer.content(for: video, site: site))

    var audio = Draft(siteID: site.id, format: .audio)
    audio.media = [MediaAttachment(kind: .audio, filename: "a.mp3", mimeType: "audio/mpeg", remoteID: 41, remoteURL: URL(string: "https://example.com/wp-content/uploads/a.mp3"), remoteSiteID: site.id, state: .uploaded)]
    out.append(BlockSerializer.content(for: audio, site: site))

    var link = Draft(siteID: site.id, format: .link)
    link.linkURL = URL(string: "https://wordpress.org/news/?a=1&b=2")
    link.linkAsEmbed = true
    link.body = "A note."
    out.append(BlockSerializer.content(for: link, site: site))

    var quote = Draft(siteID: site.id, format: .quote)
    quote.body = "First quoted paragraph.\n\nSecond quoted paragraph."
    quote.quoteCitation = "Someone & Co."
    out.append(BlockSerializer.content(for: quote, site: site))

    caps.hasVideoPress = true
    let vpSite = Site(name: "VP", url: URL(string: "https://example.com")!, kind: .wpcom, wpcomSiteID: 1, capabilities: caps)
    var vp = Draft(siteID: vpSite.id, format: .video)
    vp.media = [MediaAttachment(kind: .video, filename: "v.mp4", mimeType: "video/mp4", remoteID: 51, remoteURL: URL(string: "https://videos.files.wordpress.com/AbCdEfGh/v.mp4"), remoteSiteID: vpSite.id, videoPressGUID: "AbCdEfGh", state: .uploaded)]
    let vpMarkup = BlockSerializer.content(for: vp, site: vpSite)

    try out.joined(separator: "\n\n").write(toFile: path, atomically: true, encoding: .utf8)
    try vpMarkup.write(toFile: path + ".videopress", atomically: true, encoding: .utf8)
}
