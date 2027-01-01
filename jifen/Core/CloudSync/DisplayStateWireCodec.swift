import Foundation
import ScoreCore

/// ScoreboardDisplayState ↔ 安卓 DisplayState wire JSON 编解码器。
///
/// 两端模型存在历史差异（winnerId/teamId 字段名、appearance/clock 结构不同），
/// 这里集中处理，保证 iOS 分享端发出的帧可被安卓/鸿蒙显示端解析，
/// iOS 显示端也能解析安卓/鸿蒙分享端的帧。
enum DisplayStateWireCodec {

    // MARK: - Encode（iOS → 云端）

    /// - Parameter includeBackdropImage: 图片未变更时置 false：只下发 `digest`，不下发 `imageData`。
    ///   投屏帧每个得分点都要重发，图片（约 80KB）一局里极少变化，逐帧重传是纯浪费。
    static func encode(_ state: ScoreboardDisplayState, atWallClockMilliseconds now: Int64 = currentWallClockMs(),
                       includeBackdropImage: Bool = true) -> [String: Any]? {
        var map: [String: Any] = [
            "schemaVersion": ScoreboardDisplayState.schemaVersion,
            "gameType": state.gameType,
            "orientation": state.orientation.rawValue,
            "layoutKind": state.layoutKind.rawValue,
            "teams": state.teams.map { encodeTeam($0) },
            "updatedAt": state.updatedAt
        ]
        if let matchTitle = state.matchTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !matchTitle.isEmpty {
            map["matchTitle"] = matchTitle
            if state.matchTitleTrial == true {
                map["matchTitleTrial"] = true
            }
        }
        if let players = state.players, !players.isEmpty {
            map["players"] = players.map { encodePlayer($0) }
        }
        if let sportState = projectSportState(state) {
            map["sportState"] = sportState
        }
        map["appearance"] = encodeAppearance(state.appearance, includeBackdropImage: includeBackdropImage)
        if let result = state.result {
            map["result"] = encodeResult(result)
        }
        if let keyPoint = state.keyPoint,
           (keyPoint.kind == "game" || keyPoint.kind == "set" || keyPoint.kind == "match"),
           (keyPoint.side == "left" || keyPoint.side == "right") {
            map["keyPoint"] = ["kind": keyPoint.kind, "side": keyPoint.side]
        }
        if let clock = encodeClock(state.clock, now: now) {
            map["clock"] = clock
        }
        if let rest = state.rest, let wire = encodeRest(rest, gameType: state.gameType, now: now) {
            map["rest"] = wire
        }
        return map
    }

    /// 对齐安卓 isDisplayState 的最小完整性校验。
    static func isValid(_ map: [String: Any]) -> Bool {
        guard map["gameType"] is String,
              (map["schemaVersion"] as? Int) == 1 || (map["schemaVersion"] as? Double) == 1,
              map["layoutKind"] is String,
              (map["updatedAt"] as? NSNumber) != nil,
              map["teams"] is [[String: Any]] else {
            return false
        }
        if let players = map["players"], !(players is [[String: Any]]) { return false }
        if let sportState = map["sportState"], !(sportState is [String: Any]) { return false }
        if let keyPoint = map["keyPoint"], !(keyPoint is [String: Any]) { return false }
        return true
    }

    private static func encodeTeam(_ team: ScoreboardDisplayTeam) -> [String: Any] {
        var map: [String: Any] = [
            "id": team.id,
            "name": team.name,
            "score": team.score,
            "order": team.order
        ]
        if let sets = team.sets { map["sets"] = sets }
        if let games = team.games { map["games"] = games }
        if let color = team.color { map["color"] = color }
        return map
    }

    private static func encodePlayer(_ player: ScoreboardDisplayPlayer) -> [String: Any] {
        var map: [String: Any] = [
            "id": player.id,
            "name": player.name,
            "order": player.order
        ]
        if let score = player.score { map["score"] = score }
        if let teamID = player.teamID { map["teamId"] = teamID }
        if let slot = player.slot { map["slot"] = slot }
        if let color = player.color { map["color"] = color }
        if let isServer = player.isServer { map["isServer"] = isServer }
        return map
    }

    private static func encodeResult(_ result: ScoreboardDisplayResult) -> [String: Any] {
        var map: [String: Any] = ["ended": result.ended]
        if result.manualEnd { map["manualEnd"] = result.manualEnd }
        if let winnerID = result.winnerID { map["winnerId"] = winnerID }
        if let finalScores = result.finalScores {
            map["finalScores"] = finalScores.mapValues { score in
                ["score": score.score, "sets": score.sets, "games": score.games]
            }
        }
        return map
    }

    /// iOS appearance（扁平面板色）→ 安卓 DisplayAppearanceState。
    private static func encodeAppearance(_ appearance: ScoreboardDisplayAppearance,
                                         includeBackdropImage: Bool = true) -> [String: Any] {
        // V2 样式是 themeCode 的权威来源：照片主题 `event_background` 只存在于 V2 链路
        // （ScoreboardTheme 枚举没有该 case），扁平 theme 只在缺少 V2 样式时作为取值来源。
        var style = appearance.style ?? ScoreboardDisplayStyle(appearance: appearance)
        if style.themeCode != "event_background" { style.backdrop = nil }
        if var backdrop = style.backdrop {
            // 摘要由当前图片内容算出，作为接收端缓存键。
            backdrop.digest = backdrop.contentDigest ?? backdrop.digest
            // 图片未变更：保留 digest 供接收端命中缓存，省掉约 80KB 的重复传输。
            if !includeBackdropImage { backdrop.imageData = nil }
            style.backdrop = backdrop
        }
        var map: [String: Any] = [
            // 扁平兼容字段跟随已解析的 V2 主题，不能反向覆盖样式自身的 themeCode。
            "theme": style.themeCode,
            "fontCode": ScoreboardFont(displayCode: appearance.fontCode)?.wireCode ?? "default"
        ]
        // 主分/盘局分逐元素色（Android DisplayAppearanceState 全局键：scoreColor=主分，secondaryScoreColor=盘局分）。
        map["scoreColor"] = appearance.leftMainTextHex
        map["secondaryScoreColor"] = appearance.leftSecondaryTextHex
        map["leftTeamColor"] = appearance.leftPanelHex
        map["rightTeamColor"] = appearance.rightPanelHex
        map["centerTeamColor"] = appearance.centerPanelHex
        style.fontCode = ScoreboardFont(displayCode: appearance.fontCode)?.wireCode ?? "default"
        style.fontSizeMultipliers = (appearance.fontSizeMultipliers ?? style.fontSizeMultipliers)
            .filter { !$0.key.hasPrefix("_") && $0.value.isFinite && $0.value > 0 }
        // Flat compatibility fields are kept in sync with the resolved V2 main colors.
        var main = style.elements.first { $0.elementKey == "mainScore" }
            ?? .init(elementKey: "mainScore", textColors: [])
        main.textColors.removeAll { ["side_left", "side_right"].contains($0.slotKey) }
        main.textColors += [.init(slotKey: "side_left", color: ScoreboardDisplayStyle.wireHex(appearance.leftMainTextHex)),
                            .init(slotKey: "side_right", color: ScoreboardDisplayStyle.wireHex(appearance.rightMainTextHex))]
        style.elements.removeAll { $0.elementKey == "mainScore" }
        style.elements.append(main)
        if let data = try? JSONEncoder().encode(style),
           let wire = try? JSONSerialization.jsonObject(with: data) { map["style"] = wire }
        return map
    }

    /// iOS 投影时钟 → 安卓 DisplayMatchClockState（version=1, mode="elapsed"）。
    private static func encodeClock(_ clock: ScoreboardDisplayClock?, now: Int64) -> [String: Any]? {
        guard let clock else { return nil }
        var startedAt = clock.anchorWallClockMilliseconds
        if startedAt <= 0 {
            startedAt = max(1, now - clock.elapsedMilliseconds)
        }
        var map: [String: Any] = [
            "version": 1,
            "mode": "elapsed",
            "visible": clock.visible,
            "running": clock.isRunning,
            "startedAt": startedAt,
            "elapsedMs": clock.elapsedMilliseconds
        ]
        // 对齐安卓 DisplayMatchClockState.toMap：足球阶段字段。
        if let half = clock.footballHalf, (1...4).contains(half) {
            map["footballHalf"] = half
        }
        if let halfLength = clock.footballHalfLengthMs, halfLength >= 0 {
            map["footballHalfLengthMs"] = halfLength
        }
        if let injuryTarget = clock.footballInjuryTargetMs, injuryTarget >= 0 {
            map["footballInjuryTargetMs"] = injuryTarget
        }
        if let injuryTimeText = clock.injuryTimeText, !injuryTimeText.isEmpty {
            map["injuryTimeText"] = injuryTimeText
        }
        if let label = clock.label, !label.isEmpty {
            map["halfLabel"] = label
        }
        return map
    }

    // MARK: - Decode（云端 → iOS）

    static func decode(_ map: [String: Any]) -> ScoreboardDisplayState? {
        guard isValid(map) else { return nil }
        let gameType = map["gameType"] as? String ?? ""
        let teams: [ScoreboardDisplayTeam] = ((map["teams"] as? [[String: Any]]) ?? []).map { team in
            ScoreboardDisplayTeam(
                id: team["id"] as? String ?? "",
                name: team["name"] as? String ?? "",
                score: int(team["score"]) ?? 0,
                sets: int(team["sets"]),
                games: int(team["games"]),
                color: team["color"] as? String,
                order: int(team["order"]) ?? 0
            )
        }

        let players: [ScoreboardDisplayPlayer]? = ((map["players"] as? [[String: Any]]) ?? []).map { player in
            ScoreboardDisplayPlayer(
                id: player["id"] as? String ?? "",
                name: player["name"] as? String ?? "",
                score: int(player["score"]),
                teamID: player["teamId"] as? String,
                slot: player["slot"] as? String,
                order: int(player["order"]) ?? 0,
                color: player["color"] as? String,
                isServer: player["isServer"] as? Bool
            )
        }

        var sportState: [String: ScoreboardDisplayValue]?
        if let raw = map["sportState"] as? [String: Any] {
            var decoded: [String: ScoreboardDisplayValue] = [:]
            for (key, value) in raw {
                if let value = decodeValue(value) {
                    decoded[key] = value
                }
            }
            if gameType == "snooker", decoded["team0ScreenSide"]?.stringValue == "right" {
                swapSnookerBreaks(&decoded)
            }
            sportState = decoded.isEmpty ? nil : decoded
        }

        var orientation = ScoreboardDisplayOrientation.landscape
        if let raw = map["orientation"] as? String, raw == "portrait" {
            orientation = .portrait
        }
        var layoutKind = ScoreboardDisplayLayoutKind.twoSide
        if let raw = map["layoutKind"] as? String,
           let kind = ScoreboardDisplayLayoutKind(rawValue: raw) {
            layoutKind = kind
        }

        // A grid may carry only ordered players. A two-team surface still requires teams.
        guard !teams.isEmpty || (layoutKind == .multiGrid && players?.isEmpty == false) else { return nil }

        let result = (map["result"] as? [String: Any]).flatMap { decodeResult($0) }
        let keyPoint = (map["keyPoint"] as? [String: Any]).flatMap { decodeKeyPoint($0) }
        let clock = (map["clock"] as? [String: Any]).flatMap { decodeClock($0) }
        let rest = (map["rest"] as? [String: Any]).flatMap { decodeRest($0) }
        let appearance = decodeAppearance(map["appearance"] as? [String: Any], gameType: gameType)
        let decodedMatchTitle = map["matchTitle"] as? String
        let decodedMatchTitleTrial: Bool? = (decodedMatchTitle != nil && (map["matchTitleTrial"] as? Bool) == true) ? true : nil

        return ScoreboardDisplayState(
            gameType: gameType,
            orientation: orientation,
            layoutKind: layoutKind,
            teams: teams,
            matchTitle: decodedMatchTitle,
            matchTitleTrial: decodedMatchTitleTrial,
            players: players?.isEmpty == true ? nil : players,
            sportState: sportState,
            appearance: appearance,
            result: result,
            updatedAt: UInt64(int(map["updatedAt"]) ?? 0),
            keyPoint: keyPoint,
            clock: clock,
            rest: rest
        )
    }

    private static func decodeResult(_ map: [String: Any]) -> ScoreboardDisplayResult? {
        guard let ended = map["ended"] as? Bool else { return nil }
        let finalScores: [String: ScoreboardDisplayFinalScore]? = (map["finalScores"] as? [String: [String: Any]])?.mapValues { values in
            ScoreboardDisplayFinalScore(
                score: int(values["score"]) ?? 0,
                sets: int(values["sets"]) ?? 0,
                games: int(values["games"]) ?? 0
            )
        }
        return ScoreboardDisplayResult(
            ended: ended,
            manualEnd: map["manualEnd"] as? Bool ?? false,
            winnerID: map["winnerId"] as? String,
            finalScores: finalScores
        )
    }

    private static func decodeKeyPoint(_ map: [String: Any]) -> ScoreboardDisplayKeyPoint? {
        guard let kind = map["kind"] as? String, let side = map["side"] as? String else { return nil }
        return ScoreboardDisplayKeyPoint(kind: kind, side: side)
    }

    /// 安卓 DisplayMatchClockState → iOS 投影时钟。
    private static func decodeClock(_ map: [String: Any]) -> ScoreboardDisplayClock? {
        guard let version = int(map["version"]), version == 1,
              let mode = map["mode"] as? String, mode == "elapsed",
              let visible = map["visible"] as? Bool,
              let running = map["running"] as? Bool,
              let startedAt = int64(map["startedAt"]), startedAt > 0,
              let elapsedMs = int64(map["elapsedMs"]), elapsedMs >= 0 else {
            return nil
        }
        return ScoreboardDisplayClock(
            elapsedMilliseconds: elapsedMs,
            isRunning: running,
            countsDown: false,
            durationMilliseconds: nil,
            anchorWallClockMilliseconds: startedAt,
            label: map["halfLabel"] as? String,
            visible: visible,
            footballHalf: (map["footballHalf"] as? NSNumber).flatMap { (1...4).contains($0.intValue) ? $0.intValue : nil },
            footballHalfLengthMs: (map["footballHalfLengthMs"] as? NSNumber).flatMap { $0.int64Value >= 0 ? $0.int64Value : nil },
            footballInjuryTargetMs: (map["footballInjuryTargetMs"] as? NSNumber).flatMap { $0.int64Value >= 0 ? $0.int64Value : nil },
            injuryTimeText: map["injuryTimeText"] as? String
        )
    }

    private static func encodeRest(_ rest: ScoreboardDisplayRest, gameType: String, now: Int64) -> [String: Any]? {
        let sport = rest.sport ?? gameType.replacingOccurrences(of: "_doubles", with: "")
        if let start = rest.volleyballTimeoutStart {
            let end = start + 30_000
            var wire: [String: Any] = [
                "version": 1, "sport": sport, "kind": "timeout", "phase": "countdown",
                "startedAt": start, "endsAt": end, "remainingMs": min(30_000, max(0, end - now)),
                "prepareRemaining": 0, "revision": start, "afterAction": "none"
            ]
            wire["subjectName"] = rest.subjectName
            return wire
        }
        guard ["badminton", "pingpong", "tennis", "pickleball", "squash", "shuttlecock", "soft_tennis", "padel"].contains(sport) else { return nil }
        if rest.countUp == true {
            // 对齐安卓 countUp（羽毛球医疗中断）wire 帧：endsAt=0 表示无界正计时，
            // remainingMs 承载已用时长，显示端按 now - startedAt 继续推进、永不自动结束。
            let elapsed = max(0, rest.projectedElapsedSeconds(atWallClockMilliseconds: now))
            var encoded: [String: Any] = ["version": 1, "sport": sport, "kind": rest.kind,
                                          "phase": "countdown",
                                          "startedAt": now - Int64(elapsed) * 1_000, "endsAt": 0,
                                          "remainingMs": Int64(elapsed) * 1_000,
                                          "prepareRemaining": 0,
                                          "revision": rest.revision ?? max(0, rest.updatedWallClockMilliseconds),
                                          "afterAction": rest.afterAction ?? "none"]
            if let title = rest.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                encoded["title"] = title
            }
            if let subjectName = rest.subjectName?.trimmingCharacters(in: .whitespacesAndNewlines), !subjectName.isEmpty {
                encoded["subjectName"] = subjectName
            }
            return encoded
        }
        let seconds = rest.projectedRemainingSeconds(atWallClockMilliseconds: now)
        guard seconds > 0 else { return nil }
        let preparing = rest.phase == "preparation" || rest.phase == "prepare"
        // 结束时刻仍按本帧剩余推算（倒计时/prepare 语义不变），但 startedAt 一旦已知总时长就
        // 固定为「官方起点 = endsAt - duration」：安卓/鸿蒙接收端用 endsAt-startedAt 当总时长，
        // 若每帧重锚点成 now，进度条会在每次发布会回满。无 duration 的旧模型维持 now 回退。
        let endsAt = now + Int64(seconds) * 1000
        let duration = max(seconds, rest.durationSeconds ?? seconds)
        let elapsedSeconds = min(duration - seconds, Int(max(0, now) / 1000))
        let startedAt = now - Int64(elapsedSeconds) * 1000
        var encoded: [String: Any] = ["version": 1, "sport": sport, "kind": rest.kind,
                                      "phase": preparing ? "prepare" : "countdown",
                                      "startedAt": startedAt, "endsAt": endsAt,
                                      "remainingMs": preparing ? 0 : seconds * 1000,
                                      "prepareRemaining": preparing ? seconds : 0,
                                      "revision": rest.revision ?? max(0, rest.updatedWallClockMilliseconds),
                                      "afterAction": rest.afterAction ?? "none"]
        if let title = rest.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            encoded["title"] = title
        }
        if let subjectName = rest.subjectName?.trimmingCharacters(in: .whitespacesAndNewlines), !subjectName.isEmpty {
            encoded["subjectName"] = subjectName
        }
        return encoded
    }

    private static func decodeRest(_ map: [String: Any]) -> ScoreboardDisplayRest? {
        guard int(map["version"]) == 1,
              let phase = map["phase"] as? String, ["countdown", "prepare"].contains(phase),
              let remainingMs = int64(map["remainingMs"]), remainingMs >= 0,
              let started = int64(map["startedAt"]), started >= 0,
              let ends = int64(map["endsAt"]), ends >= 0,
              let revision = int64(map["revision"]), revision >= 0,
              let kind = map["kind"] as? String,
              ["mid_game", "game_break", "set_break", "changeover", "timeout", "medical"].contains(kind) else { return nil }
        if ends == 0 {
            // 对齐安卓 OfficialBreakWireState.UNBOUNDED_ENDS_AT：无界正计时（羽毛球医疗中断），
            // remainingMs 即已用毫秒，接收端继续正计时、不自动结束。
            let prepare = int(map["prepareRemaining"]) ?? 0
            guard phase == "countdown", prepare == 0 else { return nil }
            return ScoreboardDisplayRest(kind: kind, phase: "countdown",
                remainingSeconds: 0, isRunning: true,
                updatedWallClockMilliseconds: currentWallClockMs(),
                sport: map["sport"] as? String,
                afterAction: map["afterAction"] as? String,
                revision: revision,
                subjectName: map["subjectName"] as? String,
                title: map["title"] as? String,
                countUp: true,
                elapsedSeconds: Int(remainingMs / 1_000))
        }
        guard ends >= started else { return nil }
        if let sport = map["sport"] as? String, sport == "volleyball" || sport == "air_volleyball" {
            guard kind == "timeout", phase == "countdown", ends - started == 30_000,
                  revision == started, (1...9_007_199_254_740_991).contains(started) else { return nil }
        }
        let prepare = int(map["prepareRemaining"]) ?? 0
        guard phase == "prepare" ? (prepare > 0 && remainingMs == 0) : (prepare == 0 && remainingMs <= ends - started) else { return nil }
        return ScoreboardDisplayRest(kind: kind, phase: phase == "prepare" ? "preparation" : phase,
            remainingSeconds: phase == "prepare" ? prepare : Int((remainingMs + 999) / 1000),
            isRunning: true, updatedWallClockMilliseconds: currentWallClockMs(),
            sport: map["sport"] as? String,
            afterAction: map["afterAction"] as? String,
            revision: revision,
            subjectName: map["subjectName"] as? String,
            title: map["title"] as? String,
            // 发射端（安卓/鸿蒙）的 startedAt/endsAt 是休息官方起止，差值即总时长；
            // 显示端只读据此画进度条，协议字段本身不变。
            durationSeconds: Int((ends - started) / 1_000))
    }

    /// 安卓 DisplayAppearanceState → iOS appearance；缺省字段用本地主题兜底。
    private static func decodeAppearance(_ map: [String: Any]?, gameType: String) -> ScoreboardDisplayAppearance {
        var appearance = ScoreboardDisplayAppearance(
            theme: "default",
            fontCode: "default",
            backgroundHex: "#0A0F14",
            foregroundHex: "#FFFFFF",
            leftPanelHex: "#EF4444",
            rightPanelHex: "#3B82F6",
            centerPanelHex: "#1E293B",
            leftTextHex: "#FFFFFF",
            rightTextHex: "#FFFFFF",
            centerTextHex: "#FFFFFF"
        )
        guard let map else { return appearance }
        if let theme = map["theme"] as? String, !theme.isEmpty { appearance.theme = theme }
        if let fontCode = map["fontCode"] as? String, !fontCode.isEmpty { appearance.fontCode = ScoreboardFont(displayCode: fontCode)?.rawValue ?? "default" }
        // 主分/盘局分逐元素色（对齐安卓 DisplayAppearanceState：scoreColor=主分，secondaryScoreColor=盘局分）。
        if let scoreColor = validColor(map["scoreColor"]) {
            appearance.leftTextHex = scoreColor
            appearance.rightTextHex = scoreColor
            appearance.leftScoreHex = scoreColor
            appearance.rightScoreHex = scoreColor
        }
        if let secondary = validColor(map["secondaryScoreColor"]) {
            appearance.leftSecondaryHex = secondary
            appearance.rightSecondaryHex = secondary
        }
        if let left = validColor(map["leftTeamColor"]) { appearance.leftPanelHex = left }
        if let right = validColor(map["rightTeamColor"]) { appearance.rightPanelHex = right }
        if let center = validColor(map["centerTeamColor"]) { appearance.centerPanelHex = center }
        if let background = validColor(map["backgroundHex"]) { appearance.backgroundHex = background }
        if let foreground = validColor(map["foregroundHex"]) { appearance.foregroundHex = foreground }
        if let raw = map["style"] as? [String: Any], int(raw["version"]) == 2,
           let theme = raw["themeCode"] as? String, let font = raw["fontCode"] as? String,
           let panels = raw["panels"] as? [[String: Any]],
           let elements = raw["elements"] as? [[String: Any]] {
            // 对齐安卓 mapToDisplayStyleSnapshotV2：旧帧缺少 serverIndicatorColor / styleRevision
            // 时按默认值回退，不再整块丢弃样式（含照片主题 backdrop）。
            let serverColor = validColor(raw["serverIndicatorColor"]) ?? "#30D158"
            let rawRevision = (raw["styleRevision"] as? NSNumber)?.doubleValue ?? 0
            let revision = rawRevision.isFinite && rawRevision >= 0 ? Int64(rawRevision) : 0
            var style = ScoreboardDisplayStyle(appearance: appearance)
            style.themeCode = theme
            style.fontCode = font
            style.nameFontCode = ScoreboardNameFont.normalized(raw["nameFontCode"] as? String)
            // 缺失的可选字段保持缺失：编码侧对 nil 不写 key，填默认值会让往返结果不再 Equatable 相等。
            style.serverIndicatorHidden = raw["serverIndicatorHidden"] as? Bool
            style.receiverIndicatorHidden = raw["receiverIndicatorHidden"] as? Bool
            if let indicatorStyle = raw["serverIndicatorStyle"] as? String {
                style.serverIndicatorStyle = indicatorStyle == "sport" ? "sport" : "arrow"
            }
            if let backdrop = raw["backdrop"] as? [String: Any] {
                var parsed = ScoreboardBackdrop(imageData: backdrop["imageData"] as? String,
                    dim: backdrop["dim"] as? Double ?? 0.30,
                    panelOpacity: backdrop["panelOpacity"] as? Double ?? 0.84).normalized()
                // 与安卓/鸿蒙/网站一致：只接受 16 位十六进制摘要，避免脏键污染缓存。
                let wireDigest = (backdrop["digest"] as? String)?.lowercased()
                parsed.digest = wireDigest?.count == 16 ? wireDigest : parsed.digest
                // 发送端只在图片变更时带 imageData；未带时按 digest 命中本机缓存。
                if parsed.imageData == nil, let digest = parsed.digest,
                   let cached = ScoreboardBackdropImageCache.shared.image(for: digest) {
                    parsed.imageData = cached
                }
                if let imageData = parsed.imageData, let digest = parsed.digest {
                    ScoreboardBackdropImageCache.shared.store(imageData, for: digest)
                }
                style.backdrop = parsed
            }
            style.serverIndicatorColor = serverColor
            style.styleRevision = revision
            var panelSlots = Set<String>()
            style.panels = panels.compactMap { panel in
                guard let slot = panel["slotKey"] as? String, !slot.isEmpty,
                      let color = validColor(panel["backgroundColor"]), panelSlots.insert(slot).inserted else { return nil }
                return .init(slotKey: slot, participantId: panel["participantId"] as? String, backgroundColor: color)
            }
            var elementKeys = Set<String>()
            style.elements = elements.compactMap { element in
                guard let key = element["elementKey"] as? String, !key.isEmpty,
                      !elementKeys.contains(key), let colors = element["textColors"] as? [[String: Any]] else { return nil }
                var colorSlots = Set<String>()
                let textColors: [ScoreboardDisplayStyle.TextColor] = colors.compactMap { color in
                    guard let slot = color["slotKey"] as? String, !slot.isEmpty,
                          let hex = validColor(color["color"]), colorSlots.insert(slot).inserted else { return nil }
                    return .init(slotKey: slot, color: hex)
                }
                guard !textColors.isEmpty else { return nil }
                elementKeys.insert(key)
                return .init(elementKey: key, textColors: textColors)
            }
            style.fontSizeMultipliers = (raw["fontSizeMultipliers"] as? [String: Double] ?? [:]).filter {
                !$0.key.hasPrefix("_") && $0.value.isFinite && $0.value > 0
            }
            // 样式赋值不依赖面板色：panels 为空（或整组被丢弃）的帧同样要保留
            // themeCode 与照片主题 backdrop，否则照片主题跨端即丢失。
            appearance.style = style
            appearance.theme = style.themeCode
            appearance.fontCode = ScoreboardFont(displayCode: style.fontCode)?.rawValue ?? "default"
            appearance.fontSizeMultipliers = style.fontSizeMultipliers
            for panel in style.panels {
                switch panel.slotKey {
                case "side_left": appearance.leftPanelHex = ScoreboardDisplayStyle.renderHex(panel.backgroundColor)
                case "side_right": appearance.rightPanelHex = ScoreboardDisplayStyle.renderHex(panel.backgroundColor)
                case "side_center": appearance.centerPanelHex = ScoreboardDisplayStyle.renderHex(panel.backgroundColor)
                default: break
                }
            }
            appearance.leftScoreHex = style.renderColor("mainScore", slot: "side_left") ?? appearance.leftScoreHex
            appearance.rightScoreHex = style.renderColor("mainScore", slot: "side_right") ?? appearance.rightScoreHex
            appearance.leftSecondaryHex = style.renderColor("setGameScore", slot: "side_left")
                ?? style.renderColor("setScore", slot: "side_left") ?? appearance.leftSecondaryHex
            appearance.rightSecondaryHex = style.renderColor("setGameScore", slot: "side_right")
                ?? style.renderColor("setScore", slot: "side_right") ?? appearance.rightSecondaryHex
        }
        return appearance
    }

    private static func validColor(_ value: Any?) -> String? {
        guard let raw = value as? String else { return nil }
        let hex = raw.trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard hex.count == 6 || hex.count == 8,
              hex.allSatisfy({ $0.isNumber || "abcdef".contains(Character($0.lowercased())) }) else {
            return nil
        }
        return "#" + hex.uppercased()
    }

    // MARK: - sportState 投影（对齐安卓 projectDisplaySportState）

    private static let commonSportKeys: Set<String> = [
        "currentSet", "servingTeam", "servingSide", "serverSlotIndex", "receiverSlotIndex", "team0ScreenSide",
        "multiGridColumns", "multiGridTileGap", "multiGridOuterPadding",
        "multiGridNamePlacement", "multiGridNameTopPadding", "multiGridLargeScore",
        "leftDisplayScore", "rightDisplayScore", "leftDetail", "rightDetail", "resultScoreLevel"
    ]

    /// S1 project checkpoints carry the rule snapshot and server/rotation
    /// metadata in `sportState`. These keys are shared by every S1 game type
    /// (simple score, badminton, table tennis, volleyball, football, ...).
    private static let s1SportKeys: Set<String> = [
        "matchCompletionMode", "maxSets", "pointsToSet", "pointCap", "winByTwo",
        "autoChangeSides", "decidingSetSideSwitchPoint", "finalSetPointsToWin",
        "badmintonMode", "competitionFormat", "forfeitWinnerId", "clockStage",
        "receiverSlotIndex", "team0CourtOrderSwapped", "team1CourtOrderSwapped",
        "serverVisualSlot", "doublesLeftTopName", "doublesLeftBottomName",
        "doublesRightTopName", "doublesRightBottomName"
    ]

    private static let s1GameTypes: Set<String> = [
        "simple_score", "badminton", "badminton_doubles", "pingpong", "pingpong_doubles",
        "volleyball", "beach_volleyball", "air_volleyball", "football", "football_5v5",
        "shuttlecock", "squash", "billiards"
    ]

    private static let sportKeysByGameType: [String: Set<String>] = [
        "badminton": ["badmintonServerSide", "competitionFormat", "ruleProfileVersion", "layoutKind", "teamCourtPlayers",
                      "badmintonTeam0YellowCount", "badmintonTeam0RedCount", "badmintonTeam0Disqualified",
                      "badmintonTeam1YellowCount", "badmintonTeam1RedCount", "badmintonTeam1Disqualified"],
        "badminton_doubles": ["badmintonServerSide", "competitionFormat", "ruleProfileVersion", "layoutKind", "teamCourtPlayers",
                              "badmintonTeam0YellowCount", "badmintonTeam0RedCount", "badmintonTeam0Disqualified",
                              "badmintonTeam1YellowCount", "badmintonTeam1RedCount", "badmintonTeam1Disqualified"],
        "shuttlecock": ["badmintonServerSide", "competitionFormat", "ruleProfileVersion", "layoutKind", "teamCourtPlayers"],
        "squash": ["competitionFormat", "ruleProfileVersion"],
        "pingpong": ["tableTennisTeam0TimeoutUsed", "tableTennisTeam0Yellow", "tableTennisTeam0RedCount",
                     "tableTennisTeam1TimeoutUsed", "tableTennisTeam1Yellow", "tableTennisTeam1RedCount"],
        "pingpong_doubles": ["tableTennisTeam0TimeoutUsed", "tableTennisTeam0Yellow", "tableTennisTeam0RedCount",
                             "tableTennisTeam1TimeoutUsed", "tableTennisTeam1Yellow", "tableTennisTeam1RedCount"],
        "tennis": ["tennisDeuceMode", "tennisIsTieBreak", "tennisTiebreakOnly", "tennisIsDeuce", "tennisAdvantage",
                  "doublesRotationVersion", "serverSlotIndex",
                   "competitionFormat", "ruleProfileVersion", "softTennisMatchGames", "padelDeuceMode", "starPointReturnedAdvantages"],
        "tennis_doubles": ["tennisDeuceMode", "tennisIsTieBreak", "tennisTiebreakOnly", "tennisIsDeuce", "tennisAdvantage",
                  "doublesRotationVersion", "serverSlotIndex",
                           "competitionFormat", "ruleProfileVersion", "softTennisMatchGames", "padelDeuceMode", "starPointReturnedAdvantages"],
        "soft_tennis": ["tennisDeuceMode", "tennisIsTieBreak", "tennisTiebreakOnly", "tennisIsDeuce", "tennisAdvantage",
                  "doublesRotationVersion", "serverSlotIndex",
                        "competitionFormat", "ruleProfileVersion", "softTennisMatchGames", "padelDeuceMode", "starPointReturnedAdvantages"],
        "padel": ["tennisDeuceMode", "tennisIsTieBreak", "tennisTiebreakOnly", "tennisIsDeuce", "tennisAdvantage",
                  "doublesRotationVersion", "serverSlotIndex",
                  "competitionFormat", "ruleProfileVersion", "softTennisMatchGames", "padelDeuceMode", "starPointReturnedAdvantages"],
        "pickleball": ["pickleballTeam0PartnersSwapped", "pickleballTeam1PartnersSwapped"],
        "pickleball_doubles": ["pickleballTeam0PartnersSwapped", "pickleballTeam1PartnersSwapped"],
        "snooker": ["snookerLeftBreak", "snookerRightBreak", "snookerMaxFrames",
                    "snookerDoublesPlayers", "snookerDoublesStrikerId", "snookerDoublesStrikerName", "snookerDoublesWaitingId"],
        "boxing": ["boxingCurrentRound", "boxingMaxRounds", "boxingOutcomeWinner", "boxingOutcomeMethod", "boxingOutcomeRound", "resultScoreLevel"],
        "eight_ball": ["eightBallTargetRacks", "eightBallHandicapRacks", "eightBallHandicapBeneficiary",
                       "pairNames", "pairSingles", "pairFlipped", "pairTarget", "pairRack", "pairShooter", "pairWaiting",
                       "pairSolid", "pairTrackBalls", "pairPotted", "pairOpening", "pairFree", "pairBehind",
                       "pairStart", "pairEnd", "pairWinner"],
        "nine_ball": ["chasePlayerCount", "chasePlayerNames", "chasePlayerCounts", "chaseLeftCounts", "chaseRightCounts", "chasePoints",
                      "chaseRuleVersion", "chaseRoundNumber", "chaseBreakerPlayer", "chaseCurrentShooter", "chasePlayerPoints",
                      "chaseHandoffDoubleEnabled", "chasePendingHandoffFrom", "chasePendingHandoffTo", "chasePendingHandoffRound",
                      "chaseSmallGoldAllPay", "chaseGoldRetainsBreak", "chaseFolkBreakRule", "chaseRuleFamily", "chasePointScheme", "chaseBreakRule", "chaseHandoffEnabled", "chaseTotalRacks", "chaseRackFouls", "chasePenaltyRules"],
        "archery_dual": ["archeryCurrentShooter", "archeryArrowsLeftThisSet", "archeryArrowsRightThisSet",
                         "archeryArrowsPerSet"],
        "basketball": ["basketballRuleSet", "basketballPeriodSeconds", "basketballOvertimeSeconds", "basketballCurrentPeriod", "basketballIsOT", "basketballLeftFouls", "basketballRightFouls",
                       "basketballGameTime", "basketballShotTime", "basketballGameTimeMs", "basketballShotTimeMs", "basketballGameRunning", "basketballShotRunning",
                       "basketballClockRevision", "basketballClockStarted", "basketballTimeoutActive"],
        "three_basketball": ["basketballCurrentPeriod", "basketballIsOT", "basketballLeftFouls", "basketballRightFouls",
                             "basketballGameTime", "basketballShotTime", "basketballGameTimeMs", "basketballShotTimeMs", "basketballGameRunning", "basketballShotRunning",
                             "basketballClockRevision", "basketballClockStarted", "basketballTimeoutActive"],
        "basketball_training": ["trainingMode", "trainingPoints",
                                "trainingOneMade", "trainingOneMiss", "trainingTwoMade", "trainingTwoMiss",
                                "trainingThreeMade", "trainingThreeMiss"],
        "football": ["footballTeam0Goals", "footballTeam1Goals"],
        "football_5v5": ["footballTeam0Goals", "footballTeam1Goals"],
        "football_shooting_training": ["shootingMode",
                                       "shootingPenaltyMade", "shootingPenaltyMiss",
                                       "shootingFreeKickMade", "shootingFreeKickMiss",
                                       "shootingInsideMade", "shootingInsideMiss",
                                       "shootingOutsideMade", "shootingOutsideMiss"],
        "douniu": ["douniuMode", "douniuTarget", "douniuAttacker", "douniuDefender", "douniuQueue",
                   "douniuBallCount", "douniuStart", "douniuEnd", "douniuWinner", "douniuShowTime"],
        "mahjong": ["mahjongProtocolVersion", "mahjongRuleset", "mahjongHandNumber", "mahjongDealerIndex",
                    "mahjongDealerStreak", "mahjongSeatWinds", "mahjongRoundLabel", "mahjongLastDeltas",
                    "mahjongCurrentHandDeltas", "mahjongLastEventText", "mahjongHandWinnerIndexes",
                    "mahjongHandSelfDrawIndexes",
                    "mahjongBaseScore", "mahjongMaxFan", "mahjongCapScore"],
        "multi_scoreboard": ["multiScoreMode", "multiScoreCurrentRound", "multiScoreRoundDeltas"],
        "uno": ["unoRoundCount", "unoTargetScore", "unoGameWins"],
        "guandan": ["guandanRedRank", "guandanBlueRank", "guandanLeftAFailCount", "guandanRightAFailCount",
                    "guandanTripleAEnabled", "guandanBankerTeam"],
        "shengji": ["shengjiRedRank", "shengjiBlueRank", "shengjiBankerTeam"]
    ]

    private static func projectSportState(_ state: ScoreboardDisplayState) -> [String: Any]? {
        guard let sportState = state.sportState, !sportState.isEmpty else { return nil }
        var allowed = commonSportKeys.union(sportKeysByGameType[state.gameType] ?? [])
        if s1GameTypes.contains(state.gameType) {
            allowed.formUnion(s1SportKeys)
        }
        if state.gameType == "basketball" || state.gameType == "three_basketball" {
            allowed.formUnion(["basketballGameTime", "basketballShotTime", "basketballGameTimeMs", "basketballShotTimeMs", "basketballClockRevision",
                               "basketballGameRunning", "basketballShotRunning", "basketballClockStarted", "basketballTimeoutActive"])
        }
        var projected: [String: Any] = [:]
        for (key, value) in sportState where allowed.contains(key) {
            if let wire = wireValue(value) {
                projected[key] = wire
            }
        }
        if state.gameType == "snooker", state.sportString("team0ScreenSide") == "right" {
            swapSnookerBreaks(&projected)
        }
        return projected.isEmpty ? nil : projected
    }

    // The external wire uses screen positions, while iOS tracks breaks by logical team.
    // Swap only at the wire boundary so local displays and room state keep their semantics.
    private static func swapSnookerBreaks<Value>(_ values: inout [String: Value]) {
        let left = values["snookerLeftBreak"]
        values["snookerLeftBreak"] = values["snookerRightBreak"]
        values["snookerRightBreak"] = left
    }

    private static func wireValue(_ value: ScoreboardDisplayValue) -> Any? {
        switch value {
        case .string(let value): return value
        case .integer(let value): return value
        case .double(let value): return value
        case .boolean(let value): return value
        case .strings(let value): return value
        case .integers(let value): return value
        case .integersArrays(let value): return value
        case .stringRows(let rows): return rows.prefix(3).map { $0.prefix(2).map { String($0.prefix(160)) } }
        case .integerMap(let value): return value
        }
    }

    private static func decodeValue(_ value: Any) -> ScoreboardDisplayValue? {
        switch value {
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .boolean(number.boolValue)
            }
            if number.doubleValue == number.doubleValue.rounded() && abs(number.doubleValue) < 9_007_199_254_740_992 {
                return .integer(number.intValue)
            }
            return .double(number.doubleValue)
        case let string as String:
            return .string(string)
        case let strings as [String]:
            return .strings(strings)
        case let rows as [[String]]:
            return .stringRows(rows.prefix(3).map { $0.prefix(2).map { String($0.prefix(160)) } })
        case let arrays as [[Any]]:
            // 嵌套整数数组（九球 chasePlayerCounts），来自安卓/鸿蒙的 JSON wire 格式。
            let rows: [[Int]] = arrays.map { row in
                row.compactMap { ($0 as? NSNumber)?.intValue }
            }
            guard rows.allSatisfy({ !$0.isEmpty }) else { return nil }
            return .integersArrays(rows)
        case let integers as [NSNumber]:
            return .integers(integers.map(\.intValue))
        case let object as [String: Any]:
            guard !object.isEmpty, object.values.allSatisfy({ $0 is NSNumber }) else { return nil }
            return .integerMap(object.compactMapValues { ($0 as? NSNumber)?.intValue })
        default:
            return nil
        }
    }

    // MARK: - 数值工具

    private static func int(_ value: Any?) -> Int? {
        (value as? NSNumber)?.intValue
    }

    private static func int64(_ value: Any?) -> Int64? {
        (value as? NSNumber)?.int64Value
    }

    static func currentWallClockMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}
