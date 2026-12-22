import XCTest
@testable import MarkReaderCore

/// 取别名之前读不读一篇笔记的开头（M9，iCloud 里的库）：归纳和取舍是纯函数，各种组合都测到；
/// 读文件的那一层在一个临时库里测。iCloud 本身在单测和模拟器里都没有，那一层要到真机上看。
final class NoteHeadTests: XCTestCase {
    private var vault: URL!

    override func setUpWithError() throws {
        vault = FileManager.default.temporaryDirectory.appendingPathComponent("notehead-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: vault)
    }

    private func write(_ path: String, _ text: String) throws {
        let url = vault.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// iCloud 说得出的每一种下载情况，加上问不出（nil）
    private static let everyStatus: [NoteHead.Downloading?] = [.current, .downloaded, .notDownloaded, nil]

    // MARK: 归纳：问到的两件事 → 一种情况

    func testOutsideICloudIsLocalWhateverTheStatus() {
        for isUbiquitous in [false, nil] as [Bool?] {
            for status in Self.everyStatus {
                XCTAssertEqual(NoteHead.cloud(isUbiquitous: isUbiquitous, downloading: status), .local,
                               "不在 iCloud 里（问不到也算），下载情况是什么都当本地的")
            }
        }
    }

    func testInsideICloudFollowsTheStatus() {
        XCTAssertEqual(NoteHead.cloud(isUbiquitous: true, downloading: .current), .downloaded)
        XCTAssertEqual(NoteHead.cloud(isUbiquitous: true, downloading: .downloaded), .downloaded, "本地有、不是最新的也算有")
        XCTAssertEqual(NoteHead.cloud(isUbiquitous: true, downloading: .notDownloaded), .notDownloaded)
        XCTAssertEqual(NoteHead.cloud(isUbiquitous: true, downloading: nil), .unknown)
    }

    // MARK: 取舍：读不读

    func testReadsWhatIsLocalAndSkipsWhatIsNot() {
        for cloud in [NoteHead.Cloud.local, .downloaded, .unknown] {
            XCTAssertTrue(NoteHead.shouldRead(cloud), "\(cloud)：本地有就读")
        }
        XCTAssertFalse(NoteHead.shouldRead(.notDownloaded), "本地没有不读：读了系统就去下载")
    }

    /// 问到的每种组合都过一遍取舍，不留没测到的格子
    func testEveryCombinationHasAnAnswer() {
        var seen = Set<NoteHead.Cloud>()
        for isUbiquitous in [nil, false, true] as [Bool?] {
            for status in Self.everyStatus {
                let cloud = NoteHead.cloud(isUbiquitous: isUbiquitous, downloading: status)
                seen.insert(cloud)
                XCTAssertEqual(NoteHead.shouldRead(cloud), cloud != .notDownloaded)
            }
        }
        XCTAssertEqual(seen, [.local, .downloaded, .notDownloaded, .unknown])
    }

    // MARK: 取别名：读文件的那一层

    func testAliasesAreReadFromEveryLocalNote() throws {
        try write("a.md", "---\naliases: [甲, 甲乙]\n---\n\n正文\n")
        try write("文件夹/b.md", "---\naliases: [乙]\n---\n\n正文\n")
        try write("c.md", "# 没有别名\n\n正文\n")
        let notes = try VaultScanner.notes(in: vault)

        let scan = VaultScanner.aliases(in: vault, notes: notes, cloud: { _ in .downloaded })
        XCTAssertEqual(scan.aliases["甲"], ["a.md"])
        XCTAssertEqual(scan.aliases["甲乙"], ["a.md"])
        XCTAssertEqual(scan.aliases["乙"], ["文件夹/b.md"])
        XCTAssertEqual(scan.aliases.count, 3)
        XCTAssertTrue(scan.skipped.isEmpty, "都下载到本地了，不该有跳过的")
    }

    func testNotesNotDownloadedAreSkippedNotRead() throws {
        try write("a.md", "---\naliases: [甲]\n---\n\n正文\n")
        try write("b.md", "---\naliases: [乙]\n---\n\n正文\n")
        try write("c.md", "---\naliases: [丙]\n---\n\n正文\n")
        let notes = try VaultScanner.notes(in: vault)

        // b 在 iCloud 里、本地没有；c 在 iCloud 里、问不出情况（照旧读）
        let scan = VaultScanner.aliases(in: vault, notes: notes) { url in
            switch url.lastPathComponent {
            case "b.md": return .notDownloaded
            case "c.md": return .unknown
            default: return .local
            }
        }
        XCTAssertEqual(scan.aliases, ["甲": ["a.md"], "丙": ["c.md"]], "本地没有的那篇，别名不该读出来")
        XCTAssertEqual(scan.skipped.map(\.path), ["b.md"], "没读的记下来，等下载了再读")

        // 下载到本地以后再读一遍跳过的那篇：别名齐了
        let again = VaultScanner.aliases(in: vault, notes: scan.skipped, cloud: { _ in .downloaded })
        XCTAssertEqual(again.aliases, ["乙": ["b.md"]])
        XCTAssertTrue(again.skipped.isEmpty)

        // 还没下载就再读一遍：还是跳过，别名不凭空出现
        let still = VaultScanner.aliases(in: vault, notes: scan.skipped, cloud: { _ in .notDownloaded })
        XCTAssertEqual(still.aliases, [:])
        XCTAssertEqual(still.skipped.map(\.path), ["b.md"])
    }

    /// 同一个别名两篇都用了：先后两遍读出来的合在一起，两篇都在
    func testAliasesSharedByTwoNotesSurviveBeingReadInTwoPasses() throws {
        try write("a.md", "---\naliases: [共用的]\n---\n\n正文\n")
        try write("b.md", "---\naliases: [共用的]\n---\n\n正文\n")
        let notes = try VaultScanner.notes(in: vault)

        let first = VaultScanner.aliases(in: vault, notes: notes) { url in
            url.lastPathComponent == "b.md" ? NoteHead.Cloud.notDownloaded : .local
        }
        let second = VaultScanner.aliases(in: vault, notes: first.skipped, cloud: { _ in .downloaded })
        let merged = first.aliases.merging(second.aliases) { mine, theirs in mine + theirs }
        XCTAssertEqual(merged, ["共用的": ["a.md", "b.md"]])
    }

    /// 不问 iCloud 的那个老写法：全都当本地的，读出来和以前一样
    func testAliasesWithoutAskingICloudReadEverything() throws {
        try write("a.md", "---\naliases: [甲]\n---\n\n正文\n")
        try write("b.md", "---\naliases: [乙]\n---\n\n正文\n")
        let notes = try VaultScanner.notes(in: vault)
        XCTAssertEqual(VaultScanner.aliases(in: vault, notes: notes), ["甲": ["a.md"], "乙": ["b.md"]])
    }
}
