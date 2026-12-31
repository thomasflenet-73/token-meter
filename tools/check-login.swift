// Used by tools/selftest-login.sh: watches a Token Meter started with --fond.
//   swift tools/check-login.swift windows <pid>   prints how many normal windows it has on screen
//   swift tools/check-login.swift reopen <pid>    opens it again, as the Finder does
import AppKit

let what = CommandLine.arguments[1], pid = pid_t(CommandLine.arguments[2])!
if what == "windows" {
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    print(all.filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0 }.count)
} else {
    let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication),
                                       targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
                                       returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    do { _ = try event.sendEvent(options: [.noReply], timeout: 3) } catch { print("not sent: \(error)"); exit(1) }
}
