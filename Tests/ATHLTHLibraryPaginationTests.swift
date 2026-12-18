import Foundation
import XCTest
import UIKit
import Darwin
@testable import ATHLTH

@MainActor
final class ATHLTHLibraryPaginationTests: XCTestCase {
    func testHiddenPageAdvancesToLaterVisibleResults() {
        var cursor = ATHLTHLibraryPageCursor<Int>()
        let hidden = cursor.consume(Array(0..<50), id: \.self) { _ in false }
        XCTAssertTrue(hidden.rows.isEmpty)
        XCTAssertTrue(hidden.hasMore)
        XCTAssertEqual(cursor.offset, 50)
        let visible = cursor.consume([50, 51, 52], id: \.self) { $0 != 51 }
        XCTAssertEqual(visible.rows, [50, 52])
        XCTAssertEqual(cursor.offset, 53)
        XCTAssertFalse(visible.hasMore)
    }

    func testDuplicateIDsConsumeOffsetsButNotPreviewSlots() {
        var cursor = ATHLTHLibraryPageCursor<Int>(offset: 50, existing: [1, 2])
        let page = cursor.consume([1, 2, 3, 3, 4, 5], id: \.self) { _ in true }
        XCTAssertEqual(page.rows, [3, 4, 5])
        XCTAssertEqual(cursor.offset, 56)
        XCTAssertFalse(page.hasMore)
    }

    func testRepeatedFullPageStopsPaging() {
        var cursor = ATHLTHLibraryPageCursor<Int>()
        let rows = Array(0..<50)
        let first = cursor.consume(rows, id: \.self) { $0 < 5 }
        XCTAssertEqual(first.rows, [0, 1, 2, 3, 4])
        XCTAssertTrue(first.hasMore)
        let repeated = cursor.consume(rows, id: \.self) { $0 < 5 }
        XCTAssertTrue(repeated.rows.isEmpty)
        XCTAssertFalse(repeated.hasMore)
    }

    func testAllLibrariesOfferSameThreeScopes() {
        XCTAssertEqual(
            ATHLTHUnifiedLibraryScope.allCases,
            [.athlth, .mine, .favorites]
        )
        // The official ATHLTH catalog is distinct from Marketplace.
        XCTAssertEqual(ATHLTHUnifiedLibraryScope.athlth.title, "ATHLTH")
        XCTAssertEqual(ATHLTHUnifiedLibraryScope.mine.rawValue, "mine")
        XCTAssertEqual(ATHLTHUnifiedLibraryScope.favorites.rawValue, "favorites")
    }

    func testFirstPageNeverIncludesMoreThan50Cards() {
        let entries = Array(0..<204)
        let initial = ATHLTHLibraryPagination.visible(
            entries, limit: ATHLTHLibraryPagination.pageSize
        )
        XCTAssertEqual(initial.count, 50)
        XCTAssertEqual(initial.first, 0)
        XCTAssertEqual(initial.last, 49)
        XCTAssertEqual(ATHLTHLibraryPagination.visible([Int](), limit: 50).count, 0)
        XCTAssertEqual(ATHLTHLibraryPagination.visible(entries, limit: 0).count, 0)
    }

    func testLoadMoreAddsOnlyAnother50() {
        let entries = Array(0..<143)
        XCTAssertEqual(ATHLTHLibraryPagination.visible(entries, limit: 50).count, 50)
        XCTAssertEqual(ATHLTHLibraryPagination.visible(entries, limit: 100).count, 100)
        XCTAssertEqual(ATHLTHLibraryPagination.visible(entries, limit: 150).count, 143)
    }

    func testFilteringBeforePagingStillFindsLateMatches() {
        let records = (0..<201).map { "Route-\($0)" }
        let selected = records.filter { $0.localizedStandardContains("Route-200") }
        XCTAssertEqual(ATHLTHLibraryPagination.visible(selected, limit: 50), ["Route-200"])
        XCTAssertTrue(ATHLTHLibraryPagination.visible(records, limit: 50).count == 50)
    }

    func testCombinedWorkoutAndPlanGroupsShareOneVisibleBudget() {
        let firstGroup = Array(0..<33)
        let secondGroup = Array(100..<153)
        let firstShown = ATHLTHLibraryPagination.visible(firstGroup, limit: 50)
        let secondShown = ATHLTHLibraryPagination.visible(
            secondGroup, limit: max(0, 50 - firstShown.count)
        )
        XCTAssertEqual(firstShown.count + secondShown.count, 50)
        XCTAssertEqual(secondShown.last, 116)
    }
    func testLargeLibraryPageBoundaries() {
        for count in [500, 2_000, 10_000] {
            let entries = Array(0..<count)
            for limit in stride(from: 50, through: count, by: 50) {
                let visible = ATHLTHLibraryPagination.visible(entries, limit: limit)
                XCTAssertEqual(visible.count, limit)
                XCTAssertEqual(visible.last, limit - 1)
            }
        }
    }

    func testLargeLibraryPaginationPerformance() {
        let entries = Array(0..<10_000)
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()]) {
            for limit in stride(from: 50, through: 10_000, by: 50) {
                _ = ATHLTHLibraryPagination.visible(entries, limit: limit)
            }
        }
    }

    func testBundledArtworkRepeatedThumbnailLoading() async throws {
        let bundle = try XCTUnwrap(Bundle.main.url(forResource: "ATHLTHExerciseArtwork", withExtension: "bundle"))
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: bundle, includingPropertiesForKeys: nil))
        let urls = enumerator.compactMap { $0 as? URL }
            .filter { ["webp", "jpg", "jpeg", "png"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.path < $1.path }
            .prefix(200)
        XCTAssertFalse(urls.isEmpty)
        func footprint() -> Double? {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            let status = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            return status == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : nil
        }
        let loader = ATHLTHLocalExerciseThumbnailLoader.shared
        await loader.clearCache()
        let baseline = try XCTUnwrap(footprint())
        var peak = baseline
        var timings: [Double] = []
        for pass in 1...5 {
            let start = ProcessInfo.processInfo.systemUptime
            for url in urls {
                let thumbnail = await loader.thumbnail(for: url, maxPixels: 224)
                XCTAssertNotNil(thumbnail, "Artwork decode failed: \(url.lastPathComponent)")
                if let memory = footprint() { peak = max(peak, memory) }
            }
            let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
            timings.append(elapsed)
            print("ATHLTH_ARTWORK_BENCH pass=\(pass) count=\(urls.count) ms=\(elapsed) footprintMiB=\(footprint() ?? -1)")
        }
        await loader.clearCache()
        let end = try XCTUnwrap(footprint())
        print("ATHLTH_ARTWORK_BENCH baselineMiB=\(baseline) sampledPeakMiB=\(peak) afterClearMiB=\(end) passMs=\(timings)")
    }
}
