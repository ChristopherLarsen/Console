import Foundation

/// Home activates Jira and asks the AI scheduler to check review staleness.
/// No GitLab page or DOM extraction is created by this coordinator.
@MainActor
final class HomeSourcesCoordinator {
    nonisolated static let autoRefreshInterval: TimeInterval = 15 * 60
    private let jiraController: JiraPanelController
    private let jiraURLProvider: () -> String?
    private let now: () -> Date
    private let isPaused: @MainActor () -> Bool
    var refreshReviewsHandler: (@MainActor () -> Void)?

    init(jiraController: JiraPanelController, jiraURLProvider: @escaping () -> String?,
         now: @escaping () -> Date = Date.init,
         isPaused: @escaping @MainActor () -> Bool = { false }) {
        self.jiraController = jiraController
        self.jiraURLProvider = jiraURLProvider
        self.now = now
        self.isPaused = isPaused
    }

    func activate() {
        jiraController.configure(url: configuredJiraURL)
        refreshStaleSources()
    }

    func jiraURLChanged() { jiraController.configure(url: configuredJiraURL) }
    func refreshJira() { jiraController.refresh() }

    func refreshStaleSources() {
        refreshStaleJira()
        // The scheduler owns the review timestamp and in-flight guard.
        refreshReviewsHandler?()
    }

    /// Automated only; explicit refreshes go through `refreshJira`.
    func refreshStaleJira() {
        guard !isPaused() else { return }
        let state = jiraController.state
        if !jiraController.isRefreshing, isRefreshEligible(state),
           Self.needsAutoRefresh(lastRefreshedAt: state.refreshedAt, now: now()) {
            jiraController.refresh()
        }
    }

    private func isRefreshEligible(_ state: JiraPanelState) -> Bool {
        switch state {
        case .unconfigured, .loadingPage, .extracting, .authenticationRequired: return false
        case .loaded, .empty, .stale, .unsupportedPage, .extractionFailed: return true
        }
    }

    nonisolated static func needsAutoRefresh(lastRefreshedAt: Date?, now: Date,
        interval: TimeInterval = HomeSourcesCoordinator.autoRefreshInterval) -> Bool {
        guard let lastRefreshedAt else { return true }
        return now.timeIntervalSince(lastRefreshedAt) >= interval
    }

    private var configuredJiraURL: URL? { jiraURLProvider().flatMap(JiraView.normalizedURL(from:)) }
}
