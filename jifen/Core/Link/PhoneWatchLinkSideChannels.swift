import Foundation
import LinkCore
import Observation
import RecordCore
import ScoreCore
import UIKit


extension PhoneWatchLinkService {
    /// Force a connectivity status refresh for the Watch Link settings page.
    func refreshConnectivity() {
        transport.refreshStatus()
        connectivityStatus = transport.status
        pushCommonNamesToWatch()
    }

    /// Interactive setup cannot wake the Watch app. Refresh immediately before
    /// creating a linked session so an unavailable Watch never receives a queued
    /// setup request that appears later without the user's context.
    func validateInteractiveWatchAvailability() throws {
        transport.refreshStatus()
        connectivityStatus = transport.status
        guard connectivityStatus.isSupported,
              connectivityStatus.isActivated,
              connectivityStatus.isPaired,
              connectivityStatus.isWatchAppInstalled else {
            throw InteractiveStartError.watchUnavailable
        }
        guard connectivityStatus.isReachable else {
            throw InteractiveStartError.watchAppNotForeground
        }
    }

    /// Push current phone common names to the watch via application context (always-latest).
    func pushCommonNamesToWatch() {
        guard connectivityStatus.isSupported,
              connectivityStatus.isActivated,
              connectivityStatus.isPaired,
              connectivityStatus.isWatchAppInstalled else { return }
        let snapshot = CommonNamesManager.shared.currentSyncSnapshot()
            .budgetConstrainedData()
        let context: [String: Any] = [
            WatchConnectivityTransport.commonNamesContextKey: snapshot.applicationContextValue()
        ]
        do {
            try transport.updateApplicationContext(context)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    /// Route reliable files through the same receiver as other intent frames.
    func handleReceivedFile(_ data: Data, metadata: [String: Any]) {
        let kind = metadata[WatchConnectivityTransport.transferFileKindKey] as? String
        if kind == WatchTransferFileKind.watchRecord.rawValue {
            handleWatchRecordTransfer(data)
            return
        }
        if kind == WatchTransferFileKind.intentFrame.rawValue {
            handleIncoming(data)
            return
        }
        if (try? JSONDecoder().decode(WatchRecordTransferPayload.self, from: data)) != nil {
            handleWatchRecordTransfer(data)
        }
    }

    func handleWatchRecordTransfer(_ data: Data) {
        if let watchID = ingestWatchRecordData(data) {
            transport.clearPendingWatchRecords(ids: [watchID])
        }
    }

    /// The acknowledgement uses the original Watch ID, while the phone stores
    /// the normalized ID for opening the record from phone UI.
    private func ingestWatchRecordData(_ data: Data) -> String? {
        guard let payload = try? JSONDecoder().decode(WatchRecordTransferPayload.self, from: data) else {
            #if DEBUG
            print("[PhoneLink] ingestWatchRecordData: failed to decode payload")
            #endif
            return nil
        }
        do {
            let id = try WatchStandaloneRecordIngestor.ingest(payload)
            #if DEBUG
            print("[PhoneLink] ingest succeeded, record id=\(id)")
            #endif
            lastSyncedWatchRecordId = id
            return payload.id
        } catch {
            #if DEBUG
            print("[PhoneLink] ingest failed: \(error.localizedDescription)")
            #endif
            lastErrorMessage = error.localizedDescription
            return nil
        }
    }

    /// Phone side of the catch-up handshake: ingest records the watch just sent and
    /// tell the watch to drop the ones we successfully ingested.
    func receivePendingWatchRecords(_ datas: [Data]) {
        #if DEBUG
        print("[PhoneLink] receivePendingWatchRecords count=\(datas.count)")
        #endif
        guard !datas.isEmpty else { return }
        var ingestedIds: [String] = []
        var seenIds = Set<String>()
        for data in datas {
            if let id = ingestWatchRecordData(data), seenIds.insert(id).inserted {
                ingestedIds.append(id)
            }
        }
        guard !ingestedIds.isEmpty else { return }
        transport.clearPendingWatchRecords(ids: ingestedIds)
        #if DEBUG
        print("[PhoneLink] acknowledged \(ingestedIds.count) pending watch records")
        #endif
    }

    /// Ask the watch for any finished-record transfers it queued but we never received.
    /// Debounced so repeated connectivity changes don't spam the watch.
    func requestPendingWatchRecordsFromWatch() {
        guard !watchRecordCatchUpInFlight else { return }
        watchRecordCatchUpInFlight = true
        transport.requestPendingWatchRecords()
        #if DEBUG
        print("[PhoneLink] requested pending watch records (catch-up)")
        #endif
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            self?.watchRecordCatchUpInFlight = false
        }
    }


    func handleCommonNameMutations(_ data: Data) {
        guard let batch = try? JSONDecoder().decode(CommonNameMutationBatch.self, from: data),
              !batch.mutations.isEmpty else { return }
        let acknowledgement = CommonNamesManager.shared.applyWatchMutations(batch.mutations)
        do {
            // Keeps every result so the Watch dequeues by mutationId; only an
            // oversized canonical snapshot is budget-constrained and re-encoded.
            let acknowledgementData = try acknowledgement.encodedWithinControlBudget()
            try transport.transferCommonNameMutationAcknowledgement(acknowledgementData)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
        if !acknowledgement.results.contains(where: { $0.status == .applied }) {
            pushCommonNamesToWatch()
        }
    }

    func handleConnectivityStatusChange(_ status: WatchConnectivityStatus) {
        let becameReachable = !connectivityStatus.isReachable && status.isReachable
        connectivityStatus = status
        pushCommonNamesToWatch()
        flushPendingSessionEnds()
        rescheduleRetryIfNeeded()
        guard status.isReachable else { return }
        if becameReachable, let handle = activeSession?.handle {
            requestWatchIntentReplay(handle: handle)
        }
        requestStatusForActiveSession()
        requestPendingWatchRecordsFromWatch()
    }

    func requestStatusForActiveSession() {
        guard let handle = activeSession?.handle else { return }
        Task { [weak self] in
            guard let self, self.activeSession?.handle == handle else { return }
            // 尽力而为的后台状态刷新。超时必须与手表确认/开局窗口（20s）对齐，
            // 否则手表尚在确认时手机会过早判定“状态响应超时”。该刷新失败属于
            // 非致命事件，不应弹出“联动失败”对话框——只有开局流程自身的 setup
            // 超时才会以红字内联显示在设置弹窗里（与手表端行为一致）。
            _ = try? await queryStatus(
                timeoutSeconds: PhoneWatchLinkService.statusQueryTimeoutSeconds
            )
        }
    }
}
