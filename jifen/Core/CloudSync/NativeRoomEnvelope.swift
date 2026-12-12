import Foundation
import zlib

/// Android DualTrack snapshot shared by the dedicated room protocols.
struct RoomSessionEnvelope {
    var body: RoomFields
    var settings: RoomFields
    var state: RoomFields
    let bodyKey: String
    let settingsKey: String

    init(game: String, codec: String, schema: Int, family: String, reducer: String,
         bodyKey: String, settingsKey: String, state: RoomFields, settings: RoomFields) {
        self.bodyKey = bodyKey; self.settingsKey = settingsKey
        self.state = state; self.settings = settings
        body = ["schema":.n(schema),"sessionId":.string(codec),"reducerType":.string(reducer),"version":.n(0),
            "status":.string("LIVE"),"gameType":.string(game),"ruleFamily":.string(family),"participants":.array([]),
            "replaySeedState":.object(state),"state":.object(state),"intentTimeline":.array([])]
    }
    init?(_ root: RoomFields, game: String, schema: Int, bodyKey: String, settingsKey: String) {
        guard let body = root[bodyKey]?.objectValue, body["gameType"]?.stringValue == game, body["schema"]?.roomInt == schema,
              let state = body["state"]?.objectValue, let settings = root[settingsKey]?.objectValue,
              let version = body["version"]?.roomInt, (0...9_007_199_254_740_000).contains(version),
              body["intentTimeline"]?.arrayValue != nil, body["replaySeedState"]?.objectValue != nil else { return nil }
        self.body = body; self.state = state; self.settings = settings; self.bodyKey = bodyKey; self.settingsKey = settingsKey
    }
    var payload: RoomFields { [bodyKey:.object(body),settingsKey:.object(settings)] }
    mutating func advance(_ intents: [RoomFields], at: Int, finished: Bool, resetWindow: Bool = false) {
        let version = (body["version"]?.roomInt ?? 0) + intents.count
        body["version"] = .n(version); body["state"] = .object(state); body["status"] = .string(finished ? "FINISHED" : "LIVE")
        if resetWindow {
            body["replaySeedState"] = .object(state); body["intentTimeline"] = .array([])
        } else {
            let old = body["intentTimeline"]?.arrayValue ?? []
            body["intentTimeline"] = .array(old + intents.map { .object(["actorId":.string("co-scoring"),"at":.n(at),"intent":.object($0)]) })
        }
    }
    mutating func log(_ fields: RoomFields, at: Int, key: String = "actions") {
        var row = fields; row["timestamp"] = .n(at)
        settings[key] = .array((settings[key]?.arrayValue ?? []) + [.object(row)])
    }

    static func encode<T: Encodable>(_ model: T) -> RoomFields? {
        guard let data = try? JSONEncoder().encode(model) else { return nil }
        return (try? JSONDecoder().decode(CoScoreJSON.self, from:data))?.objectValue
    }
    static func decode<T: Decodable>(_ type: T.Type, _ fields: RoomFields) -> T? {
        guard let data = try? JSONEncoder().encode(CoScoreJSON.object(fields)) else { return nil }
        return try? JSONDecoder().decode(type, from:data)
    }
}

nonisolated enum RoomWirePacking {
    static func pack(_ fields: RoomFields) -> CoScoreJSON? {
        let value = CoScoreJSON.object(fields)
        guard let raw = try? JSONEncoder().encode(value), raw.count < 4 * 1024 * 1024 else { return nil }
        if raw.count < 48 * 1024 { return value }
        var stream = z_stream()
        guard deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, 31, 8, Z_DEFAULT_STRATEGY,
                            ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { deflateEnd(&stream) }
        var buffer = Data(count: Int(deflateBound(&stream, UInt(raw.count))))
        let size: Int? = raw.withUnsafeBytes { input in
            buffer.withUnsafeMutableBytes { output in
                stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
                stream.avail_in = uInt(input.count)
                stream.next_out = output.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(output.count)
                return deflate(&stream,Z_FINISH) == Z_STREAM_END ? Int(stream.total_out) : nil
            }
        }
        guard let size else { return nil }
        let encoded = buffer.prefix(size).base64EncodedString()
        return encoded.count < 96 * 1024 ? .object(["gzipBase64":.string(encoded)]) : nil
    }
}
