import SwiftUI

struct SectionColorPicker: View {
    private struct Swatch: Identifiable {
        let name: String
        let id: UInt32

        init(_ name: String, _ rgb: UInt32) {
            self.name = name
            id = rgb
        }
    }

    private static let swatches: [Swatch] = [
        Swatch("Red", 0xFF0000), Swatch("Orange", 0xFF6600), Swatch("Amber", 0xFFBF00), Swatch("Yellow", 0xFFFF00),
        Swatch("Lime", 0x80FF00), Swatch("Green", 0x00FF00), Swatch("Spring Green", 0x00FF80), Swatch("Cyan", 0x00FFFF),
        Swatch("Sky Blue", 0x00AAFF), Swatch("Azure", 0x0055FF), Swatch("Blue", 0x0000FF), Swatch("Indigo", 0x5800FF),
        Swatch("Violet", 0xA000FF), Swatch("Magenta", 0xFF00FF), Swatch("Pink", 0xFF00A0), Swatch("Rose", 0xFF0055),
        Swatch("White", 0xFFFFFF), Swatch("Light Grey", 0xAAAAAA), Swatch("Dark Grey", 0x555555), Swatch("Black", 0x000000),
    ]
    private static let columns = Array(repeating: GridItem(.fixed(30), spacing: 8), count: 4)

    @EnvironmentObject private var themeManager: ThemeManager
    let title: String
    @Binding var selection: UInt32?
    @State private var isPresented = false

    var body: some View {
        Button { isPresented.toggle() } label: {
            Capsule()
                .fill(selection.map(Color.init(rgb:)) ?? themeManager.colors.accent)
                .overlay(Capsule().strokeBorder(themeManager.colors.textSecondary.opacity(0.45)))
                .frame(width: 38, height: 17)
                .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Color for \(title)")
        .accessibilityValue(selectionName)
        .help("Choose section color")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Section Color").font(.headline)
                LazyVGrid(columns: Self.columns, spacing: 8) {
                    ForEach(Self.swatches) { swatch in
                        swatchButton(swatch)
                    }
                }
            }
            .padding(12)
        }
    }

    private var selectionName: String {
        guard let selection else { return "App accent" }
        return Self.swatches.first { $0.id == selection }?.name ?? "Custom color"
    }

    private func swatchButton(_ swatch: Swatch) -> some View {
        let isSelected = selection == swatch.id
        return Button {
            selection = swatch.id
            isPresented = false
        } label: {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(rgb: swatch.id))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(themeManager.colors.textSecondary.opacity(0.45)))
                .overlay {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 17, height: 17)
                            .background(.black, in: Circle())
                    }
                }
                .frame(height: 30)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(swatch.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(swatch.name)
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
