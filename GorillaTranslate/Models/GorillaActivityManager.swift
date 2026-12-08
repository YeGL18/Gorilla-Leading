import ActivityKit
import Foundation
import UIKit

/// Reconciles the system activity with the current travel state. WidgetKit
/// runs the timer from its anchor date, so identical snapshots need no update.
@MainActor
final class GorillaActivityManager {
    static let shared = GorillaActivityManager()
    nonisolated static let enabledKey = "gorillaLiveActivitiesEnabled"
    private init() {}

    private typealias LiveActivity = Activity<GorillaActivityAttributes>
    private typealias Content = GorillaActivityAttributes.ContentState

    private var activity: LiveActivity?
    private var desiredContent: Content?
    private var deliveredContent: Content?
    private var updateTask: Task<Void, Never>?
    private var isRestoring = false

    func sync(_ newState: GorillaActivityAttributes.ContentState, forceRefresh: Bool = false) {
        guard UserDefaults.standard.bool(forKey: Self.enabledKey) else {
            end()
            return
        }
        guard !isRestoring, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        var content = newState.stablePresentation
        content.languageCode = LanguageManager.languageCode
        content.lockScreenStyleRaw = GorillaLockScreenStyle.resolve(
            UserDefaults.standard.string(forKey: GorillaLockScreenStyle.preferenceKey)
        ).rawValue
        content.renderNonce = forceRefresh
            ? Int(Date().timeIntervalSince1970 * 1_000)
            : desiredContent?.renderNonce
        if !forceRefresh, content == desiredContent, let activity, canUpdate(activity) { return }
        desiredContent = content
        scheduleReconciliation()
    }

    func end() {
        guard !isRestoring else { return }
        desiredContent = nil
        scheduleReconciliation()
    }

    func resetForRestore() async {
        isRestoring = true
        desiredContent = nil
        await updateTask?.value
        for running in LiveActivity.activities where canUpdate(running) {
            await running.end(nil, dismissalPolicy: .immediate)
        }
        activity = nil
        deliveredContent = nil
        isRestoring = false
    }

    private func canUpdate(_ activity: LiveActivity) -> Bool {
        activity.activityState == .active || activity.activityState == .stale
    }

    private func scheduleReconciliation() {
        guard updateTask == nil else { return }
        updateTask = Task { await reconcile() }
    }

    private func reconcile() async {
        defer { updateTask = nil }
        // ActivityKit calls suspend. Keep one writer so an older parking
        // snapshot cannot overtake a newer driving or arrival snapshot.
        while !isRestoring {
            if activity.map(canUpdate) != true {
                activity = LiveActivity.activities.first(where: canUpdate)
                deliveredContent = activity?.content.state
            }

            guard let content = desiredContent else {
                guard let activity else { return }
                self.activity = nil
                deliveredContent = nil
                await activity.end(nil, dismissalPolicy: .immediate)
                if desiredContent == nil { return }
                continue
            }

            let payload = ActivityContent(state: content, staleDate: nil)
            guard let activity else {
                // iOS permits local background updates to an existing activity.
                // Requesting a new one must wait until the app is active.
                guard UIApplication.shared.applicationState == .active else { return }
                self.activity = try? LiveActivity.request(
                    attributes: GorillaActivityAttributes(), content: payload, pushType: nil
                )
                if self.activity != nil { deliveredContent = content }
                return
            }
            guard deliveredContent != content else { return }

            if let previous = deliveredContent, previous.state != content.state {
                let alert = AlertConfiguration(
                    title: LocalizedStringResource(stringLiteral:
                        GorillaActivityLocalization.string("Gorilla 泊車記憶", languageCode: content.languageCode)),
                    body: LocalizedStringResource(stringLiteral:
                        content.state.localizedLabel(languageCode: content.languageCode)),
                    sound: .named(SFXPreferences.liveActivityFile)
                )
                await activity.update(payload, alertConfiguration: alert)
            } else {
                await activity.update(payload)
            }
            deliveredContent = content
        }
    }
}
