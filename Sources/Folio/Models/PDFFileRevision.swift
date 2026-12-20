import Foundation
import CryptoKit

/// Compare the actual file contents, including changes that preserve size and date.
struct PDFFileRevision: Equatable, Sendable {
    private let digest: [UInt8]
    init(data: Data) { digest = Array(SHA256.hash(data: data)) }

    typealias WriteCoordinator = (URL, (URL) throws -> Void) throws -> Void

    func replace(at url: URL, with data: Data, coordinate: WriteCoordinator = Self.coordinateWrite) throws -> PDFFileRevision {
        try coordinate(url.resolvingSymlinksInPath()) { target in
            let current = try Data(contentsOf: target)
            guard PDFFileRevision(data: current) == self else { throw PDFSaveError.changedOutsideViewer }
            try data.write(to: target, options: .atomic)
        }
        return PDFFileRevision(data: data)
    }

    static func coordinateWrite(at url: URL, action: (URL) throws -> Void) throws {
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var writeError: Error?
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
            do { try action(target) } catch { writeError = error }
        }
        if let error = coordinationError { throw error }
        if let error = writeError { throw error }
    }
}

enum PDFSaveError: LocalizedError {
    case changedOutsideViewer
    case missingOriginalRevision
    var errorDescription: String? {
        switch self {
        case .changedOutsideViewer:
            return "This PDF changed outside Viewer. Save a copy to keep both versions."
        case .missingOriginalRevision:
            return "The original PDF could not be verified. Save a copy to keep your changes."
        }
    }
}
