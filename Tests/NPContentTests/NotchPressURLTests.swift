import Foundation
import NPCore
import Testing
@testable import NPContent

@Suite struct NotchPressURLTests {
    static let parseCases: [(String, IncomingCommand?)] = [
        ("notchpress://open", .open),
        ("NotchPress://OPEN", .open),
        ("notchpress:open", .open),
        ("notchpress://new", .newPost(NewPostRequest())),
        ("notchpress://new?format=link&url=https%3A%2F%2Fexample.com%2Fa%3Fb%3D1%26c%3D2&title=Hello%20%26%20bye&site=example.com&tags=a,%20b%20c,,d",
         .newPost(NewPostRequest(format: .link, url: URL(string: "https://example.com/a?b=1&c=2"), title: "Hello & bye", site: "example.com", tags: ["a", "b c", "d"]))),
        ("notchpress://new?text=Line%20one%0ALine%20two%20%F0%9F%8E%89", .newPost(NewPostRequest(text: "Line one\nLine two 🎉"))),
        ("notchpress://new?text=a+b", .newPost(NewPostRequest(text: "a+b"))),
        ("notchpress://new?format=Gallery", .newPost(NewPostRequest(format: .gallery))),
        ("notchpress://new?format=bogus&text=x", .newPost(NewPostRequest(text: "x"))),
        ("notchpress://new?url=javascript:alert(1)", .newPost(NewPostRequest())),
        ("notchpress://new?url=file:///etc/passwd", .newPost(NewPostRequest())),
        ("notchpress://new?TEXT=upper", .newPost(NewPostRequest(text: "upper"))),
        ("notchpress://new?text=first&text=second", .newPost(NewPostRequest(text: "first"))),
        ("notchpress://quote?text=To%20be&url=https://example.com/hamlet&title=Hamlet",
         .quote(QuoteRequest(text: "To be", url: URL(string: "https://example.com/hamlet"), title: "Hamlet"))),
        ("notchpress://quote", nil),
        ("notchpress://quote?text=%20%20", nil),
        ("notchpress://shot?site=https%3A%2F%2Fexample.com&media_id=42&url=https%3A%2F%2Fexample.com%2Fwp-content%2Fuploads%2Fs.png&path=%2FUsers%2Fme%2FDesktop%2FShot%201.png&kind=image&width=1440&height=900",
         .shot(ShotHandoff(site: "https://example.com", mediaID: 42, mediaURL: URL(string: "https://example.com/wp-content/uploads/s.png"),
                           localFile: URL(fileURLWithPath: "/Users/me/Desktop/Shot 1.png"), kind: .image, width: 1440, height: 900))),
        ("notchpress://shot?path=/tmp/rec.mov&kind=recording", .shot(ShotHandoff(localFile: URL(fileURLWithPath: "/tmp/rec.mov"), kind: .recording))),
        ("notchpress://shot?path=file:///tmp/a.png", .shot(ShotHandoff(localFile: URL(fileURLWithPath: "/tmp/a.png")))),
        ("notchpress://shot?site=example.com&media_id=42&url=https://example.com/s.png",
         .shot(ShotHandoff(site: "example.com", mediaID: 42, mediaURL: URL(string: "https://example.com/s.png")))),
        ("notchpress://shot?media_id=42", nil),
        ("notchpress://shot?media_id=abc&url=https://e.com/a.png", nil),
        ("notchpress://shot?path=relative/a.png", nil),
        ("notchpress://shot?path=/tmp/a.png&kind=gif", nil),
        ("notchpress://shot?path=/tmp/a.png&width=-5&height=abc", .shot(ShotHandoff(localFile: URL(fileURLWithPath: "/tmp/a.png")))),
        ("notchpress://follow?url=https%3A%2F%2Fexample.blog", .follow(FollowRequest(url: URL(string: "https://example.blog")))),
        ("notchpress://follow?url=https%3A%2F%2Fexample.blog%2F2026%2F12%2Fpost%2F%3Fa%3D1%26b%3D2",
         .follow(FollowRequest(url: URL(string: "https://example.blog/2026/12/post/?a=1&b=2")))),
        ("notchpress://follow?url=http://example.blog/feed/", .follow(FollowRequest(url: URL(string: "http://example.blog/feed/")))),
        ("notchpress://follow?url=javascript:alert(1)", .follow(FollowRequest())),
        ("notchpress://follow?url=file:///etc/passwd", .follow(FollowRequest())),
        ("notchpress://follow?url=https:", .follow(FollowRequest())),
        ("notchpress://follow", .follow(FollowRequest())),
        ("notchpress:follow", .follow(FollowRequest())),
        ("notchpress://FOLLOW?URL=https://example.blog", .follow(FollowRequest(url: URL(string: "https://example.blog")))),
        ("notchpress://follow/extra", nil),
        ("notchpress://oauth/callback?code=abc&state=xyz", .oauthCallback(URL(string: "notchpress://oauth/callback?code=abc&state=xyz")!)),
        ("notchpress://auth/app-password?site_url=https://e.com&user_login=me&password=x", .appPasswordCallback(URL(string: "notchpress://auth/app-password?site_url=https://e.com&user_login=me&password=x")!)),
        ("notchpress://oauth", nil),
        ("notchpress://oauth/other", nil),
        ("notchpress://new/extra", nil),
        ("notchpress://delete-everything", nil),
        ("notchpress://", nil),
        ("https://new?text=x", nil),
        ("other://open", nil),
    ]

    @Test(arguments: parseCases)
    func parse(_ raw: String, _ expected: IncomingCommand?) throws {
        let url = try #require(URL(string: raw))
        #expect(NotchPressURL.parse(url) == expected)
    }

    static let builtCommands: [IncomingCommand] = [
        .open,
        .newPost(NewPostRequest()),
        .newPost(NewPostRequest(format: .quote, text: "a+b & c=d?e#f\nline 🎉 100%", url: URL(string: "https://e.com/?x=1&y=2"),
                                title: "T & T", site: "https://e.com/blog", tags: ["one", "two words"])),
        .quote(QuoteRequest(text: "Quoted \"text\"", url: URL(string: "https://e.com"), title: "Source")),
        .shot(ShotHandoff(site: "e.com", mediaID: 7, mediaURL: URL(string: "https://e.com/a.png"),
                          localFile: URL(fileURLWithPath: "/Users/me/Pictures/My Shot #1.png"), kind: .recording, width: 10, height: 20)),
        .shot(ShotHandoff(localFile: URL(fileURLWithPath: "/tmp/x.png"))),
        .follow(FollowRequest()),
        .follow(FollowRequest(url: URL(string: "https://example.blog"))),
        .follow(FollowRequest(url: URL(string: "https://example.blog/2026/12/a-post/?a=1&b=2+3#c"))),
        .oauthCallback(URL(string: "notchpress://oauth/callback?code=1")!),
        .appPasswordCallback(URL(string: "notchpress://auth/app-password?success=false")!),
    ]

    @Test(arguments: builtCommands)
    func builderRoundTrips(_ command: IncomingCommand) {
        let url = NotchPressURL.url(for: command)
        #expect(url.scheme == "notchpress")
        #expect(NotchPressURL.parse(url) == command)
    }

    @Test func builderEncodesPlus() {
        let url = NotchPressURL.url(for: .newPost(NewPostRequest(text: "1+1")))
        #expect(url.absoluteString == "notchpress://new?text=1%2B1")
    }

    @Test func siteMatching() {
        let a = Site(name: "A", url: URL(string: "https://www.example.com")!, kind: .selfHosted)
        let b = Site(name: "B", url: URL(string: "https://other.org/blog/")!, kind: .selfHosted)
        let c = Site(name: "C", url: URL(string: "https://other.org/")!, kind: .selfHosted)
        let sites = [a, b, c]
        #expect(NotchPressURL.site(matching: "example.com", in: sites) == a)
        #expect(NotchPressURL.site(matching: "https://EXAMPLE.com/", in: sites) == a)
        #expect(NotchPressURL.site(matching: "https://other.org/blog/", in: sites) == b)
        #expect(NotchPressURL.site(matching: "https://other.org/", in: sites) == c)
        #expect(NotchPressURL.site(matching: "nowhere.net", in: sites) == nil)
    }
}
