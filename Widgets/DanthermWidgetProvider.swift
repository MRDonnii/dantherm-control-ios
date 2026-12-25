import Foundation
import WidgetKit

struct DanthermEntry: TimelineEntry {
    let date: Date
    let snapshot: DanthermSnapshot?
    let errorMessage: String?
    let isPlaceholder: Bool

    var relevance: TimelineEntryRelevance? {
        guard let s = snapshot else { return nil }
        if s.hasAlarm { return TimelineEntryRelevance(score: 95, duration: 1800) }
        if s.frostLockActive { return TimelineEntryRelevance(score: 75, duration: 1800) }
        if s.quickBoostActive || s.fireplaceActive || s.bonfireActive || s.coolBoostActive {
            return TimelineEntryRelevance(score: 80, duration: TimeInterval(max(300, s.activeCountdownSeconds ?? 600)))
        }
        return TimelineEntryRelevance(score: 25, duration: 900)
    }

    static var placeholder: DanthermEntry {
        DanthermEntry(date: Date(), snapshot: .sample, errorMessage: nil, isPlaceholder: true)
    }
}

struct DanthermTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> DanthermEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (DanthermEntry) -> Void) {
        if context.isPreview {
            completion(.placeholder)
            return
        }
        Task {
            let entry = await fetchEntry()
            completion(entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DanthermEntry>) -> Void) {
        Task {
            let entry = await fetchEntry()
            let intervalMinutes: Int
            if let s = entry.snapshot,
               (s.hasAlarm || s.quickBoostActive || s.fireplaceActive || s.bonfireActive || s.coolBoostActive) {
                intervalMinutes = 5
            } else {
                intervalMinutes = 15
            }
            let nextUpdate = Calendar.current.date(byAdding: .minute, value: intervalMinutes, to: Date()) ?? Date().addingTimeInterval(900)
            completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
        }
    }

    private func fetchEntry() async -> DanthermEntry {
        let now = Date()
        do {
            let snap = try await DanthermAPIClient().fetchState()
            return DanthermEntry(date: now, snapshot: snap, errorMessage: nil, isPlaceholder: false)
        } catch {
            if let cached = SnapshotCache.load() {
                return DanthermEntry(date: now, snapshot: cached, errorMessage: error.localizedDescription, isPlaceholder: false)
            }
            return DanthermEntry(date: now, snapshot: nil, errorMessage: error.localizedDescription, isPlaceholder: false)
        }
    }
}
