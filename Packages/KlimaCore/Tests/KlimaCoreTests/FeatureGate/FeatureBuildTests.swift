import XCTest
@testable import KlimaCore

/// MARK: appstore – the hub and the privacy overview of a build that leaves something out (docs/APP_STORE_PLAN.md §1). The app names
/// the missing parts in `AppFlavor.features`; the packages know no compile conditions.
final class FeatureBuildTests: XCTestCase {
    /// The two variants as the app describes them, and one without live data.
    private let store = FeatureBuild(withoutFeatures: [.officialLogos], services: [.updateCheck])
    private let noAccounts = FeatureBuild(recipients: [.cloud])
    private let noLive = FeatureBuild(withoutFeatures: [.liveTimetable, .livePrices], services: [.liveConfig],
                                      recipients: [.oebbTimetable, .oebbShop, .vao])
    private var intern: FeatureBuild { store.union(noAccounts) }

    private func context(_ build: FeatureBuild, _ wrapped: [FeatureID: Bool] = [:]) -> FeatureContext {
        var all: [FeatureID: Bool] = [:]
        for d in FeatureRegistry.all where !d.isHubSwitch { all[d.id] = true }
        for (id, on) in wrapped { all[id] = on }
        return FeatureContext(wrapped: all, build: build)
    }

    func testTheFullBuildIsTheRegistry() {
        XCTAssertEqual(FeatureBuild.full.features, FeatureRegistry.all)
        XCTAssertEqual(FeatureBuild.full.services, FeatureService.allCases.filter { $0 != .maps }, "the radar's line names Apple Karten")
        XCTAssertEqual(FeatureContext().build, .full)
        for group in FeatureGroup.allCases {
            XCTAssertEqual(FeatureBuild.full.features(in: group), FeatureRegistry.features(in: group))
        }
        XCTAssertEqual(FeaturePrivacy.counterHonesty, "Die Zähler gelten für Live-Daten. Sync, Updates und Logo-Pakete zählen nicht mit.")
        XCTAssertEqual(FeaturePrivacy.offlineStops.last, "die automatische Update-Prüfung und die Live-Konfiguration")
        XCTAssertEqual(FeaturePrivacy.offlineKeeps(cloudConfigured: true),
                       "Konto-Sync, Tarif-Download und Logo-Pakete folgen ihren eigenen Schaltern, die Server-Einstellungen kommen weiter beim Start. Karten laden ihre Kacheln weiter bei Apple.")
        XCTAssertEqual(FeaturePrivacy.offlineKeeps(cloudConfigured: false),
                       "Tarif-Download und Logo-Pakete folgen ihren eigenen Schaltern. Karten laden ihre Kacheln weiter bei Apple.")
    }

    func testAMissingFeatureIsListedAndCountedNowhere() {
        XCTAssertFalse(intern.contains(.officialLogos))
        XCTAssertEqual(intern.features.count, FeatureID.allCases.count - 1)
        XCTAssertFalse(intern.features(in: .appearance).map(\.id).contains(.officialLogos))
        XCTAssertEqual(intern.features(in: .appearance).map(\.id), [.haptics], "the group stays: it has another feature")
        let ctx = context(intern)
        XCTAssertFalse(FeatureGate.isOn(.officialLogos, settings: FeatureSettings(), context: ctx), "its switch may still be stored as on")
        XCTAssertFalse(FeatureGate.status(.officialLogos, settings: FeatureSettings(), context: ctx).switchIsOn)
        XCTAssertEqual(FeatureGate.onCount(settings: FeatureSettings(), context: ctx), intern.features.count)
        // Nothing of the live part is lost: every feature that asks the ÖBB is there and on.
        for id in [FeatureID.liveTimetable, .livePrices, .followNotices, .exitAlarm, .radar, .trainSearch, .disruptions, .commute] {
            XCTAssertTrue(FeatureGate.isOn(id, settings: FeatureSettings(), context: ctx), "\(id)")
            XCTAssertEqual(intern.features.first { $0.id == id }, id.descriptor, "\(id): the same texts and data flows")
        }
    }

    func testThePrivacyOverviewNamesOnlyWhoGetsSomething() {
        let table = FeaturePrivacy.recipients(in: intern)
        XCTAssertEqual(table.map(\.recipient), [.oebbTimetable, .oebbShop, .vao, .github, .appleMaps], "no server of our own")
        XCTAssertEqual(table.first { $0.recipient == .github }?.items.map(\.title), ["Tarife", "Live-Konfiguration"])
        XCTAssertEqual(FeaturePrivacy.localFeatures(in: intern), FeaturePrivacy.localFeatures)
        // A store build with accounts names the server, but no logo packs.
        let cloud = FeaturePrivacy.recipients(in: store).first { $0.recipient == .cloud }
        XCTAssertEqual(cloud?.items.map(\.title), ["Konto & Sync", "Server-Einstellungen"])
        XCTAssertEqual(cloud?.items.last?.flow.sends, "nichts Persönliches – App- und iOS-Version beim Abruf, welche Anmeldungen es gibt")
        XCTAssertEqual(FeatureService.serverConfig.flow.sends,
                       "nichts Persönliches – App- und iOS-Version beim Abruf, welche Anmeldungen und Logo-Pakete es gibt")
    }

    func testTheSentencesNameOnlyWhatTheBuildHas() {
        XCTAssertEqual(FeaturePrivacy.counterHonesty(in: intern), "Die Zähler gelten für Live-Daten. Der Tarif-Download zählt nicht mit.")
        XCTAssertEqual(FeaturePrivacy.counterHonesty(in: store), "Die Zähler gelten für Live-Daten. Sync zählt nicht mit.")
        XCTAssertEqual(FeaturePrivacy.offlineStops(in: intern).count, 4)
        XCTAssertEqual(FeaturePrivacy.offlineStops(in: intern).last, "die Live-Konfiguration")
        XCTAssertEqual(Array(FeaturePrivacy.offlineStops(in: intern).dropLast()), Array(FeaturePrivacy.offlineStops.dropLast()))
        XCTAssertEqual(FeaturePrivacy.offlineKeeps(cloudConfigured: false, in: intern),
                       "Der Tarif-Download folgt seinem eigenen Schalter. Karten laden ihre Kacheln weiter bei Apple.")
        XCTAssertEqual(FeaturePrivacy.offlineKeeps(cloudConfigured: true, in: store),
                       "Konto-Sync und Tarif-Download folgen ihren eigenen Schaltern, die Server-Einstellungen kommen weiter beim Start. Karten laden ihre Kacheln weiter bei Apple.")
        let all = [FeaturePrivacy.counterHonesty(in: intern), FeaturePrivacy.offlineKeeps(cloudConfigured: false, in: intern),
                   FeaturePrivacy.githubState(autoCheck: true, offlineMode: false, liveConsent: true, in: intern).text]
            + FeaturePrivacy.offlineStops(in: intern) + FeaturePrivacy.recipients(in: intern).flatMap(\.items).flatMap { [$0.title, $0.flow.sends, $0.flow.when] }
        for text in all {
            for word in ["Update", "Logo", "Wappen", "Sync", "Konto", "Server-Einstellungen"] {
                XCTAssertFalse(text.contains(word), "„\(word)“ in: \(text)")
            }
        }
    }

    func testWhatGitHubGetsWithoutAnUpdateCheck() {
        let auto = FeaturePrivacy.githubState(autoCheck: true, offlineMode: false, liveConsent: true, in: intern)
        XCTAssertEqual(auto.text, "Tarife und Live-Konfiguration automatisch, höchstens alle paar Stunden")
        XCTAssertEqual(auto.activity, .on)
        XCTAssertEqual(FeaturePrivacy.githubState(autoCheck: true, offlineMode: true, liveConsent: true, in: intern).text,
                       "Tarife automatisch, höchstens alle paar Stunden")
        XCTAssertEqual(FeaturePrivacy.githubState(autoCheck: false, offlineMode: false, liveConsent: true, in: intern).text,
                       "Live-Konfiguration automatisch · Tarife nur nach deinem Tipp")
        XCTAssertEqual(FeaturePrivacy.githubState(autoCheck: false, offlineMode: false, liveConsent: false, in: intern).activity, .off)
    }

    /// The seam for the variant without live data: naming the two roots takes everything out that hangs on them.
    func testWithoutLiveDataEverythingThatNeedsItGoesToo() {
        let build = intern.union(noLive)
        for id in [FeatureID.liveTimetable, .livePrices, .followNotices, .exitAlarm, .radar, .trainSearch, .disruptions] {
            XCTAssertFalse(build.contains(id), "\(id)")
            XCTAssertFalse(FeatureGate.isOn(id, settings: FeatureSettings(), context: context(build)), "\(id)")
        }
        XCTAssertTrue(build.features(in: .liveData).isEmpty)
        XCTAssertTrue(build.features(in: .mapRadar).isEmpty)
        XCTAssertEqual(build.features.count, 12, "what the App Store build lists (docs/FUNCTIONS_HUB.md §15)")
        // The detection and the Pendel-Modus stay, without the line about the ÖBB.
        let detection = build.features.first { $0.id == .tripDetection }
        XCTAssertEqual(detection?.dataFlows.map(\.recipient), [.device])
        let commute = build.features.first { $0.id == .commute }
        XCTAssertEqual(commute?.dataFlows, [.local()])
        XCTAssertEqual(commute?.line, "Deine nächste Pendelfahrt in der Übersicht", "no trains to list")
        // The radar was the only one to name Apple Karten; the maps are still there.
        let recipients = FeaturePrivacy.recipients(in: build)
        XCTAssertEqual(recipients.map(\.recipient), [.github, .appleMaps])
        XCTAssertEqual(recipients.map { $0.items.map(\.title) }, [["Tarife"], ["Karten"]])
        XCTAssertEqual(recipients.last?.items.first?.flow,
                       FeatureID.radar.descriptor.dataFlows.first { $0.recipient == .appleMaps }, "the same words as the radar's")
        XCTAssertTrue(FeaturePrivacy.offlineStops(in: build).isEmpty, "there is nothing for an Offline-Modus to stop")
        XCTAssertTrue(FeatureGate.hiddenNotes(settings: FeatureSettings(offlineMode: true), context: context(build)).isEmpty)
        XCTAssertEqual(FeaturePrivacy.githubState(autoCheck: true, offlineMode: false, liveConsent: true, in: build).text,
                       "Tarife automatisch, höchstens alle paar Stunden")
    }

    /// Nothing the hub shows in that build speaks of what it does not have.
    func testWithoutLiveDataNoTextSpeaksOfIt() {
        let build = intern.union(noLive)
        var texts = build.features.flatMap { [$0.title, $0.line, $0.offEffect, $0.place ?? "", $0.hiddenEntry ?? ""] + $0.dataFlows.flatMap { [$0.sends, $0.when] } }
        texts += FeaturePrivacy.recipients(in: build).flatMap { [$0.recipient.title] + $0.items.flatMap { [$0.title, $0.flow.sends, $0.flow.when] } }
        for id in build.features.map(\.id) {
            for on in [true, false] {
                let ctx = context(build, [id: on])
                texts.append(FeatureGate.statusLine(id, settings: FeatureSettings(offlineMode: true), context: ctx))
                texts.append(FeatureGate.explain(id, settings: FeatureSettings(offlineMode: true), context: ctx) ?? "")
            }
        }
        XCTAssertFalse(texts.isEmpty)
        for text in texts {
            for word in ["Live", "live", "ÖBB", "VAO", "Fahrplan", "Radar", "Echtzeit", "Verspätung", "Störung", "Züge", "Offline-Modus", "verfolg", "Wecker"] {
                XCTAssertFalse(text.contains(word), "„\(word)“ in: \(text)")
            }
        }
    }

    func testAFeatureThatOnlySentToAMissingRecipientSendsNothing() {
        let commute = FeatureBuild(recipients: [.oebbTimetable]).features.first { $0.id == .commute }
        XCTAssertEqual(commute?.dataFlows, [.local()])
        XCTAssertEqual(commute?.sendsData, false)
    }

    func testUnionIsTheSumOfBoth() {
        let both = store.union(noLive)
        XCTAssertEqual(both, noLive.union(store))
        XCTAssertEqual(both.union(.full), both)
        XCTAssertTrue(both.missingFeatures.isSuperset(of: [.officialLogos, .radar]))
        XCTAssertFalse(both.contains(service: .updateCheck))
        XCTAssertTrue(both.contains(service: .accountSync))
        XCTAssertFalse(both.union(noAccounts).contains(service: .accountSync), "a service without its recipient is gone")
    }
}
