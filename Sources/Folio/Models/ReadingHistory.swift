import Foundation
import SwiftData
import Observation

/// Store a UTF-16 character anchor instead of a pixel offset so text can reflow.
struct TextReadingState: Codable, Equatable {
    var character: Int
    var progress: Double
}

struct PDFReadingState: Codable, Equatable {
    var page = 0
    var x: Double = 0
    var y: Double = 0
    var scale: Double = 1
    var fit = "page"
    var layout = "continuous"
    var readingMode = false
    var sidebarVisible = true
    var scrollX: Double = 0
    var scrollY: Double = 0
    var viewportWidth: Double = 0
    var viewportHeight: Double = 0
    var bookmarks: [Int] = []
}

// Explicit equivalent of @Model, using public SwiftData/Observation APIs.
// Keeps the CLT build usable on toolchains that omit SwiftDataMacros.
final class DocumentHistoryEntry: PersistentModel {
    var persistentBackingData: any BackingData<DocumentHistoryEntry> = DocumentHistoryEntry.createBackingData()
    private let registrar = ObservationRegistrar()
    init(backingData: any BackingData<DocumentHistoryEntry>) { persistentBackingData = backingData }
    static var schemaMetadata: [Schema.PropertyMetadata] {
        [
            .init(name: "identifier", keypath: \DocumentHistoryEntry.identifier, defaultValue: "", metadata: Schema.Attribute(.unique)),
            .init(name: "path", keypath: \DocumentHistoryEntry.path, defaultValue: ""),
            .init(name: "name", keypath: \DocumentHistoryEntry.name, defaultValue: ""),
            .init(name: "kind", keypath: \DocumentHistoryEntry.kind, defaultValue: "pdf"),
            .init(name: "accessBookmark", keypath: \DocumentHistoryEntry.accessBookmark, defaultValue: nil),
            .init(name: "opened", keypath: \DocumentHistoryEntry.opened, defaultValue: Date.distantPast),
            .init(name: "pinned", keypath: \DocumentHistoryEntry.pinned, defaultValue: false),
            .init(name: "readingData", keypath: \DocumentHistoryEntry.readingData, defaultValue: nil),
            .init(name: "pageCount", keypath: \DocumentHistoryEntry.pageCount, defaultValue: 0),
        ]
    }
    var identifier: String {
        get { registrar.access(self, keyPath: \.identifier); return getValue(forKey: \.identifier) }
        set { registrar.withMutation(of: self, keyPath: \.identifier) { setValue(forKey: \.identifier, to: newValue) } }
    }
    var path: String {
        get { registrar.access(self, keyPath: \.path); return getValue(forKey: \.path) }
        set { registrar.withMutation(of: self, keyPath: \.path) { setValue(forKey: \.path, to: newValue) } }
    }
    var name: String {
        get { registrar.access(self, keyPath: \.name); return getValue(forKey: \.name) }
        set { registrar.withMutation(of: self, keyPath: \.name) { setValue(forKey: \.name, to: newValue) } }
    }
    var kind: String {
        get { registrar.access(self, keyPath: \.kind); return getValue(forKey: \.kind) }
        set { registrar.withMutation(of: self, keyPath: \.kind) { setValue(forKey: \.kind, to: newValue) } }
    }
    var accessBookmark: Data? {
        get { registrar.access(self, keyPath: \.accessBookmark); return getValue(forKey: \.accessBookmark) }
        set { registrar.withMutation(of: self, keyPath: \.accessBookmark) { setValue(forKey: \.accessBookmark, to: newValue) } }
    }
    var opened: Date {
        get { registrar.access(self, keyPath: \.opened); return getValue(forKey: \.opened) }
        set { registrar.withMutation(of: self, keyPath: \.opened) { setValue(forKey: \.opened, to: newValue) } }
    }
    var pinned: Bool {
        get { registrar.access(self, keyPath: \.pinned); return getValue(forKey: \.pinned) }
        set { registrar.withMutation(of: self, keyPath: \.pinned) { setValue(forKey: \.pinned, to: newValue) } }
    }
    var readingData: Data? {
        get { registrar.access(self, keyPath: \.readingData); return getValue(forKey: \.readingData) }
        set { registrar.withMutation(of: self, keyPath: \.readingData) { setValue(forKey: \.readingData, to: newValue) } }
    }
    var pageCount: Int {
        get { registrar.access(self, keyPath: \.pageCount); return getValue(forKey: \.pageCount) }
        set { registrar.withMutation(of: self, keyPath: \.pageCount) { setValue(forKey: \.pageCount, to: newValue) } }
    }
    init(identifier: String = UUID().uuidString, path: String, name: String, kind: String,
         accessBookmark: Data? = nil, opened: Date = .now, pinned: Bool = false) {
        self.identifier = identifier; self.path = path; self.name = name; self.kind = kind
        self.accessBookmark = accessBookmark; self.opened = opened; self.pinned = pinned
        readingData = nil; pageCount = 0
    }
}
