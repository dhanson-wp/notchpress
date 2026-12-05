import Foundation
import NPCore
import Testing
@testable import NPAuth

@Suite struct CredentialStoreTests {
    @Test func inMemoryRoundTrip() throws {
        let store = InMemoryCredentialStore()
        let site = Site(name: "Blog", url: URL(string: "https://example.com")!, kind: .selfHosted)
        try store.save(.applicationPassword(username: "derek", password: "abcd efgh"), for: site.credentialKey)
        #expect(try store.load(for: site.credentialKey) == .applicationPassword(username: "derek", password: "abcd efgh"))
        try store.delete(for: site.credentialKey)
        #expect(try store.load(for: site.credentialKey) == nil)

        try store.saveSecret("sk-test", for: "anthropic")
        #expect(try store.loadSecret(for: "anthropic") == "sk-test")
        // Secrets and credentials don't share a namespace.
        #expect(try store.load(for: "anthropic") == nil)
        try store.deleteSecret(for: "anthropic")
        #expect(try store.loadSecret(for: "anthropic") == nil)
    }

    @Test func storedCredentialEncoding() throws {
        for c: SiteCredential in [.bearer(token: "t0k"), .applicationPassword(username: "u", password: "p w")] {
            #expect(StoredCredential.decode(try StoredCredential.encode(c)) == c)
        }
        #expect(StoredCredential.decode(Data("{}".utf8)) == nil)
    }

    @Test func keychainRoundTrip() throws {
        let store = KeychainCredentialStore(service: "com.derekhanson.notchpress.tests.\(UUID().uuidString)")
        defer { try? store.deleteAll() }

        let key = "wpcom:12345"
        #expect(try store.load(for: key) == nil)
        try store.save(.bearer(token: "first"), for: key)
        #expect(try store.load(for: key) == .bearer(token: "first"))
        // Saving again updates in place.
        try store.save(.bearer(token: "second"), for: key)
        #expect(try store.load(for: key) == .bearer(token: "second"))

        try store.saveSecret("sk-abc", for: "openai")
        #expect(try store.loadSecret(for: "openai") == "sk-abc")
        #expect(try store.load(for: "openai") == nil)

        try store.delete(for: key)
        try store.deleteSecret(for: "openai")
        #expect(try store.load(for: key) == nil)
        #expect(try store.loadSecret(for: "openai") == nil)
        // Deleting something that isn't there is fine.
        try store.delete(for: key)
    }
}
