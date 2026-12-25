import Foundation

// MARK: appstore – what this copy of the app contains (docs/APP_STORE_PLAN.md §1, docs/FUNCTIONS_HUB.md §15).

/// The parts a build leaves out. The sideload build has everything; the App Store variants leave features out at compile time. The
/// packages are compiled without those conditions, so the app says it once (`AppFlavor.features`, handed in with `FeatureContext`),
/// and the hub, its counts and the privacy overview speak only of what is there.
public struct FeatureBuild: Equatable, Sendable {
    /// Not in this build – with every feature that needs one of them.
    public let missingFeatures: Set<FeatureID>
    public let missingServices: Set<FeatureService>
    /// Nothing in this build sends anything there: a feature that stays loses its line about them, a service that asks them is gone.
    public let missingRecipients: Set<FeatureRecipient>

    /// Everything (the sideload build).
    public static let full = FeatureBuild()

    public init(withoutFeatures features: Set<FeatureID> = [], services: Set<FeatureService> = [], recipients: Set<FeatureRecipient> = []) {
        missingFeatures = features.union(features.flatMap(FeatureRegistry.dependents(of:)))
        missingServices = services
        missingRecipients = recipients
    }

    /// Without what either of them leaves out: a variant is the sum of its conditions.
    public func union(_ other: FeatureBuild) -> FeatureBuild {
        FeatureBuild(withoutFeatures: missingFeatures.union(other.missingFeatures), services: missingServices.union(other.missingServices),
                     recipients: missingRecipients.union(other.missingRecipients))
    }

    public func contains(_ id: FeatureID) -> Bool { !missingFeatures.contains(id) }

    public func contains(service: FeatureService) -> Bool {
        if service == .maps && contains(.radar) { return false }   // the radar's own line names Apple Karten
        return !missingServices.contains(service) && !missingRecipients.contains(service.flow.recipient)
    }

    /// The features of this build in registry order, each with the text and the data flows it has here.
    public var features: [FeatureDescriptor] {
        FeatureRegistry.all.filter { contains($0.id) }.map { $0.limited(to: self) }
    }

    public func features(in group: FeatureGroup) -> [FeatureDescriptor] { features.filter { $0.group == group } }

    public var services: [FeatureService] { FeatureService.allCases.filter(contains(service:)) }
}

extension FeatureDescriptor {
    /// The same feature without the lines about recipients the build does not have – one that only sent there sends nothing – and
    /// without speaking of a timetable that is not there.
    func limited(to build: FeatureBuild) -> FeatureDescriptor {
        let flows = dataFlows.filter { !build.missingRecipients.contains($0.recipient) }
        let line = build.contains(.liveTimetable) ? self.line : (FeatureRegistry.lineWithoutTimetable(id) ?? self.line)
        guard flows.count < dataFlows.count || line != self.line else { return self }
        return FeatureDescriptor(id: id, title: title, line: line, group: group, storage: storage, control: control, dependencies: dependencies,
                                 usesLiveData: usesLiveData, offEffect: offEffect, hiddenEntry: hiddenEntry,
                                 dataFlows: flows.isEmpty ? [.local()] : flows)
    }
}
