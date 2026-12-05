// End-to-end checks against a real WordPress site, such as a local Studio site.
//
// Skipped unless these are set:
//   NP_E2E_SITE       the site address, e.g. http://localhost:8881
//   NP_E2E_USER       a user who can publish
//   NP_E2E_PASS_FILE  path to a file holding an application password for that user
//
// Every post and upload the tests make is deleted again at the end.

import CoreGraphics
import Foundation
import ImageIO
import NPAuth
import NPContent
import NPCore
import NPWordPress
import Testing
import UniformTypeIdentifiers

private struct Live {
    let site: Site
    let client: WordPressClient

    static func make() async throws -> Live? {
        let env = ProcessInfo.processInfo.environment
        guard let address = env["NP_E2E_SITE"], let user = env["NP_E2E_USER"], let file = env["NP_E2E_PASS_FILE"],
              let password = try? String(contentsOfFile: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let flow = ApplicationPasswordFlow()
        let discovered = try await flow.discover(address)
        let verified = try await flow.verify(apiRoot: discovered.apiRoot, username: user, password: password)
        #expect(verified.canPublish)
        var site = flow.makeSite(from: discovered, username: user)
        let credential = SiteCredential.applicationPassword(username: user, password: password)
        site.capabilities = try await WordPressClient(site: site, credential: credential).discoverCapabilities()
        return Live(site: site, client: WordPressClient(site: site, credential: credential))
    }

    func send(_ draft: Draft, terms: [String: [Int]] = [:]) async throws -> RemotePost {
        let content = BlockSerializer.content(for: draft, site: site)
        let payload = PostPayloadBuilder.payload(for: draft, site: site, content: content, termIDs: terms, featuredMediaID: nil)
        return try await client.createPost(payload)
    }
}

private func makePNG() throws -> URL {
    let context = CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: 0.22, green: 0.35, blue: 0.91, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("notchpress-e2e-\(UUID().uuidString).png")
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, context.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
    return url
}

@Test func liveSiteRoundTrip() async throws {
    guard let live = try await Live.make() else { return }
    let caps = live.site.capabilities
    #expect(caps.canPublish)
    #expect(caps.taxonomies.contains { $0.slug == "post_tag" })
    #expect(caps.taxonomies.contains { $0.slug == "category" })
    print("E2E capabilities: formats=\(caps.postFormats.map(\.rawValue)) taxonomies=\(caps.taxonomies.map(\.slug)) jetpack=\(caps.hasJetpack) social=\(caps.hasJetpackSocial) newsletter=\(caps.hasNewsletter) activitypub=\(caps.hasActivityPub) meta=\(caps.metaFields.map(\.key)) tz=\(caps.timezoneIdentifier ?? String(caps.gmtOffsetHours))")

    var made: [Int] = []
    do {
        // A status post with a new tag.
        let tags = caps.taxonomies.first { $0.slug == "post_tag" }!
        let term = try await live.client.createTerm(in: tags, name: "notchpress-e2e")
        let again = try await live.client.createTerm(in: tags, name: "notchpress-e2e")
        #expect(term.id == again.id)

        var status = Draft(siteID: live.site.id, format: .status)
        status.body = "Hello from the NotchPress tests.\n\nSecond paragraph with **bold** and a [link](https://wordpress.org)."
        status.intent = .draft
        let post = try await live.send(status, terms: ["post_tag": [term.id]])
        made.append(post.id)
        #expect(post.status == "draft")
        #expect(post.termIDs["post_tag"] == [term.id])
        if caps.postFormats.contains(.status) { #expect(post.format == .status) }

        // What comes back reads into the same draft fields.
        let fetched = try await live.client.post(id: post.id)
        let read = BlockReader.read(fetched.rawContent, format: .status)
        #expect(read.isLossless)
        #expect(read.body == status.body)

        // Update it.
        status.body = "Edited."
        let updatePayload = PostPayloadBuilder.payload(for: status, site: live.site, content: BlockSerializer.content(for: status, site: live.site), termIDs: [:], featuredMediaID: nil)
        let updated = try await live.client.updatePost(id: post.id, updatePayload)
        #expect(updated.rawContent.contains("Edited."))

        // Scheduling.
        var scheduled = Draft(siteID: live.site.id, format: .standard)
        scheduled.title = "NotchPress scheduled test"
        scheduled.body = "Goes out later."
        let when = Date().addingTimeInterval(86_400 * 3)
        scheduled.intent = .schedule(when)
        let future = try await live.send(scheduled)
        made.append(future.id)
        #expect(future.status == "future")
        if let date = future.date { #expect(abs(date.timeIntervalSince(when)) < 120) }
        let listed = try await live.client.posts(statuses: ["future"], perPage: 10, search: nil)
        #expect(listed.contains { $0.id == future.id })

        // An image upload and an image post.
        let png = try makePNG()
        let progress = ProgressBox()
        let media = try await live.client.uploadMedia(fileURL: png, filename: "notchpress-e2e.png", mimeType: "image/png", alt: "A blue rectangle", caption: "Test caption") { progress.set($0) }
        #expect(progress.value == 1)
        #expect(media.mimeType == "image/png")
        var image = Draft(siteID: live.site.id, format: .image)
        image.media = [MediaAttachment(kind: .image, filename: "notchpress-e2e.png", mimeType: "image/png", remoteID: media.id, remoteURL: media.sourceURL,
                                       remoteSiteID: live.site.id, alt: "A blue rectangle", caption: "Test caption", width: 64, height: 48, state: .uploaded)]
        image.body = "With a note."
        image.intent = .draft
        let imagePost = try await live.send(image)
        made.append(imagePost.id)
        #expect(imagePost.rawContent.contains("wp-image-\(media.id)"))
        print("E2E image markup:\n\(imagePost.rawContent)")

        // Link and quote posts.
        var link = Draft(siteID: live.site.id, format: .link)
        link.linkURL = URL(string: "https://wordpress.org/news/?a=1&b=2")
        link.body = "Worth a read."
        link.intent = .draft
        let linkPost = try await live.send(link)
        made.append(linkPost.id)
        #expect(BlockReader.read(linkPost.rawContent, format: .link).linkURL == link.linkURL)

        var quote = Draft(siteID: live.site.id, format: .quote)
        quote.body = "Simple things should be simple."
        quote.quoteCitation = "Alan Kay"
        quote.intent = .draft
        let quotePost = try await live.send(quote)
        made.append(quotePost.id)
        print("E2E quote markup:\n\(quotePost.rawContent)\nE2E link markup:\n\(linkPost.rawContent)")
    } catch {
        for id in made { try? await live.client.trashPost(id: id) }
        throw error
    }
    for id in made { try await live.client.trashPost(id: id) }
}

private final class ProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = 0.0
    var value: Double { lock.withLock { stored } }
    func set(_ v: Double) { lock.withLock { stored = max(stored, v) } }
}
