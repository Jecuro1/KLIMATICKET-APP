import XCTest
@testable import KlimaCloud

final class CloudProjectTests: XCTestCase {
    private func read(_ json: String) -> CloudProject? { CloudProject.read(Data(json.utf8)) }

    func testACompleteFileIsUsed() {
        let project = read(#"{"projectURL": " https://abcdefghijklmnopqrst.supabase.co/ ", "publishableKey": "sb_publishable_abc-123_x"}"#)
        XCTAssertEqual(project?.url.absoluteString, "https://abcdefghijklmnopqrst.supabase.co")
        XCTAssertEqual(project?.publishableKey, "sb_publishable_abc-123_x")
        XCTAssertEqual(project?.address("/auth/v1/token?grant_type=pkce")?.absoluteString,
                       "https://abcdefghijklmnopqrst.supabase.co/auth/v1/token?grant_type=pkce")
    }

    func testAnEmptyOrDamagedFileMeansNoCloud() {
        for json in ["", "{}", "[]", #"{"projectURL": "", "publishableKey": ""}"#, #"{"projectURL": "https://a.supabase.co", "publishableKey": ""}"#,
                     #"{"projectURL": "", "publishableKey": "sb_publishable_a"}"#, #"{"projectURL": null, "publishableKey": 5}"#] {
            XCTAssertNil(read(json), json)
        }
    }

    func testOnlyAPlainHttpsAddressIsUsed() {
        for url in ["http://a.supabase.co", "ftp://a.supabase.co", "https://a.supabase.co/rest/v1", "https://a.supabase.co?x=1", "https://u:p@a.supabase.co",
                    "https://", "a.supabase.co", "https://a.supabase.co#x"] {
            XCTAssertNil(CloudProject(projectURL: url, publishableKey: "sb_publishable_a"), url)
        }
        XCTAssertNotNil(CloudProject(projectURL: "http://127.0.0.1:54321", publishableKey: "sb_publishable_a"), "the test stack on this machine")
    }

    /// The file is public: a secret that ends up there by mistake must not work, and nobody must believe it does.
    func testASecretKeyIsRefused() {
        for key in ["sb_secret_abc", "eyJhbGciOiJIUzI1NiJ9.e30.x", "sb_publishable_a b", "sb_publishable_ü"] {
            XCTAssertNil(CloudProject(projectURL: "https://a.supabase.co", publishableKey: key), key)
        }
    }

    /// The committed file: valid JSON with exactly these keys, and usable or empty, nothing in between.
    func testTheCommittedFile() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../App/Resources/CloudConfig.json")
        let data = try Data(contentsOf: file)
        let values = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertEqual(Set(values.keys), ["projectURL", "publishableKey"])
        if values.values.allSatisfy(\.isEmpty) { XCTAssertNil(CloudProject.read(data)) } else { XCTAssertNotNil(CloudProject.read(data)) }
    }
}

final class SignInMethodTests: XCTestCase {
    func testNamesOfTheAuthServer() {
        XCTAssertEqual(SignInMethodID.microsoft.providerName, "azure")
        XCTAssertEqual(SignInMethodID(providerName: "azure"), .microsoft)
        XCTAssertEqual(SignInMethodID(providerName: "linkedin_oidc"), .linkedin)
        XCTAssertEqual(SignInMethodID(providerName: "slack_oidc"), .slack)
        XCTAssertEqual(SignInMethodID(providerName: "github"), .github)
    }

    func testAnUnknownMethodWorksThroughTheBrowser() {
        let id: SignInMethodID = "bitbucket"
        XCTAssertFalse(id.isKnown)
        XCTAssertEqual(id.name, "Bitbucket")
        XCTAssertEqual(id.providerName, "bitbucket")
        guard case .browser = id.way else { return XCTFail("browser") }
    }
}

final class AccountProblemTests: XCTestCase {
    private let all: [AccountProblem] = [
        .offline, .serviceDown, .updateRequired, .sessionEnded, .accountGone, .accountBlocked, .addressInvalid, .addressTaken, .codeWrong,
        .codeTooSoon(seconds: 40), .codeTooSoon(seconds: 0), .mailNotSent, .tooManyTries, .methodOff("Google"), .methodFailed("X"), .alreadyLinked("Google"),
        .linkedElsewhere("Google"), .lastMethod, .passkeyExists, .passkeyUnknown, .passkeyLimit, .accountFull, .backupTooLarge, .backupGone,
        .backupUnreadable, .nothingToBackUp, .unexpected(code: "PT500"),
    ]

    /// A normal person reads these: whole sentences, no codes, no English, no dash.
    func testEverySentenceIsReadable() {
        for problem in all {
            let text = problem.message
            XCTAssertTrue(text.hasSuffix("."), text)
            XCTAssertLessThan(text.count, 150, text)
            for word in ["–", "—", "Error", "Token", "Server", "HTTP", "PT500", " Sie ", "Session"] { XCTAssertFalse(text.contains(word), "\(word) in: \(text)") }
        }
    }

    func testOnlyPassingTroubleIsTriedAgainByItself() {
        XCTAssertTrue(AccountProblem.offline.passesByItself)
        XCTAssertFalse(AccountProblem.accountFull.passesByItself)
        XCTAssertFalse(AccountProblem.updateRequired.passesByItself)
        XCTAssertFalse(AccountProblem.sessionEnded.passesByItself)
    }
}
