// Schickt einen Befehl an die laufende ClaudeTouchP0.app: ctl <slot|full|dismiss|flyout|flyback|add|cycle|approval|quit>
import Foundation
let cmd = CommandLine.arguments.dropFirst().first ?? "slot"
DistributedNotificationCenter.default().postNotificationName(.init("de.mjy.claudetouch.p0.cmd"), object: cmd, userInfo: nil, deliverImmediately: true)
