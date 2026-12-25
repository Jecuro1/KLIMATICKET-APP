import Foundation
import Observation

/// The moment every local row is replaced or deleted at once („Alle Daten löschen“, „Durch Daten des Kontos ersetzen“). RootView shows
/// a placeholder meanwhile, so no screen still holds a model that is about to go – SwiftData traps when a view reads a deleted one.
@Observable
@MainActor
final class LocalDataReplacement {
    private(set) var isRunning = false

    /// Runs `replace` (synchronous: delete, insert, save) only after the UI dropped every screen that could still hold
    /// one of the rows about to be deleted – a pushed TripDetailView keeps its `TripEntity`.
    func perform(_ replace: () throws -> Void) async rethrows {
        isRunning = true
        defer { isRunning = false }
        try? await Task.sleep(for: .milliseconds(350))   // RootView swaps MainTabView for a placeholder meanwhile
        try replace()
    }
}
