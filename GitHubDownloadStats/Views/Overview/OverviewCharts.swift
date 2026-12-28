import Charts
import SwiftUI

// MARK: - Downloads per release (stacked by file type)

struct ReleaseDownloadsChart: View {
    let repository: TrackedRepository
    @State private var selectedX: Double?
    /// The chart's leading edge while it scrolls, in releases from the oldest. Releases sit at whole-number slots
    /// (release i is centred on i + 0.5), so a whole number here never shows part of a bar.
    @State private var scrollX: Double = -1
    @State private var chartWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Point: Identifiable {
        let index: Int
        let type: String
        let start: Int
        let end: Int
        var id: String { "\(index)|\(type)" }
    }

    var body: some View {
        let releases = repository.chronologicalReleases
        let tags = releases.map(label(for:))
        let window = ReleaseWindow(count: tags.count, plotWidth: chartWidth - Self.yAxisAllowance,
                                   labelWidth: Self.widestLabel(tags))
        let (points, domain) = chartPoints(releases)
        let selected = selectedX.map { Int($0.rounded(.down)) }.flatMap { tags.indices.contains($0) ? $0 : nil }

        if releases.isEmpty {
            EmptySection("This repository hasn’t published any releases.")
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if window.scrolls {
                    pager(window, tags: tags)
                }
                chart(points: points, domain: domain, tags: tags, releases: releases, selected: selected, window: window)
                    // A new visible length rebuilds the chart, so it takes its position from `scrollX` again
                    // rather than keep one that no longer matches the range line.
                    .id(window.visibleCount)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { chartWidth = $0 }
            }
            .task(id: scrollX) {
                // Swift Charts lines up whole releases at the end of a trackpad swipe, but a mouse's sideways
                // scrolling can stop part-way through a bar. Settle on the nearest whole release once it stops.
                guard window.scrolls, scrollX >= 0, scrollX != scrollX.rounded() else { return }
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                let target = Double(window.clamped(Int(scrollX.rounded())))
                if reduceMotion { scrollX = target } else { withAnimation(.smooth(duration: 0.2)) { scrollX = target } }
            }
            .onChange(of: window, initial: true) { _, window in
                // Open on the newest releases, and stay inside the range when the width or the releases change.
                guard window.scrolls else { return }
                scrollX = Double(scrollX < 0 ? window.newestStart : window.clamped(Int(scrollX.rounded())))
            }
        }
    }

    private func chart(points: [Point], domain: [String], tags: [String], releases: [ReleaseRecord],
                       selected: Int?, window: ReleaseWindow) -> some View {
        let plot = max(chartWidth - Self.yAxisAllowance, 1)
        let barWidth = max(2, (plot / CGFloat(max(window.visibleCount, 1))) * Self.barHalfWidth * 2)
        return Chart {
            ForEach(points) { p in
                bar(p, tag: tags[p.index], dimmed: selected != nil && selected != p.index, width: barWidth)
            }
            if let selected {
                // The pop-up sits just above the selected bar, inside the plot, and opens away from the nearer edge
                // of the releases in view, so it's never cut off or drawn over the card's title or buttons.
                RuleMark(x: .value("Release", Double(selected) + 0.5),
                         yStart: .value("Downloads", 0), yEnd: .value("Downloads", releases[selected].totalDownloads))
                    .foregroundStyle(.clear)
                    .annotation(position: .top, alignment: tooltipAlignment(selected, window: window),
                                overflowResolution: .init(x: .disabled, y: .fit(to: .plot))) {
                        ChartTooltip(title: tags[selected], lines: ["\(releases[selected].totalDownloads.formatted()) downloads"])
                    }
            }
        }
        .chartXScale(domain: 0...Double(tags.count))
        .chartXSelection(value: $selectedX)
        .modifier(ScrollableReleaseAxis(window: window, scrollX: $scrollX))
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Int.self) { Text(n.compactFormatted) } } } }
        // Labels stay level and whole: the chart shows only as many releases as their labels fit.
        .chartXAxis {
            // A mark at the start of each release's slot, its label centred in the slot under the bar.
            // One more at the end, or the newest release, which has no mark after it, gets no label.
            AxisMarks(values: (0...tags.count).map(Double.init)) { v in
                // When the chart scrolls, macOS draws its scroller just below the plot; the labels sit below it
                // rather than under it.
                AxisValueLabel(centered: true, verticalSpacing: window.scrolls ? Self.scrollerClearance : nil) {
                    if let x = v.as(Double.self), tags.indices.contains(Int(x)) {
                        Text(tags[Int(x)]).font(Self.labelFont).lineLimit(1).fixedSize()
                    }
                }
            }
        }
    .chartForegroundStyleScale(domain: domain, range: BrandPalette.colors(for: domain))
        .chartLegend(position: .bottom, alignment: .leading)
        .frame(height: 280)
    }

    /// Leading-aligned (opening right) for releases in the first third of those in view, trailing for the last third.
    private func tooltipAlignment(_ index: Int, window: ReleaseWindow) -> Alignment {
        let range = window.scrolls ? window.visibleRange(start: Int(scrollX.rounded())) : 0..<window.count
        let position = Double(index - range.lowerBound) / Double(max(range.count - 1, 1))
        return position < 0.34 ? .leading : position > 0.66 ? .trailing : .center
    }

    private func bar(_ p: Point, tag: String, dimmed: Bool, width: CGFloat) -> some ChartContent {
        let value = Text("\(p.type), \((p.end - p.start).formatted()) downloads")
        return BarMark(x: .value("Release", Double(p.index) + 0.5), y: .value("Downloads", p.end - p.start),
                       width: .fixed(width))
            .foregroundStyle(by: .value("Asset Type", p.type))
            .opacity(dimmed ? 0.45 : 1.0)
            .accessibilityLabel(Text(tag))
            .accessibilityValue(value)
    }

    /// Which releases are showing, and Older / Newer buttons to page through the rest (a stepper pair like
    /// Screen Time's), so the chart can be moved with a mouse that has no sideways scrolling, the keyboard or VoiceOver.
    private func pager(_ window: ReleaseWindow, tags: [String]) -> some View {
        let range = window.visibleRange(start: Int(scrollX.rounded()))
        let first = tags[range.lowerBound], last = tags[range.upperBound - 1]
        return HStack {
            Text("\(first) – \(last) · \(window.visibleCount) of \(window.count) releases")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .accessibilityLabel("Showing \(first) to \(last), \(window.visibleCount) of \(window.count) releases")
            Spacer()
            ControlGroup {
                Button { page(window, by: -1) } label: { Label("Older Releases", systemImage: "chevron.left") }
                    .disabled(range.lowerBound == 0)
                    .help("Show older releases")
                Button { page(window, by: 1) } label: { Label("Newer Releases", systemImage: "chevron.right") }
                    .disabled(range.upperBound == window.count)
                    .help("Show newer releases")
            }
            .labelStyle(.iconOnly)
            .controlSize(.small)
            .fixedSize()
            .accessibilityIdentifier("releaseChartPager")
        }
    }

    private func page(_ window: ReleaseWindow, by direction: Int) {
        let target = Double(window.paged(from: Int(scrollX.rounded()), by: direction))
        selectedX = nil
        if reduceMotion { scrollX = target } else { withAnimation(.smooth) { scrollX = target } }
    }

    // MARK: Layout

    /// Half a bar's width, in releases (bars fill 64% of their slot).
    static let barHalfWidth = 0.32
    /// Room between the plot and the labels for the system scroller, when the chart scrolls.
    static let scrollerClearance: CGFloat = 16
    /// The axis labels' font, also used to measure them.
    static let labelFont = Font.caption2
    /// Room for the trailing y-axis labels ("1.2K") beside the plot.
    static let yAxisAllowance: CGFloat = 36

    static func widestLabel(_ tags: [String]) -> CGFloat {
        let font = NSFont.preferredFont(forTextStyle: .caption2)
        return tags.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max().map { ceil($0) } ?? 0
    }

    /// Every release's downloads by file type, stacked, and the file types in legend order.
    private func chartPoints(_ releases: [ReleaseRecord]) -> ([Point], [String]) {
        let topTypes = topFileTypes(limit: 6)
        let includeAux = CountingPolicy.includeAuxiliary
        let byRelease: [[String: Int]] = releases.map { release in
            var byType: [String: Int] = [:]
            for asset in release.assets where asset.isCounted(includeAuxiliary: includeAux) {
                let type = topTypes.contains(asset.fileExtension) ? asset.fileExtension : "other"
                byType[type, default: 0] += asset.downloadCount
            }
            return byType.isEmpty ? ["other": 0] : byType
        }
        let domain = typeDomain(byRelease)
        return (stacked(byRelease, order: domain), domain)
    }

    /// Each release's file types stacked bottom to top in `order`, so every type keeps its place and colour.
    private func stacked(_ byRelease: [[String: Int]], order: [String]) -> [Point] {
        byRelease.enumerated().flatMap { index, byType in
            var base = 0
            return order.compactMap { type -> Point? in
                guard let n = byType[type] else { return nil }
                defer { base += n }
                return Point(index: index, type: type, start: base, end: base + n)
            }
        }
    }

    /// File types in a fixed order (most downloaded first, "other" last) so each keeps its colour.
    private func typeDomain(_ byRelease: [[String: Int]]) -> [String] {
        var totals: [String: Int] = [:]
        for byType in byRelease { for (type, n) in byType { totals[type, default: 0] += n } }
        return totals.keys.sorted {
            if $0 == "other" { return false }
            if $1 == "other" { return true }
            return (totals[$0] ?? 0, $1) > (totals[$1] ?? 0, $0)
        }
    }

    private func label(for release: ReleaseRecord) -> String {
        release.draft ? "\(release.tagName) (draft)" : release.tagName
    }

    private func topFileTypes(limit: Int) -> Set<String> {
        var totals: [String: Int] = [:]
        let includeAux = CountingPolicy.includeAuxiliary
        for a in repository.allAssets where a.isCounted(includeAuxiliary: includeAux) {
            totals[a.fileExtension, default: 0] += a.downloadCount
        }
        return Set(totals.sorted { $0.value > $1.value }.prefix(limit).map(\.key))
    }
}

/// How many releases the Downloads per Release chart shows at once, and paging through the rest.
/// Each release gets a slot at least as wide as the widest label, so labels stay level and whole at any width.
struct ReleaseWindow: Equatable {
    let count: Int
    let visibleCount: Int

    /// Space between neighbouring labels.
    static let labelGap: CGFloat = 10
    /// A bar's slot is never narrower than this, however short the labels.
    static let minimumSlot: CGFloat = 26
    /// Fewest releases shown when the chart scrolls, even if long labels must then be thinned out.
    static let minimumVisible = 3

    init(count: Int, plotWidth: CGFloat, labelWidth: CGFloat) {
        self.count = count
        let slot = max(labelWidth + Self.labelGap, Self.minimumSlot)
        // Before the chart has been measured, show every release rather than guess.
        let fits = plotWidth > 0 ? Int(plotWidth / slot) : count
        visibleCount = min(count, max(Self.minimumVisible, fits))
    }

    /// Swift Charts traps when a scrollable axis's visible length covers the whole domain, so it scrolls only when some are hidden.
    var scrolls: Bool { visibleCount < count }

    /// The first release shown when the newest are in view.
    var newestStart: Int { max(0, count - visibleCount) }

    func clamped(_ start: Int) -> Int { min(max(0, start), newestStart) }

    /// The visible releases, as indices from the oldest.
    func visibleRange(start: Int) -> Range<Int> {
        let s = clamped(start)
        return s..<s + visibleCount
    }

    /// The first release one page older (-1) or newer (+1), keeping one release from the last page in view.
    func paged(from start: Int, by direction: Int) -> Int {
        clamped(clamped(start) + direction * max(1, visibleCount - 1))
    }
}

private struct ScrollableReleaseAxis: ViewModifier {
    let window: ReleaseWindow
    @Binding var scrollX: Double

    func body(content: Content) -> some View {
        if window.scrolls {
            content
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: Double(window.visibleCount))
                .chartScrollPosition(x: $scrollX)
                .chartScrollTargetBehavior(.valueAligned(unit: 1.0))
        } else {
            content
        }
    }
}

// MARK: - Download history

/// Downloads over the chosen range: each day's, with the week's average as a line, or the running total.
struct HistoryChart: View {
    enum Mode: String, CaseIterable, Identifiable {
        case daily = "Each Day"
        case total = "Running Total"
        var id: String { rawValue }
    }

    let repository: TrackedRepository
    var range: StatsRange = .all
    /// The Overview's chart is just the chart: the Downloads tab has the choices and notes.
    var showsControls = true
    @State private var mode: Mode = .daily
    @State private var selectedDate: Date?

    var body: some View {
        let start = range.start(now: .now)
        let series = mode == .daily ? Self.daily(repository, from: start) : RepositoryMetrics.clip(RepositoryMetrics.cumulativeSeries(repository), from: start)

        VStack(alignment: .leading, spacing: 10) {
            if showsControls {
                HStack {
                    BrandSegmentedPicker("Show", selection: $mode, options: Mode.allCases) { Text($0.rawValue) }
                        .frame(maxWidth: 260)
                    Spacer()
                    AddNoteButton(repository: repository)
                }
            }
            if series.count < (mode == .daily ? 1 : 2) {
                EmptySection(mode == .daily
                             ? "This chart needs figures from two different days. ElBee Stats saves them every time it refreshes."
                             : "This chart needs two refreshes. ElBee Stats refreshes by itself on the schedule in Settings › Tracking.")
            } else {
                // Room above for the release and note labels.
                chart(series).frame(height: 240).padding(.top, Space.l)
                if let caption = caption(series) {
                    Text(caption).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if showsControls { NotesList(repository: repository) }
        }
    }

    static func daily(_ repository: TrackedRepository, from start: Date?) -> [RepositoryMetrics.HistoryPoint] {
        let all = RepositoryMetrics.dailyDeltaSeries(repository)
        guard let start = start.map({ Calendar.current.startOfDay(for: $0) }) else { return all }
        return all.filter { $0.date >= start }
    }

    static func table(_ repository: TrackedRepository, range: StatsRange) -> ChartTable {
        let totals = Dictionary(RepositoryMetrics.cumulativeSeries(repository).map { (Calendar.current.startOfDay(for: $0.date), $0.value) },
                                uniquingKeysWith: { _, last in last })
        return ChartTable(columns: ["Day", "Downloads", "Total by then"], rows: daily(repository, from: range.start(now: .now)).reversed().map { p in
            [dayTitle(p), p.value.formatted(), totals[p.date]?.formatted() ?? "—"]
        })
    }

    private static func dayTitle(_ p: RepositoryMetrics.HistoryPoint) -> String {
        let day = p.date.formatted(date: .abbreviated, time: .omitted)
        guard let since = p.since else { return day }
        return "\(since.formatted(date: .abbreviated, time: .omitted)) – \(day)"
    }

    private func caption(_ series: [RepositoryMetrics.HistoryPoint]) -> String? {
        guard mode == .daily else { return nil }
        var parts: [String] = []
        if series.count >= 7 { parts.append("The line is the average of the 7 days before.") }
        if series.contains(where: { $0.since != nil }) {
            parts.append("Paler bars cover several days, because ElBee Stats wasn’t refreshing in between.")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private func chart(_ series: [RepositoryMetrics.HistoryPoint]) -> some View {
        let selected = selectedDate.flatMap { date in series.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }
        let shown = ReleaseMarker.range(of: series.map(\.date))
        let markers = shown.map { ReleaseMarker.markers(for: repository, in: $0) } ?? []
        let notes = NoteMarkerContent.notes(for: repository, in: shown)

        return Chart {
            switch mode {
            case .total:
                ForEach(series) { p in
                    AreaMark(x: .value("Time", p.date), y: .value("Downloads", p.value))
                        .foregroundStyle(.linearGradient(colors: [.accentColor.opacity(0.25), .accentColor.opacity(0.02)],
                                                         startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Time", p.date), y: .value("Downloads", p.value))
                        .foregroundStyle(Color.brandAccentLine)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
            case .daily:
                ForEach(series) { p in
                    BarMark(x: .value("Day", p.date, unit: .day), y: .value("Downloads", p.value))
                        .foregroundStyle((p.value >= 0 ? Color.brandAccent : Color.statusFailure).opacity(p.since == nil ? 1 : 0.4))
                }
                if series.count >= 7 {
                    ForEach(TrendSummary.withAverage(series)) { p in
                        LineMark(x: .value("Day", p.date, unit: .day), y: .value("Average of 7 days", p.movingAverage))
                            .foregroundStyle(BrandPalette.series[1])
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .interpolationMethod(.monotone)
                    }
                }
            }
            ReleaseMarkerContent(markers: markers, unit: mode == .daily ? .day : nil)
            NoteMarkerContent(notes: notes, unit: mode == .daily ? .day : nil)
            if let selected {
                RuleMark(x: .value("Time", selected.date, unit: mode == .daily ? .day : .second))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        ChartTooltip(
                            title: mode == .daily ? Self.dayTitle(selected) : selected.date.formatted(date: .abbreviated, time: .shortened),
                            lines: [mode == .daily ? Takeaway.count(selected.value, "download") : "\(selected.value.formatted()) downloads in all"])
                    }
            }
        }
        .chartXSelection(value: $selectedDate)
        .chartYScale(domain: .automatic(includesZero: mode == .daily))
        .chartXAxis { DateAxis.marks(for: series.map(\.date), isDaily: mode == .daily) }
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Int.self) { Text(n.compactFormatted) } } } }
    }
}

// MARK: - Visitors

/// People who looked at the repository or copied its code. GitHub shows this only to those who can change it, so for
/// anyone else's repository this is one line saying so.
struct TrafficSection: View {
    enum Kind: String, CaseIterable, Identifiable {
        case views = "Visits"
        case clones = "Copies of the Code"
        var id: String { rawValue }
    }

    let repository: TrackedRepository
    var range: StatsRange = .all
    @State private var kind: Kind = .views
    @State private var selectedDate: Date?

    var body: some View {
        if repository.trafficStatus == .available, let series = kind == .views ? repository.views : repository.clones {
            let points = series.points.filter { p in range.start(now: .now).map { p.timestamp >= $0 } ?? true }
            ChartCard(title: "Visitors", systemImage: "eye",
                      takeaway: kind == .views ? .views(series.count, people: series.uniques) : .clones(series.count, sources: series.uniques),
                      table: { ChartTable(columns: ["Day", kind.rawValue, differentLabel], rows: points.reversed().map {
                          [$0.timestamp.formatted(date: .abbreviated, time: .omitted), $0.count.formatted(), $0.uniques.formatted()]
                      }) }) {
                VStack(alignment: .leading, spacing: 10) {
                    BrandSegmentedPicker("Show", selection: $kind, options: Kind.allCases) { Text($0.rawValue) }
                        .frame(maxWidth: 300)
                    if points.isEmpty {
                        EmptySection("No days to show in this range.")
                    } else {
                        chart(points).frame(height: 220)
                    }
                    TrafficSourcesView(referrers: repository.referrers, paths: repository.popularPaths)
                }
            }
        } else {
            unavailable
        }
    }

    private var differentLabel: String { kind == .views ? "Different people" : "Different people or systems" }

    private func chart(_ points: [TrafficPoint]) -> some View {
        let selected = selectedDate.flatMap { d in points.min { abs($0.timestamp.timeIntervalSince(d)) < abs($1.timestamp.timeIntervalSince(d)) } }
        return Chart {
            ForEach(points) { p in
                LineMark(x: .value("Day", p.timestamp, unit: .day), y: .value("Count", p.count))
                    .foregroundStyle(by: .value("Series", kind.rawValue))
                    .symbol(by: .value("Series", kind.rawValue))
                LineMark(x: .value("Day", p.timestamp, unit: .day), y: .value("Count", p.uniques))
                    .foregroundStyle(by: .value("Series", differentLabel))
                    .symbol(by: .value("Series", differentLabel))
            }
            .interpolationMethod(.monotone)
            if let selected {
                RuleMark(x: .value("Day", selected.timestamp, unit: .day))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        ChartTooltip(title: selected.timestamp.formatted(date: .abbreviated, time: .omitted),
                                     lines: ["\(kind.rawValue): \(selected.count.formatted())", "\(differentLabel): \(selected.uniques.formatted())"])
                    }
            }
        }
        .chartXAxis { DateAxis.marks(for: points.map(\.timestamp), isDaily: true) }
        .chartForegroundStyleScale([kind.rawValue: Color.brandAccentLine, differentLabel: BrandPalette.series[1]])
        .chartXSelection(value: $selectedDate)
        .chartLegend(position: .bottom, alignment: .leading)
    }

    private var unavailable: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: "lock").foregroundStyle(.secondary)
            Text(repository.trafficStatus == .unauthenticated
                 ? "GitHub shows visitors only to people who can change a repository. If this one is yours, add a GitHub token to see them."
                 : repository.trafficStatus == .error
                 ? "Visitors couldn’t be loaded. \(repository.trafficMessage ?? "They’re asked for again at the next refresh.")"
                 : "GitHub shows visitors only to people who can change a repository. Your token doesn’t have that access here.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if repository.trafficStatus == .unauthenticated { SettingsLink { Text("Open Settings…") } }
        }
        .font(.callout)
        .padding(.top, Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Divider() }
    }
}

struct ChartTooltip: View {
    let title: String
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold))
            ForEach(lines, id: \.self) { Text($0).font(.caption).monospacedDigit() }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
    }
}
