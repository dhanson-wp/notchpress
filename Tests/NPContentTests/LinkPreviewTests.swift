import Foundation
import NPCore
import Testing
@testable import NPContent

/// Serves canned responses by URL so no test touches the network.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    struct Response: Sendable {
        var status = 200
        var headers: [String: String] = ["Content-Type": "text/html; charset=utf-8"]
        var body = Data()
        var redirectTo: URL?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var responses: [String: Response] = [:]
    nonisolated(unsafe) private static var requests: [String: URLRequest] = [:]

    static func register(_ url: String, _ response: Response) {
        lock.withLock { responses[url] = response }
    }

    static func lastRequest(_ url: String) -> URLRequest? { lock.withLock { requests[url] } }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let key = request.url!.absoluteString
        let stub = Self.lock.withLock { () -> Response? in
            Self.requests[key] = request
            return Self.responses[key]
        }
        guard let stub else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        if let target = stub.redirectTo {
            let r = HTTPURLResponse(url: request.url!, statusCode: 301, httpVersion: "HTTP/1.1", headerFields: ["Location": target.absoluteString])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: r)
            return
        }
        let r = HTTPURLResponse(url: request.url!, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: stub.headers)!
        client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite struct LinkPreviewTests {
    let fetcher = LinkPreviewFetcher(session: StubProtocol.session())

    func serve(_ url: String, html: String, contentType: String = "text/html; charset=utf-8", status: Int = 200) {
        StubProtocol.register(url, .init(status: status, headers: ["Content-Type": contentType], body: Data(html.utf8)))
    }

    @Test func openGraph() async throws {
        let url = "https://og.test/article"
        serve(url, html: """
        <!doctype html><html><head>
        <title>Fallback title</title>
        <meta property="og:title" content="  The   &quot;Real&quot; Title &amp; more ">
        <meta property="og:description" content="A description&#8212;with an em dash &#x1F389;">
        <meta property="og:image" content="/images/cover.jpg">
        <meta property="og:site_name" content="OG Site">
        <link rel="apple-touch-icon" href="/apple.png">
        <link rel="icon" href="/favicon.ico">
        </head><body></body></html>
        """)
        let p = try await fetcher.preview(for: URL(string: url)!)
        #expect(p.url.absoluteString == url)
        #expect(p.title == "The \"Real\" Title & more")
        #expect(p.summary == "A description\u{2014}with an em dash 🎉")
        #expect(p.imageURL?.absoluteString == "https://og.test/images/cover.jpg")
        #expect(p.siteName == "OG Site")
        #expect(p.iconURL?.absoluteString == "https://og.test/apple.png")

        let req = try #require(StubProtocol.lastRequest(url))
        #expect(req.value(forHTTPHeaderField: "User-Agent")?.contains("Mozilla/5.0") == true)
        #expect(req.value(forHTTPHeaderField: "Accept")?.contains("text/html") == true)
        #expect(req.timeoutInterval == 10)
    }

    @Test func twitterFallbacks() async throws {
        let url = "https://tw.test/p"
        serve(url, html: """
        <html><head>
        <meta name="twitter:title" content="Tweet title">
        <meta name='twitter:description' content='Single quoted'>
        <meta name=twitter:image content=https://cdn.tw.test/i.png>
        <link rel="shortcut icon" href="icon.png">
        </head></html>
        """)
        let p = try await fetcher.preview(for: URL(string: url)!)
        #expect(p.title == "Tweet title")
        #expect(p.summary == "Single quoted")
        #expect(p.imageURL?.absoluteString == "https://cdn.tw.test/i.png")
        #expect(p.iconURL?.absoluteString == "https://tw.test/icon.png")
        #expect(p.siteName == "tw.test")
    }

    @Test func plainHTMLFallbacks() async throws {
        let url = "https://www.plain.test/dir/page.html"
        serve(url, html: """
        <html><head><base href="https://static.plain.test/assets/">
        <TITLE>
           Plain   page
           title
        </TITLE>
        <META NAME="Description" CONTENT="Meta description">
        <!-- <meta property="og:title" content="commented out"> -->
        <script>var s = '<meta property="og:title" content="in script">';</script>
        <link href="fav.png" rel="icon" sizes="32x32">
        </head></html>
        """)
        let p = try await fetcher.preview(for: URL(string: url)!)
        #expect(p.title == "Plain page title")
        #expect(p.summary == "Meta description")
        #expect(p.iconURL?.absoluteString == "https://static.plain.test/assets/fav.png")
        #expect(p.siteName == "plain.test")
        #expect(p.imageURL == nil)
    }

    @Test func noMetadataNeverThrows() async throws {
        let url = "https://empty.test/"
        serve(url, html: "<html><body>Nothing here</body></html>")
        let p = try await fetcher.preview(for: URL(string: url)!)
        #expect(p == LinkPreview(url: URL(string: url)!, siteName: "empty.test"))
    }

    @Test func emptyBodyNeverThrows() async throws {
        let url = "https://blank.test/"
        serve(url, html: "")
        let p = try await fetcher.preview(for: URL(string: url)!)
        #expect(p.title == nil)
        #expect(p.siteName == "blank.test")
    }

    @Test func charsetFromHeader() async throws {
        let url = "https://latin.test/"
        let html = "<html><head><title>Caf\u{e9} cr\u{e8}me</title></head></html>"
        StubProtocol.register(url, .init(headers: ["Content-Type": "text/html; charset=ISO-8859-1"], body: html.data(using: .isoLatin1)!))
        let p = try await fetcher.preview(for: URL(string: url)!)
        #expect(p.title == "Café crème")
    }

    @Test func charsetFromMetaTag() async throws {
        let url = "https://sjis.test/"
        let html = "<html><head><meta charset=\"shift_jis\"><title>日本語のタイトル</title></head></html>"
        StubProtocol.register(url, .init(headers: ["Content-Type": "text/html"], body: html.data(using: .shiftJIS)!))
        let p = try await fetcher.preview(for: URL(string: url)!)
        #expect(p.title == "日本語のタイトル")
    }

    @Test func readsAtMostHalfAMegabyte() async throws {
        let url = "https://big.test/"
        let filler = String(repeating: "<p>filler</p>", count: 60_000) // ~780 KB
        serve(url, html: "<html><head><title>Big</title></head><body>\(filler)<meta property=\"og:title\" content=\"Too late\"></body></html>")
        let p = try await fetcher.preview(for: URL(string: url)!)
        #expect(p.title == "Big")
    }

    @Test func followsRedirectsAndResolvesAgainstFinalURL() async throws {
        let start = "https://short.test/x"
        let final = "https://final.test/deep/page"
        StubProtocol.register(start, .init(redirectTo: URL(string: final)!))
        serve(final, html: "<meta property=\"og:image\" content=\"../img.png\"><title>Final</title>")
        let p = try await fetcher.preview(for: URL(string: start)!)
        #expect(p.url.absoluteString == start)
        #expect(p.title == "Final")
        #expect(p.imageURL?.absoluteString == "https://final.test/img.png")
    }

    @Test func imageResponse() async throws {
        let url = "https://img.test/photo.jpg"
        StubProtocol.register(url, .init(headers: ["Content-Type": "image/jpeg"], body: Data([0xFF, 0xD8, 0xFF])))
        let p = try await fetcher.preview(for: URL(string: url)!)
        #expect(p.imageURL?.absoluteString == url)
    }

    @Test func httpErrorThrows() async {
        let url = "https://missing.test/"
        serve(url, html: "Not found", status: 404)
        await #expect(throws: LinkPreviewError.httpStatus(404)) {
            _ = try await fetcher.preview(for: URL(string: url)!)
        }
    }

    @Test(arguments: ["ftp://example.com/file", "file:///etc/passwd", "mailto:a@b.c", "javascript:alert(1)"])
    func rejectsNonHTTP(_ url: String) async {
        await #expect(throws: LinkPreviewError.unsupportedScheme) {
            _ = try await fetcher.preview(for: URL(string: url)!)
        }
    }

    @Test func ignoresNonHTTPImageURLs() {
        let p = HTMLMetadata.preview(html: "<meta property=\"og:image\" content=\"data:image/png;base64,AAA\"><link rel=icon href=\"javascript:x\">",
                                     requestedURL: URL(string: "https://a.test")!, baseURL: URL(string: "https://a.test")!)
        #expect(p.imageURL == nil)
        #expect(p.iconURL == nil)
    }
}
