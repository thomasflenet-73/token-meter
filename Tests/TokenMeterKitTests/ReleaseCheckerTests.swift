import Foundation
import Synchronization
import Testing
@testable import TokenMeterKit

/// P-031: a newer version is announced once a day at most, can be ignored,
/// and nothing shows without a connection. No test goes on the network.
@Suite struct ReleaseCheckerTests {
    final class Network: Sendable {
        let asked = Mutex<[URL]>([])
        let answer: Mutex<Result<Data, URLError>>
        init(_ answer: Result<Data, URLError>) { self.answer = Mutex(answer) }
        func say(_ new: Result<Data, URLError>) { answer.withLock { $0 = new } }
        var count: Int { asked.withLock { $0.count } }
        var fetch: PriceUpdater.Fetch {
            { [self] url in
                asked.withLock { $0.append(url) }
                return try answer.withLock { $0 }.get()
            }
        }
    }

    static func file(_ version: String) -> Result<Data, URLError> {
        .success(Data(#"{"version":"\#(version)","date":"2027-01-15","summary":{"en":"Faster.","fr":"Plus rapide."}}"#.utf8))
    }
    static let offline: Result<Data, URLError> = .failure(URLError(.notConnectedToInternet))

    /// Preferences of their own for each test, erased after.
    struct Store {
        let name = "tokenmeter-release-\(UUID().uuidString)"
        var defaults: UserDefaults { UserDefaults(suiteName: name)! }
        func erase() { defaults.removePersistentDomain(forName: name) }
        func checker(_ network: Network, _ clock: PriceTableTests.Clock, current: String = "1.0", account: String? = "example") -> ReleaseChecker {
            let name = name
            return ReleaseChecker(account: account, current: current, defaults: { UserDefaults(suiteName: name)! }, fetch: network.fetch, now: clock.read)
        }
    }

    @Test func versionsCompareNumberByNumber() {
        func v(_ t: String) -> VersionNumber { VersionNumber(t)! }
        #expect(v("1.10") > v("1.9"))
        #expect(v("1.0") == v("1"))
        #expect(v("1.0.1") > v("1.0"))
        #expect(v("0.9") < v("1.0"))
        for bad in ["", "1.", "v1", "1.0-beta", "1..2", "1.2.3.4.5", "١.٢", "1; rm", "9999999"] { #expect(VersionNumber(bad) == nil, "\(bad)") }
    }

    @Test func theFixtureOfVersionJSONIsRead() throws {
        let release = try Release.read(Data(contentsOf: Workspace.fixtures.appending(path: "release/version.json")))
        #expect(release.version == "1.1")
        #expect(release.title(lang: Langs.fr) == "Token Meter 1.1 est disponible")
        #expect(release.title(lang: Langs.enUS) == "Token Meter 1.1 is available")
        #expect(release.sentence(lang: Langs.fr).hasPrefix("Token Meter lit"))
        #expect(release.sentence(lang: Langs.enFR).hasPrefix("Token Meter now"))
    }

    @Test func aFileThatIsNotRightIsRefused() {
        for bad in ["", "<html>404</html>", "{}", #"{"version":"1.1"}"#,
                    #"{"version":"$(rm)","date":"2027-01-15","summary":{"en":"a"}}"#,
                    #"{"version":"1.1","date":"soon","summary":{"en":"a"}}"#,
                    #"{"version":"1.1","date":"2027-01-15","summary":{"fr":"a"}}"#,
                    #"{"version":"1.1","date":"2027-01-15","summary":{"en":"\#(String(repeating: "a", count: 300))"}}"#] {
            #expect(throws: (any Error).self, "\(bad.prefix(50))") { try Release.read(Data(bad.utf8)) }
        }
        // Lines and invisible characters go; a key of a later version is ignored.
        let odd = try? Release.read(Data(#"{"version":"1.1","date":"2027-01-15","new":1,"summary":{"en":"One\n\n two\u202e."}}"#.utf8))
        #expect(odd?.summary["en"] == "One two.")
        let french = try? Release.read(Data("{\"version\":\"1.1\",\"date\":\"2027-01-15\",\"summary\":{\"en\":\"a\",\"fr\":\"Neuf\u{a0}: Copilot\"}}".utf8))
        #expect(french?.summary["fr"] == "Neuf\u{a0}: Copilot")
    }

    @Test func aNewerVersionIsAnnouncedThenGoesOnceInstalled() async {
        let store = Store(); defer { store.erase() }
        let network = Network(Self.file("1.1")), clock = PriceTableTests.Clock("2027-01-16T10:00:00Z")
        let checker = store.checker(network, clock)
        #expect(await checker.announced() == nil)
        await checker.checkIfDue()
        #expect(await checker.announced()?.version == "1.1")
        #expect(network.asked.withLock { $0 } == [ReleaseSource.url(account: "example")])
        // Kept for the next launch, without asking again; gone once that version runs.
        #expect(await store.checker(network, clock).announced()?.version == "1.1")
        #expect(await store.checker(network, clock, current: "1.1").announced() == nil)
        #expect(await store.checker(network, clock, current: "1.2").announced() == nil)
    }

    @Test func anIgnoredVersionDoesNotComeBack() async {
        let store = Store(); defer { store.erase() }
        let network = Network(Self.file("1.1")), clock = PriceTableTests.Clock("2027-01-16T10:00:00Z")
        let checker = store.checker(network, clock)
        await checker.checkIfDue()
        await checker.ignore("1.1")
        #expect(await checker.announced() == nil)
        #expect(await checker.newer()?.version == "1.1")
        // The next day, and at the next launch.
        clock.advance(hours: 25)
        await checker.checkIfDue()
        #expect(network.count == 2)
        #expect(await store.checker(network, clock).announced() == nil)
        // An older one put back online does not show either; the next one does.
        network.say(Self.file("1.0.5")); clock.advance(hours: 25)
        await checker.checkIfDue()
        #expect(await checker.announced() == nil)
        network.say(Self.file("1.2")); clock.advance(hours: 25)
        await checker.checkIfDue()
        #expect(await checker.announced()?.version == "1.2")
    }

    @Test func withoutAConnectionNothingShows() async {
        let store = Store(); defer { store.erase() }
        let network = Network(Self.offline), clock = PriceTableTests.Clock("2027-01-16T10:00:00Z")
        let checker = store.checker(network, clock)
        await checker.checkIfDue()
        #expect(network.count == 1)
        #expect(await checker.announced() == nil)
        #expect(await checker.newer() == nil)
        // A page of a hotel's Wi-Fi instead of the file: nothing either.
        network.say(.success(Data("<html>Welcome</html>".utf8))); clock.advance(hours: 2)
        await checker.checkIfDue()
        #expect(network.count == 2)
        #expect(await checker.announced() == nil)
    }

    @Test func itAsksOnceADayAndAnHourAfterAFailure() async {
        let store = Store(); defer { store.erase() }
        let network = Network(Self.offline), clock = PriceTableTests.Clock("2027-01-16T10:00:00Z")
        let checker = store.checker(network, clock)
        await checker.checkIfDue(); await checker.checkIfDue()
        #expect(network.count == 1)
        network.say(Self.file("1.1")); clock.advance(hours: 1.1)
        await checker.checkIfDue()
        #expect(network.count == 2)
        clock.advance(hours: 22)
        await checker.checkIfDue()
        #expect(network.count == 2)
        clock.advance(hours: 3)
        await checker.checkIfDue()
        #expect(network.count == 3)
        // The clock was ahead, then set right: the check is not held back for days.
        clock.advance(hours: -240)
        #expect(await checker.isDue())
    }

    @Test func turnedOffOrWithNoAccountItNeverAsks() async {
        let store = Store(); defer { store.erase() }
        let network = Network(Self.file("1.1")), clock = PriceTableTests.Clock("2027-01-16T10:00:00Z")
        let nowhere = store.checker(network, clock, account: nil)
        await nowhere.checkIfDue()
        #expect(network.count == 0)
        let checker = store.checker(network, clock)
        await checker.checkIfDue()
        store.defaults.set(false, forKey: ReleaseChecker.enabledKey)
        clock.advance(hours: 48)
        await checker.checkIfDue()
        #expect(network.count == 1)
        #expect(await checker.announced() == nil)
    }

    @Test func theCommandIsTheWholeOne() {
        #expect(ReleaseSource.request(account: "example", lang: Langs.fr)
                == "Mets à jour Token Meter sur mon Mac en suivant ce guide\u{a0}: https://github.com/example/token-meter/blob/main/INSTALL.md")
        #expect(ReleaseSource.command(account: "example") == "brew update && brew upgrade example/apps/token-meter && token-meter")
        #expect(ReleaseSource.url(account: "example").absoluteString == "https://raw.githubusercontent.com/example/homebrew-apps/HEAD/version.json")
        #expect(ReleaseSource.newIssue(account: "example").absoluteString == "https://github.com/example/token-meter/issues/new")
    }
}
