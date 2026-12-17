import Foundation
@preconcurrency import UserNotifications

actor ApprovalNotificationManager {
    private let center = UNUserNotificationCenter.current()
    private var notifiedApprovalIDs = Set<String>()

    func requestAuthorizationIfNeeded() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                return false
            }
        @unknown default:
            return false
        }
    }

    func notifyApprovalRequested(_ approval: PendingApproval) async {
        guard !notifiedApprovalIDs.contains(approval.id) else {
            return
        }

        let granted = await requestAuthorizationIfNeeded()
        guard granted else {
            return
        }

        notifiedApprovalIDs.insert(approval.id)

        let content = UNMutableNotificationContent()
        content.title = "Codex Approval Required"

        let commandSnippet = approval.command?.trimmingCharacters(in: .whitespacesAndNewlines)
        let reasonSnippet = approval.reason?.trimmingCharacters(in: .whitespacesAndNewlines)

        if let commandSnippet, !commandSnippet.isEmpty {
            content.body = "\(approval.kind): \(commandSnippet)"
        } else if let reasonSnippet, !reasonSnippet.isEmpty {
            content.body = "\(approval.kind): \(reasonSnippet)"
        } else {
            content.body = "\(approval.kind) request in thread \(approval.threadId)"
        }

        content.sound = .default
        content.interruptionLevel = .timeSensitive

        let request = UNNotificationRequest(
            identifier: "approval-\(approval.id)",
            content: content,
            trigger: nil
        )

        do {
            try await center.add(request)
        } catch {
            // Best-effort only.
        }
    }

    func markApprovalResolved(id: String) {
        notifiedApprovalIDs.remove(id)
        center.removeDeliveredNotifications(withIdentifiers: ["approval-\(id)"])
        center.removePendingNotificationRequests(withIdentifiers: ["approval-\(id)"])
    }
}
