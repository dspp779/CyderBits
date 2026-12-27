import Foundation
import Darwin
func pump(_ condition: () -> Bool, timeout: TimeInterval = 10) {
    let end = ProcessInfo.processInfo.systemUptime + timeout
    while !condition() && ProcessInfo.processInfo.systemUptime < end { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    precondition(condition(), "missing settings completion")
}
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let url = root.appendingPathComponent("settings.json")
let baseline = CyderSettings(fontMingLiuTarget: "songti")
let backend = CyderSettingsStore(value: baseline, url: url)
try backend.update { $0.dpi = 96 }
let original = try CyderSettingsStore.readValidated(at: url)
var first = original; first.dpi = 144
var second = original; second.wineDiagnostics = .errors
let access = CyderSettingsAccess(url: url)
var done = false
access.perform({ store in
    precondition(!Thread.isMainThread)
    try store.apply(.init(before: original, after: first))
}) { event in if case .ready = event { done = true } }
pump { done }; done = false
access.perform({ store in try store.apply(.init(before: original, after: second)); return store.value }) { event in
    if case .ready(let value) = event { precondition(value.dpi == 144 && value.wineDiagnostics == .errors); done = true }
}
pump { done }; done = false
let beforeConflict = try Data(contentsOf: url)
var conflicting = original; conflicting.dpi = 192
access.perform({ store in try store.apply(.init(before: original, after: conflicting)) }) { event in
    if case .failed(let error) = event { precondition(error is CyderSettingsAccess.Failure); done = true }
}
pump { done }
let afterConflict = try Data(contentsOf: url)
precondition(beforeConflict == afterConflict, "conflict rewrote settings")
var oneProfile = original, twoProfiles = original
oneProfile.perProfile["profile-aaaaaaaaaaaaaaaaaaaaaaaa"] = CyderExecutableSettings(arguments: ["one"])
twoProfiles.perProfile["profile-bbbbbbbbbbbbbbbbbbbbbbbb"] = CyderExecutableSettings(arguments: ["two"])
var merged = original
try CyderSettingsPatch(before: original, after: oneProfile).apply(to: &merged)
try CyderSettingsPatch(before: original, after: twoProfiles).apply(to: &merged)
precondition(merged.perProfile.count == 2)
try Data("corrupt".utf8).write(to: url)
done = false
access.perform({ store in try store.update { $0.dpi = 240 } }) { event in if case .failed = event { done = true } }
pump { done }
let corruptBytes = try Data(contentsOf: url)
precondition(corruptBytes == Data("corrupt".utf8), "corrupt history was replaced with defaults")
try FileManager.default.removeItem(at: url)
precondition(mkfifo(url.path, 0o600) == 0)
do { _ = try CyderSettingsStore.readValidated(at: url); fatalError("FIFO should fail without blocking") } catch {}
try FileManager.default.removeItem(at: url)
let gate = DispatchSemaphore(value: 0)
let lock = NSLock(); var reads = 0
let stalled = CyderSettingsAccess(url: url, deadline: 0.03, read: { _ in
    precondition(!Thread.isMainThread)
    lock.lock(); reads += 1; lock.unlock()
    gate.wait(); return original
})
var pendingEvents = 0, readyEvents = 0, busyEvents = 0
stalled.perform({ $0.value }) { event in
    if case .unconfirmed = event { pendingEvents += 1 }
    if case .ready = event { readyEvents += 1 }
}
pump { pendingEvents == 1 }
for _ in 0..<60 { stalled.perform({ $0.value }) { event in if case .busy = event { busyEvents += 1 } } }
precondition(busyEvents == 60 && readyEvents == 0)
lock.lock(); precondition(reads == 1); lock.unlock()
gate.signal(); pump { readyEvents == 1 }
precondition(pendingEvents == 1)
// Waiting handlers run in order after the result, one piece of work at a time.
var order: [String] = []
let idleGate = DispatchSemaphore(value: 0)
let idle = CyderSettingsAccess(url: url, read: { _ in original })
idle.whenIdle { order.append("now") }
precondition(order == ["now"])
idle.performWork({ idleGate.wait() }) { _ in
    order.append("result")
    idle.performWork({}) { _ in order.append("follow-up") }
}
idle.whenIdle { order.append("first"); idle.performWork({}) { _ in order.append("first done") } }
idle.whenIdle { order.append("second") }
precondition(order == ["now"])
idleGate.signal(); pump { order.count == 6 }
precondition(order == ["now", "result", "follow-up", "first", "first done", "second"], "\(order)")
print("PASS waiting for an idle settings owner: result first, in order, one at a time")
let quitGate = DispatchSemaphore(value: 0)
let quitting = CyderSettingsAccess(url: url, deadline: 0.03, read: { _ in quitGate.wait(); return original })
var quitEvents = 0, physicalReturned = false
quitting.perform({ _ in DispatchQueue.main.async { physicalReturned = true }; return true }) { _ in quitEvents += 1 }
quitting.whenIdle { quitEvents += 1 }
quitting.quiesce(); quitting.whenIdle { quitEvents += 1 }; quitGate.signal(); pump { physicalReturned }
RunLoop.main.run(until: Date().addingTimeInterval(0.06))
precondition(quitEvents == 0)
var rejected = false
quitting.perform({ _ in fatalError("work after quit") }) { event in if case .busy = event { rejected = true } }
precondition(rejected)
print("PASS settings owner: real disk merge/conflict/corruption, bounded stalled worker, deadline/late completion, quit fence, FIFO")

let independentGate = DispatchSemaphore(value: 0)
let independent = CyderSettingsAccess(url: url, deadline: 0.03, read: { _ in fatalError("auxiliary work read preferences") })
var releases = 0, independentEvents = 0
independent.performWork({ independentGate.wait() }, onRelease: { releases += 1 }) { _ in independentEvents += 1 }
independent.quiesce(); independentGate.signal()
pump { releases == 1 }
precondition(independentEvents == 0 && !independent.isBusy)
independent.performWork({ fatalError("auxiliary work after quit") }, onRelease: { releases += 1 }) { event in
    if case .busy = event { independentEvents += 1 }
}
precondition(releases == 2 && independentEvents == 1)
print("PASS auxiliary I/O owner: no preference dependency, physical release after quiesce, rejected admission releases ownership")
