import Foundation
import OSLog

nonisolated enum UserFacingError: LocalizedError {
    case operationFailed

    private static let logger = Logger(subsystem: "com.douhua.jifen.ios", category: "OperationError")

    var errorDescription: String? {
        NSLocalizedString("operation_could_not_complete", value: "Could not complete the operation.", comment: "")
    }

    static func genericFailure(for error: Error) -> Self {
        let diagnostic = error as NSError
        logger.error("Operation failed in \(diagnostic.domain, privacy: .public), code \(diagnostic.code, privacy: .public)")
        return .operationFailed
    }

    static func message(for error: Error) -> String {
        if let networkError = error as? URLError,
           [.notConnectedToInternet, .timedOut].contains(networkError.code) {
            return URLError(networkError.code).localizedDescription
        }
        if let message = (error as? LocalizedError)?.errorDescription,
           !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return message
        }
        return genericFailure(for: error).localizedDescription
    }
}
