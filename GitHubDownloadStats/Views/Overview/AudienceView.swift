import SwiftUI

/// Who's interested: stars, forks, watchers, open issues, and visitors where GitHub shares them.
struct AudienceView: View {
    let repository: TrackedRepository
    @AppStorage(SettingsKeys.statsRange) private var range = StatsRange.month

    var body: some View {
        PageScroll {
            RangePicker()
            RefreshProblem(repository: repository)
            CommunityCard(repository: repository, range: range)
            TrafficSection(repository: repository, range: range)
        }
    }
}
