// Testwerkzeug: claudetouch-ctl <greet|settings|quit>
import Foundation
let cmd = CommandLine.arguments.dropFirst().first ?? "settings"
DistributedNotificationCenter.default().postNotificationName(.init("de.mjy.claudetouch.cmd"), object: cmd, userInfo: nil, deliverImmediately: true)
