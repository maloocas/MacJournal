import SwiftUI

struct SidebarTabOrder: RawRepresentable, Equatable {
    typealias Tab = ContentView.Tab
    private static let folder = "@unused"
    private(set) var tabs: [Tab] = []
    private(set) var unused: [Tab] = []

    init(rawValue: String = "") {
        var remaining = Tab.allCases
        var inFolder = false
        for name in rawValue.split(separator: "|") {
            if name == Self.folder {
                inFolder = true
                continue
            }
            guard let tab = Tab(rawValue: String(name)), let index = remaining.firstIndex(of: tab) else { continue }
            remaining.remove(at: index)
            if inFolder { unused.append(tab) } else { tabs.append(tab) }
        }
        tabs.append(contentsOf: remaining)
    }

    var rawValue: String {
        var names = tabs.map(\.rawValue)
        if !unused.isEmpty {
            names.append(Self.folder)
            names.append(contentsOf: unused.map(\.rawValue))
        }
        return names.joined(separator: "|")
    }

    // Row numbers include the folder header. Dropping on it switches sections.
    mutating func move(from source: Int, to destination: Int) {
        let header = tabs.count
        if source < header {
            let tab = tabs.remove(at: source)
            if destination < header {
                tabs.insert(tab, at: destination)
            } else {
                unused.insert(tab, at: destination == header ? unused.count : destination - header - 1)
            }
        } else {
            let tab = unused.remove(at: source - header - 1)
            if destination <= header {
                tabs.insert(tab, at: destination)
            } else {
                unused.insert(tab, at: destination - header - 1)
            }
        }
    }
}

struct SidebarTabs: View {
    @Binding var selectedTab: ContentView.Tab
    @EnvironmentObject private var themeManager: ThemeManager
    @AppStorage("sidebarTabOrder") private var order = SidebarTabOrder()
    @AppStorage("sidebarUnusedExpanded") private var expanded = false
    @Namespace private var highlight
    @GestureState private var drag: Drag?

    private struct Drag {
        let source: Int
        let destination: Int
        let translation: CGFloat
        let header: Int

        init(source: Int, value: DragGesture.Value, pitch: CGFloat, header: Int, visibleChildren: Int) {
            self.source = source
            self.header = header
            let last = header + visibleChildren
            let hovered = Int(floor(value.location.y / pitch))
            // Dragging past a closed folder still allows moving to the bottom of the main list.
            let limit = hovered > last && visibleChildren == 0 ? header - 1 : last
            destination = min(limit, max(0, hovered))
            translation = min(max(value.translation.height, -CGFloat(source) * pitch), CGFloat(limit - source) * pitch)
        }

        var switchingSections: Bool {
            source < header ? destination >= header : destination <= header
        }

        func offset(for index: Int, pitch: CGFloat) -> CGFloat {
            guard !switchingSections else { return 0 }
            if index == source { return translation }
            if index > source && index <= destination { return -pitch }
            if index < source && index >= destination { return pitch }
            return 0
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let header = order.tabs.count
            let children = expanded ? order.unused.count : 0
            let rowCount = header + 1 + children
            let pitch = min(42, max(2, (geometry.size.height + 2) / CGFloat(rowCount)))
            VStack(spacing: 2) {
                tabRows(order.tabs, start: 0, pitch: pitch, header: header, children: children)
                folder(height: pitch - 2, header: header)
                if expanded {
                    tabRows(order.unused, start: header + 1, pitch: pitch, header: header, children: children)
                }
            }
            .coordinateSpace(name: "sidebarTabs")
            .animation(.snappy(duration: 0.35), value: selectedTab)
        }
    }

    private func folder(height: CGFloat, header: Int) -> some View {
        let targeted = drag?.destination == header
        let title: String
        if let drag, targeted {
            title = drag.source < header ? "Move here" : "Move out"
        } else {
            title = "Unused"
        }
        let containsSelection = !expanded && order.unused.contains(selectedTab)
        let colors = themeManager.colors
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) { expanded.toggle() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: expanded ? "folder.fill" : "folder")
                    .frame(width: 18)
                Text(title)
                    .textCase(.uppercase)
                    .tracking(1.5)
                Spacer()
                Text("\(order.unused.count)").monospacedDigit()
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(targeted || containsSelection ? colors.accent : colors.textSecondary)
            .padding(.horizontal, 16)
            .frame(height: height)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(colors.accent.opacity(targeted ? 0.22 : containsSelection ? 0.12 : 0))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Unused, \(order.unused.count) tabs")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .help("Drop a tab here to move it into Unused. Expand to drag tabs back out.")
    }

    private func tabRows(_ tabs: [ContentView.Tab], start: Int, pitch: CGFloat, header: Int, children: Int) -> some View {
        ForEach(Array(tabs.enumerated()), id: \.element) { offset, tab in
            let index = start + offset
            let isDragging = drag?.source == index
            let crossing = drag?.switchingSections == true
            row(tab, height: pitch - 2, nested: index > header)
                .highPriorityGesture(reorder(index: index, pitch: pitch, header: header, children: children))
                .background {
                    if isDragging {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(themeManager.colors.surface)
                            .shadow(color: .black.opacity(0.3), radius: 5, y: 2)
                    }
                }
                .overlay(alignment: .top) {
                    if crossing && drag?.destination == index {
                        themeManager.colors.accent.frame(height: 2).padding(.horizontal, 8)
                    }
                }
                .opacity(isDragging && crossing ? 0.4 : 1)
                .offset(y: drag?.offset(for: index, pitch: pitch) ?? 0)
                .zIndex(isDragging ? 1 : 0)
                .animation(isDragging ? nil : .easeOut(duration: 0.14), value: drag?.destination)
        }
    }

    private func row(_ tab: ContentView.Tab, height: CGFloat, nested: Bool) -> some View {
        let selected = selectedTab == tab
        return Button {
            withAnimation(.snappy(duration: 0.35)) { selectedTab = tab }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: tab.icon)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .frame(width: 18)
                    .foregroundColor(selected ? themeManager.colors.accent : themeManager.colors.textSecondary)
                Text(tab.rawValue)
                    .font(.system(size: nested ? 12 : 13, weight: selected ? .semibold : .regular))
                    .textCase(.uppercase)
                    .tracking(nested ? 1 : 1.5)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, nested ? 34 : 16)
            .padding(.trailing, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .foregroundColor(selected ? themeManager.colors.textPrimary : themeManager.colors.textSecondary)
            .contentShape(Rectangle())
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(themeManager.colors.accent.opacity(0.12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(themeManager.colors.accent.opacity(0.25), lineWidth: 1)
                        }
                        .matchedGeometryEffect(id: "sidebarHighlight", in: highlight)
                }
            }
        }
        .buttonStyle(.plain)
        .help("Click to open \(tab.rawValue) or drag up or down to reorder")
    }

    private func reorder(index: Int, pitch: CGFloat, header: Int, children: Int) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("sidebarTabs"))
            .updating($drag) { value, state, _ in
                state = Drag(source: index, value: value, pitch: pitch, header: header, visibleChildren: children)
            }
            .onEnded { value in
                let target = Drag(source: index, value: value, pitch: pitch, header: header, visibleChildren: children).destination
                guard index != target else { return }
                order.move(from: index, to: target)
            }
    }
}
