import Foundation
import Testing
@testable import NPAuth

@Suite struct LoopbackCallbackServerTests {
    private func plainSession() -> URLSession {
        URLSession(configuration: .ephemeral)
    }

    @Test func receivesCallback() async throws {
        let server = LoopbackCallbackServer(port: 0, path: "/callback", timeout: .seconds(10))
        let port = try await server.start()
        #expect(port > 0)
        #expect(server.redirectURI == URL(string: "http://127.0.0.1:\(port)/callback"))

        async let callback = server.waitForCallback()

        let session = plainSession()
        // A stray request first; the server ignores it and keeps waiting.
        let (_, stray) = try await session.data(from: URL(string: "http://127.0.0.1:\(port)/favicon.ico")!)
        #expect((stray as? HTTPURLResponse)?.statusCode == 404)

        let (data, response) = try await session.data(from: URL(string: "http://127.0.0.1:\(port)/callback?code=abc&state=s1")!)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(decoding: data, as: UTF8.self).contains("go back to NotchPress"))

        let url = try await callback
        #expect(url.absoluteString == "http://127.0.0.1:\(port)/callback?code=abc&state=s1")

        let oauth = WPComOAuth(config: WPComOAuthConfig(clientID: "1", clientSecret: "s", redirectURI: server.redirectURI!))
        #expect(try oauth.parseCallback(url, expectedState: "s1") == "abc")
    }

    @Test func callbackBeforeWaiting() async throws {
        let server = LoopbackCallbackServer(timeout: .seconds(10))
        let port = try await server.start()
        _ = try await plainSession().data(from: URL(string: "http://127.0.0.1:\(port)/callback?code=early&state=x")!)
        // Give the server a moment to record it.
        try await Task.sleep(for: .milliseconds(100))
        let url = try await server.waitForCallback()
        #expect(url.query()?.contains("code=early") == true)
    }

    @Test func timesOut() async throws {
        let server = LoopbackCallbackServer(timeout: .milliseconds(200))
        try await server.start()
        await #expect(throws: AuthError.timedOut) { try await server.waitForCallback() }
    }

    @Test func cancels() async throws {
        let server = LoopbackCallbackServer(timeout: .seconds(10))
        try await server.start()
        let task = Task { try await server.waitForCallback() }
        try await Task.sleep(for: .milliseconds(100))
        server.cancel()
        await #expect(throws: AuthError.cancelled) { try await task.value }
    }

    @Test func taskCancellationStopsWaiting() async throws {
        let server = LoopbackCallbackServer(timeout: .seconds(10))
        try await server.start()
        let task = Task { try await server.waitForCallback() }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        await #expect(throws: AuthError.cancelled) { try await task.value }
    }
}
