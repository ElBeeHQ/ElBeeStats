import Charts
import SwiftUI

/// A section of a page: what it shows in a plain sentence, the numbers behind it, then the chart. The chart can be
/// read as a table instead. VoiceOver reads the sentence before the chart.
struct ChartCard<Content: View>: View {
    let title: String
    var subtitle: String = ""
    let systemImage: String
    /// The sentence. Without one, the title is the heading.
    var takeaway: Takeaway? = nil
    /// How to read the chart, or what isn't in it. On the page, not in a tooltip.
    var explanation: String? = nil
    /// The chart's figures, built only when asked for.
    var table: (() -> ChartTable)? = nil
    /// The page's first and largest section.
    var isLead = false
    @ViewBuilder var content: Content
    @State private var showsTable = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .top, spacing: Space.m) {
                heading
                Spacer(minLength: 0)
                if table != nil {
                    Button { showsTable.toggle() } label: {
                        Label(showsTable ? "Show Chart" : "Show as Table", systemImage: showsTable ? "chart.bar" : "tablecells")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help(showsTable ? "Show the chart" : "Show these figures as a table")
                }
            }
            if showsTable, let table {
                ChartTableView(table: table())
            } else {
                content
            }
            if let explanation {
                Text(explanation).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, isLead ? 0 : Space.l)
        .padding(.bottom, Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { if !isLead { Divider() } }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label(title, systemImage: systemImage)
                .font(takeaway == nil ? .headline : .subheadline.weight(.medium))
                .foregroundStyle(takeaway == nil ? .primary : .secondary)
            if let takeaway {
                Text(takeaway.headline).font(isLead ? .title.weight(.semibold) : .title3.weight(.semibold))
                if let detail = takeaway.detail { Text(detail).font(isLead ? .body : .callout).foregroundStyle(.secondary) }
            }
            if !subtitle.isEmpty { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([title + "."] + [takeaway?.spoken, subtitle.isEmpty ? nil : subtitle].compactMap { $0 }).joined(separator: " "))
        .accessibilityAddTraits(.isHeader)
    }
}

/// A chart's figures in rows. The first column is text, the rest are numbers.
struct ChartTable {
    let columns: [String]
    let rows: [[String]]
}

struct ChartTableView: View {
    let table: ChartTable

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            row(table.columns).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            Divider()
            if table.rows.count > 12 {
                ScrollView { rows }.frame(height: 300)
            } else {
                rows
            }
            HStack {
                Text(Takeaway.count(table.rows.count, "row")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Copy Table") {
                    Clipboard.copy(([table.columns] + table.rows).map { $0.joined(separator: "\t") }.joined(separator: "\n"))
                }
                .controlSize(.small)
                .help("Copy it to paste into Numbers or another spreadsheet")
            }
        }
    }

    private var rows: some View {
        LazyVStack(spacing: Space.s) {
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, values in
                row(values)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(zip(table.columns, values).map { "\($0): \($1)" }.joined(separator: ", "))
            }
        }
    }

    private func row(_ values: [String]) -> some View {
        HStack(spacing: Space.m) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                Text(value).monospacedDigit().lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: index == 0 ? .leading : .trailing)
            }
        }
    }
}

/// A few figures in a ruled row, each with its name and a line saying what it is or since when.
struct FigureRow: View {
    struct Figure: Identifiable {
        let title: String
        let value: String
        var note: String = ""
        var isRise = false
        var id: String { title }
    }

    let figures: [Figure]

    var body: some View {
        // One row filling the width when they all fit; a grid alone would leave empty columns on a wide page.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Space.l) {
                ForEach(figures) { cell($0).frame(minWidth: 170, idealWidth: 170, maxWidth: .infinity, alignment: .leading) }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: Space.l, alignment: .topLeading)], alignment: .leading, spacing: Space.l) {
                ForEach(figures) { cell($0).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        .padding(.top, Space.l)
        .overlay(alignment: .top) { Divider() }
    }

    private func cell(_ figure: Figure) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(figure.title).font(.callout).foregroundStyle(.secondary)
            Text(figure.value)
                .font(.title2.weight(.semibold).monospacedDigit())
                .foregroundStyle(figure.isRise ? Color.statusRise : .primary)
                .contentTransition(.numericText())
            if !figure.note.isEmpty {
                Text(figure.note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The one choice of how far back a page looks, shared by its tabs.
struct RangePicker: View {
    @AppStorage(SettingsKeys.statsRange) private var range = StatsRange.month

    var body: some View {
        BrandSegmentedPicker("How far back to look", selection: $range, options: StatsRange.allCases) { Text($0.title) }
            .frame(maxWidth: 420)
    }
}

/// A scrolling page with the same margins on every tab.
struct PageScroll<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) { content }
                .padding(.horizontal, Space.l + Space.s)
                .padding(.vertical, Space.l)
                .frame(maxWidth: 1100, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
    }
}

/// Two sections side by side where there's room.
struct SideBySide<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: Space.xl, alignment: .top)], alignment: .leading, spacing: Space.l) { content }
    }
}

/// Says why a chart isn't there yet, and what would bring it.
struct EmptySection: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The usual dates along the bottom of a chart, without one so close to the right edge that it would be cut short
/// ("28…"). Its line stays.
enum DateAxis {
    /// `isDaily`: bars cover the whole of their day, so the chart ends a day after the last one starts.
    @AxisContentBuilder
    static func marks(for dates: [Date], isDaily: Bool = false) -> some AxisContent {
        let first = dates.min()
        let end = dates.max().map { isDaily ? $0.addingTimeInterval(86_400) : $0 }
        AxisMarks { mark in
            AxisGridLine()
            AxisTick()
            if !isCutShort(mark.as(Date.self), first: first, end: end) {
                AxisValueLabel()
            }
        }
    }

    nonisolated static func isCutShort(_ date: Date?, first: Date?, end: Date?) -> Bool {
        guard let date, let first, let end, end > first else { return false }
        return date.timeIntervalSince(first) / end.timeIntervalSince(first) > 0.93
    }
}
