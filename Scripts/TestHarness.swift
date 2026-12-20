// Minimal assertion adapter for Macs with command-line Swift but without Xcode/XCTest.
// The same DocumentTests.swift cases are used by the native Xcode XCTest target.
import Foundation
import AppKit
class XCTestCase {}
private var failures: [String] = []
func XCTFail(_ message: String = "Assertion failed", file: StaticString = #filePath, line: UInt = #line) { failures.append("\(file):\(line): \(message)") }
func XCTAssertTrue(_ expression: @autoclosure () throws -> Bool, _ message: String = "Expected true", file: StaticString = #filePath, line: UInt = #line) { do { if try !expression() { XCTFail(message, file:file,line:line) } } catch { XCTFail("\(error)",file:file,line:line) } }
func XCTAssertFalse(_ expression: @autoclosure () throws -> Bool, _ message: String = "Expected false", file: StaticString = #filePath, line: UInt = #line) { do { if try expression() { XCTFail(message,file:file,line:line) } } catch { XCTFail("\(error)",file:file,line:line) } }
func XCTAssertEqual<T: Equatable>(_ lhs: @autoclosure () throws -> T, _ rhs: @autoclosure () throws -> T, file: StaticString = #filePath, line: UInt = #line) { do { let a = try lhs(), b = try rhs(); if a != b { XCTFail("\(a) != \(b)",file:file,line:line) } } catch { XCTFail("\(error)",file:file,line:line) } }
func XCTAssertGreaterThan<T: Comparable>(_ lhs: T, _ rhs: T, file: StaticString = #filePath, line: UInt = #line) { if lhs <= rhs { XCTFail("\(lhs) is not > \(rhs)",file:file,line:line) } }
func XCTAssertGreaterThanOrEqual<T: Comparable>(_ lhs: T, _ rhs: T, file: StaticString = #filePath, line: UInt = #line) { if lhs < rhs { XCTFail("\(lhs) is not >= \(rhs)",file:file,line:line) } }
func XCTAssertNil<T>(_ value: T?, file: StaticString = #filePath, line: UInt = #line) { if value != nil { XCTFail("Expected nil",file:file,line:line) } }
func XCTAssertNotNil<T>(_ value: T?, file: StaticString = #filePath, line: UInt = #line) { if value == nil { XCTFail("Unexpected nil",file:file,line:line) } }
func XCTAssertThrowsError<T>(_ expression: @autoclosure () throws -> T, _ message: String = "Expected error", file: StaticString = #filePath, line: UInt = #line) { do { _ = try expression(); XCTFail(message,file:file,line:line) } catch {} }
func XCTUnwrap<T>(_ value: T?, file: StaticString = #filePath, line: UInt = #line) throws -> T { if let value { return value }; XCTFail("Unexpected nil",file:file,line:line); throw NSError(domain:"FolioTests",code:1) }
@main struct TestRunner {
    @MainActor static func main() async {
        let tests = DocumentTests()
        let cases: [(String, () async throws -> Void)] = [
            ("Moved files cannot reuse unrelated bookmarks", { try tests.testMovedFileDoesNotReuseUnrelatedBookmark() }),
            ("Cancelled PDF results stay cleared", { try await tests.testPDFSearchIgnoresSupersededResults() }),
            ("HidingMarkupRestoresSelection", { try tests.testHidingMarkupRestoresSelection() }),
            ("BookmarkRemovalAndIdleCheckpoint", { try tests.testBookmarkRemovalAndIdleCheckpoint() }),
            ("LibrarySearchKeepsReaderHiddenAndTabsInOrder", { try await tests.testLibrarySearchKeepsReaderHiddenAndTabsInOrder() }),
            ("ShareUsesVisibleEditsAfterSavingCopy", { try tests.testShareUsesVisibleEditsAfterSavingCopy() }),
            ("TextReaderRestoresAtNarrowerWidth", { try tests.testTextReaderRestoresAtNarrowerWidth() }),
            ("TextHistorySurvivesRestartAndMove", { try tests.testTextHistorySurvivesRestartAndMove() }),
            ("CaseSensitiveTextSearch", { tests.testCaseSensitiveTextSearch() }),
            ("FolderSearchAndTextProgress", { tests.testFolderSearchAndTextProgress() }),
            ("Live ink has visible antialiased pixels before pointer-up", { try tests.testLiveInkRendersBeforeMouseUpWithAntialiasedEdges() }),
            ("Pen preview follows Retina scale without changing geometry", { try tests.testInkPreviewTracksRetinaScaleWithoutChangingStrokeGeometry() }),
            ("Fine ink smooths pixel steps at different zoom levels", { try tests.testFineInkSmoothsPixelStepsAtDifferentZoomLevels() }),
            ("Pen and marker retain subpixel samples and opacity", { try tests.testPenAndMarkerRetainSubpixelSamplesAndOpacity() }),
            ("Save original repeatedly and undo from the saved state", { try tests.testSaveOriginalRoundTripAndUndoAfterRepeatedSaves() }),
            ("External PDF changes are preserved with edits still unsaved", { try tests.testOriginalSaveRejectsExternalChangesAndKeepsEdits() }),
            ("Failed original saves retain edits and do not recreate missing files", { try tests.testOriginalSaveFailureDoesNotClearDirtyStateOrRecreateMissingFile() }),
            ("Pen retains its vector layer and avoids redundant UI refreshes", { try tests.testPenRetainsVectorLayerUntilPageDrawAndDoesNotRepublishUnchangedState() }),
            ("Page draw acknowledges only committed ink from that frame", { try tests.testPageDrawAcknowledgementCannotRemoveANewerStroke() }),
            ("Dark PDF pages preserve files, ink, and independent preference", { try tests.testPDFDarkPagesPersistIndependentlyAndPreserveDocument() }),
            ("Smooth ink geometry survives export", { try tests.testSmoothedInkPreservesEndpointsAndExport() }),
            ("Reading mode retains tools and colors", { tests.testReadingModeKeepsPenAndIndependentColors() }),
            ("Appearance persistence and fallback", { try tests.testAppearancePersistsAndInvalidValueUsesSystem() }),
            ("Home filters and sorting", { tests.testHomeFiltersAndSortAcrossFormats() }),
            ("Home page progress bounds", { tests.testHomeReadingProgressClampsChangedPageCounts() }),
            ("Share original formats and cleanup", { try await tests.testShareCopiesAllFormatsAndCleansUp() }),
            ("Share annotated copy preserves original and dirty state", { try await tests.testSharingIncludesAnnotationsWithoutSavingOriginal() }),
            ("Document kinds", { try tests.testDocumentKindsAreCaseInsensitive() }),
            ("Markdown structure", { tests.testMarkdownStructure() }),
            ("Markdown setext and fences", { tests.testSetextHeadingsAndUnterminatedFence() }),
            ("Markdown inline formatting", { tests.testMarkdownInlineFormatting() }),
            ("Source and unsafe links", { tests.testMarkdownSourceAndUnsafeLinks() }),
            ("Long Markdown", { try tests.testLongMarkdown() }),
            ("Word structure", { try tests.testWordFormattingAndStructure() }),
            ("Word image and table rendering", { try tests.testWordRenderingIncludesImageAndNativeTable() }),
            ("Stored ZIP", { try tests.testStoredZIP() }),
            ("Invalid Word files", { tests.testInvalidWordFilesFailClearly() }),
            ("Truncated ZIP", { try tests.testTruncatedZIPNeverCrashes() }),
            ("ZIP CRC integrity", { try tests.testZIPIntegrityCheck() }),
            ("Missing files and text encoding", { tests.testMissingAndInvalidEncoding() }),
            ("Searchable PDF", { try tests.testSearchablePDF() }),
            ("500-page PDF", { try tests.testLargePDF() }),
            ("Scanned PDF", { try tests.testScannedPDFHasNoSearchableText() }),
            ("Locked PDF", { try tests.testLockedPDF() }),
            ("Unicode search", { tests.testUnicodeSearchUsesUTF16Ranges() }),
            ("Tabs and duplicate opening", { try await tests.testTabLifecycleAndDuplicateOpening() }),
            ("Recents and preferences", { try tests.testRecentPinningAndPreferences() }),
            ("Text reader search and resizing", { try await tests.testTextReaderSearchAndResize() }),
            ("Permissions and size limits", { try tests.testPermissionAndOversizeFailures() }),
            ("Close while loading", { try await tests.testClosingLoadingTabIsSafe() }),
            ("History survives restart", { try tests.testHistoryPersistsAllReadingSettings() }),
            ("History reauthorization preserves originals", { try tests.testHistoryReauthorizationAndRemovalPreserveOriginal() }),
            ("Resume reuses an open document", { try await tests.testResumeReusesOpenTabWithoutResolvingBookmark() }),
            ("Resume without usable bookmark", { try tests.testResumeFallbackWithInvalidOrMissingBookmark() }),
            ("Stale bookmarks and moved-file history", { try tests.testStaleBookmarkRefreshPersistsMovedPathAndReadingState() }),
            ("Reauthorize an already open document", { try await tests.testReauthorizationRefreshesAlreadyOpenHistoryEntry() }),
            ("Missing and denied resume keeps history", { try tests.testResumeMissingAndDeniedFilesKeepHistory() }),
            ("Resume closed PDF from persistent history", { try await tests.testResumeClosedDocumentFromPersistentHistory() }),
            ("Annotation undo, export, and original protection", { try tests.testAnnotationUndoExportAndOriginalProtection() }),
            ("Locked PDF annotation permissions", { try tests.testLockedPDFCannotBeAnnotated() }),
            ("Reading restoration and bookmarks", { try tests.testPendingRestoreAndBookmarks() }),
            ("Legacy history and missing file recovery", { try tests.testLegacyHistoryMigrationAndMissingFile() }),
            ("Exact scroll restoration in a window", { try tests.testExactScrollRestorationInWindow() }),
            ("Pen and marker gestures on a rotated page", { try tests.testPenAndMarkerMouseGesturesOnRotatedPage() }),
            ("Pen dots and final pointer position", { try tests.testPenTapAndMouseUpEndpoint() }),
            ("Pen preview and cancellation", { try tests.testPenPreviewCancellationDoesNotMutatePDF() }),
            ("Pen leaves and reenters page", { try tests.testPenDoesNotBridgeOutsidePage() }),
            ("Long pen gesture and zoom cancellation", { try tests.testPenLongStrokeAndZoomCancellation() }),
            ("Pen dot survives export and renders", { try tests.testPenDotRendersAfterExport() }),
            ("Per-document stroke width", { try tests.testStrokeWidthBelongsToEachDocument() }),
            ("Eraser geometry and protected annotations", { try tests.testEraserGeometryAndProtectedAnnotations() }),
            ("Eraser drag undo and redo", { try tests.testEraserDragGroupsUndoAndRedo() }),
            ("Eraser cancellation and empty clicks", { try tests.testEraserCancellationAndEmptyClick() }),
            ("Eraser highlights, rotation, and export", { try tests.testEraserExistingHighlightsExportAndRotation() }),
            ("Eraser reopened ink geometry", { try tests.testEraserWorksOnReopenedInk() }),
            ("PDF navigation and zoom", { try tests.testPDFNavigationAndZoom() }),
            ("Pinch during markup preserves tool, anchor and stroke", { try tests.testMagnifyWhileDrawingKeepsToolAnchorAndStroke() }),
            ("Committed ink tracks display scale after zoom and redo", { try await tests.testCommittedInkUsesDisplayResolutionAfterZoomAndRedo() })
        ]
        // Isolate AppKit/PDFKit run-loop and tile state between cases. In restricted
        // command-line sessions, a deferred GPU tile teardown can crash the next test.
        guard CommandLine.arguments.count == 2 else {
            var failed = 0
            for (index, test) in cases.enumerated() {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
                process.arguments = [String(index)]
                do {
                    try process.run(); process.waitUntilExit()
                    if process.terminationStatus != 0 { failed += 1; print("FAILED PROCESS: \(test.0)") }
                } catch { failed += 1; print("Could not run \(test.0): \(error)") }
            }
            print("\(cases.count) cases, \(failed) failed cases")
            exit(failed == 0 ? 0 : 1)
        }
        guard let index = Int(CommandLine.arguments[1]), cases.indices.contains(index) else { exit(2) }
        _ = NSApplication.shared
        for (name, run) in [cases[index]] {
            let before = failures.count
            do { try await run() } catch { XCTFail("\(name): \(error)") }
            print("\(failures.count == before ? "PASS" : "FAIL") \(name)"); fflush(stdout)
            failures.dropFirst(before).forEach { print($0) }; fflush(stdout)
        }
        exit(failures.isEmpty ? 0 : 1)
    }
}
