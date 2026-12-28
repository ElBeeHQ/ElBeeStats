import Charts
import SwiftUI

/// The desktop widget's face, shared with the app so its tests can render it.
struct WidgetSummaryView: View {
    enum Layout { case small, medium }

    let summary: WidgetSummary?
    /// Shown instead of figures when there is nothing to show yet, such as before a repository is chosen, or under
    /// the figures when they're the last ones read (offline, or GitHub's limit reached).
    let message: String?
    let layout: Layout

    var body: some View {
        if let summary {
            switch layout {
            case .small: figures(summary)
            case .medium:
                HStack(alignment: .top, spacing: 16) {
                    figures(summary).frame(maxWidth: .infinity, alignment: .leading)
                    week(summary).frame(maxWidth: .infinity)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                header("ElBee Stats")
                Spacer(minLength: 0)
                Text(message ?? "Choose a repository: right-click the widget and choose Edit “Downloads”.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func header(_ title: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.brandAccentText)
            Text(title).font(.caption.weight(.semibold)).lineLimit(1)
        }
    }

    private func figures(_ s: WidgetSummary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            header(s.name)
            Spacer(minLength: 4)
            Text(s.total.formatted(.number.notation(.compactName)))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(.numericText())
            Text("downloads").font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if let day = s.lastDay {
                Label("\(day.formatted()) in 24 hours", systemImage: "arrow.up.right")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(day > 0 ? AnyShapeStyle(Color.brandAccentText) : AnyShapeStyle(.secondary))
            } else {
                Text("Counting from \(s.trackingSince, format: .dateTime.hour().minute())")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message {
                Label(message, systemImage: "wifi.exclamationmark")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .accessibilityLabel("Couldn't update. \(message)")
            } else if let tag = s.latestTag {
                Text("\(tag): \(s.latestDownloads.formatted(.number.notation(.compactName)))")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func week(_ s: WidgetSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Last 7 days").font(.caption.weight(.semibold))
                Spacer()
                if let week = s.lastWeek { Text(week.formatted()).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            }
            if s.daily.count >= 2 {
                Spacer(minLength: 2)
                Chart(Array(s.daily.enumerated()), id: \.offset) { item in
                    BarMark(x: .value("Day", "\(item.offset)"), y: .value("Downloads", item.element), width: .ratio(0.7))
                        .foregroundStyle(Color("AccentColor"))
                        .cornerRadius(2)
                }
                .chartXAxis(.hidden)
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine()
                    AxisValueLabel { if let n = v.as(Int.self) { Text(n.formatted(.number.notation(.compactName))) } }
                } }
            } else {
                Spacer(minLength: 0)
                Text("Each day's downloads appear here as the widget refreshes over the coming days.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
