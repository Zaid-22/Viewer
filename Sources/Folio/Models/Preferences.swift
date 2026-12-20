import SwiftUI

@MainActor final class Preferences: ObservableObject {
    @Published var fontSize: Double { didSet { save() } }
    @Published var serif: Bool { didSet { save() } }
    @Published var lineSpacing: Double { didSet { save() } }
    @Published var appearance: String { didSet { save() } }
    @Published var continuous: Bool { didSet { save() } }
    @Published var pdfDarkPages: Bool { didSet { save() } }
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedSize = defaults.double(forKey: "reading.fontSize")
        fontSize = storedSize == 0 ? 16 : min(30, max(11, storedSize))
        serif = defaults.bool(forKey: "reading.serif")
        lineSpacing = defaults.object(forKey: "reading.lineSpacing") == nil ? 4 : defaults.double(forKey: "reading.lineSpacing")
        let storedAppearance = defaults.string(forKey: "reading.appearance") ?? "system"
        appearance = ["system", "light", "dark"].contains(storedAppearance) ? storedAppearance : "system"
        continuous = defaults.object(forKey: "reading.continuous") == nil ? true : defaults.bool(forKey: "reading.continuous")
        pdfDarkPages = defaults.bool(forKey: "reading.pdfDarkPages")
    }
    var style: ReadingStyle { ReadingStyle(size: fontSize, serif: serif, spacing: lineSpacing) }
    var colorScheme: ColorScheme? { appearance == "dark" ? .dark : appearance == "light" ? .light : nil }
    private func save() {
        defaults.set(fontSize, forKey: "reading.fontSize"); defaults.set(serif, forKey: "reading.serif")
        defaults.set(lineSpacing, forKey: "reading.lineSpacing"); defaults.set(appearance, forKey: "reading.appearance")
        defaults.set(continuous, forKey: "reading.continuous")
        defaults.set(pdfDarkPages, forKey: "reading.pdfDarkPages")
    }
}
