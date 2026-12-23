import Foundation
import LinkCore
import Testing

/// Watch 记录发送去重必须同时匹配记录身份与内容：只按 id 抑制会吞掉记录
/// 重新保存后的新版本；userInfo 与文件通道都只抑制真正重复的在途传输。
struct WatchRecordTransferDedupeTests {

    private let key = "jifen.watch_record.v1"

    @Test func userInfoDedupeRequiresExactKeyAndBytes() {
        let first = Data("payload-v1".utf8)
        let second = Data("payload-v2".utf8)
        let outstanding: [[String: Any]] = [
            [key: first],
            ["other.key": second]
        ]

        #expect(WatchRecordTransferDedupe.containsUserInfo(data: first, transfers: outstanding, key: key))
        #expect(!WatchRecordTransferDedupe.containsUserInfo(data: second, transfers: outstanding, key: key))
        #expect(!WatchRecordTransferDedupe.containsUserInfo(data: Data("payload-v3".utf8), transfers: outstanding, key: key))
        #expect(!WatchRecordTransferDedupe.containsUserInfo(data: first, transfers: [], key: key))
    }

    @Test func fileDedupeRequiresSameRecordIDAndSameBytes() {
        let first = Data("file-v1".utf8)
        let second = Data("file-v2".utf8)
        let outstanding: [WatchRecordTransferDedupe.OutstandingFile] = [
            .init(recordID: "record-1", data: first),
            .init(recordID: "record-2", data: second),
            .init(recordID: nil, data: first),
            .init(recordID: "record-3", data: nil)
        ]

        #expect(WatchRecordTransferDedupe.containsFile(recordID: "record-1", data: first, outstanding: outstanding))
        // Same record re-saved with newer content must not be swallowed by the old outstanding transfer.
        #expect(!WatchRecordTransferDedupe.containsFile(recordID: "record-1", data: second, outstanding: outstanding))
        #expect(!WatchRecordTransferDedupe.containsFile(recordID: "record-2", data: first, outstanding: outstanding))
        #expect(!WatchRecordTransferDedupe.containsFile(recordID: "record-3", data: first, outstanding: outstanding))
        #expect(!WatchRecordTransferDedupe.containsFile(recordID: "record-4", data: first, outstanding: outstanding))
        #expect(!WatchRecordTransferDedupe.containsFile(recordID: "record-1", data: first, outstanding: []))
    }

    @Test func recordMetadataKeyIsSharedConstant() {
        #expect(WatchRecordTransferMetadata.recordIDKey == "jifen.record.id")
    }
}
