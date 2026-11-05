import Foundation
import Testing
@testable import OmeCore

@Suite struct UnlockerTests {
    let exe = URL(fileURLWithPath: "/opt/homebrew/bin/adb")

    @Test func detectsKeyguard() {
        #expect(Unlocker.isLocked(windowDump: "    isKeyguardShowing=true\n"))
        #expect(Unlocker.isLocked(windowDump: "  mShowingLockscreen=true mShowingDream=false"))
        #expect(!Unlocker.isLocked(windowDump: "    isKeyguardShowing=false\n"))
    }

    @Test func typesPinOnce() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "secure=true\nisKeyguardShowing=true", stderr: "")
        let unlocker = Unlocker(adb: Adb(executable: exe, runner: runner))
        _ = await unlocker.unlockOnce(serial: "R58", pin: "1234")
        let commands = runner.calls.map { $0.dropFirst(2).joined(separator: " ") }
        #expect(commands == [
            "shell dumpsys window",
            "shell input keyevent 224",
            "shell input keyevent 82",
            "shell input text 1234",
            "shell input keyevent 66",
            "shell dumpsys window",
        ])
    }

    @Test func notLockedTypesNothing() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "isKeyguardShowing=false", stderr: "")
        let unlocker = Unlocker(adb: Adb(executable: exe, runner: runner))
        #expect(await unlocker.unlockOnce(serial: "R58", pin: "1234") == .notLocked)
        #expect(runner.calls.count == 1)
    }

    @Test func wrongPinNotRetried() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "secure=true\nisKeyguardShowing=true", stderr: "")
        let unlocker = Unlocker(adb: Adb(executable: exe, runner: runner))
        #expect(await unlocker.unlockOnce(serial: "R58", pin: "0000") == .stillLocked)
        let before = runner.calls.count
        #expect(await unlocker.unlockOnce(serial: "R58", pin: "0000") == .alreadyTried)
        #expect(runner.calls.count == before)
        unlocker.connectionEnded(serial: "R58")
        #expect(await unlocker.unlockOnce(serial: "R58", pin: "0000") == .stillLocked)
    }

    @Test func pinOnlyInInputText() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "secure=true\nisKeyguardShowing=true", stderr: "")
        _ = await Unlocker(adb: Adb(executable: exe, runner: runner)).unlockOnce(serial: "R58", pin: "4321")
        let withPin = runner.calls.filter { $0.contains { $0.contains("4321") } }
        #expect(withPin.count == 1)
        #expect(withPin.first?.suffix(3) == ["input", "text", "4321"])
    }

    @Test func swipeLockNeedsNoPin() async {
        #expect(Unlocker.needsPin(windowDump: "secure=true\n isKeyguardShowing=true"))
        #expect(!Unlocker.needsPin(windowDump: "secure=false\n isKeyguardShowing=true"))
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "secure=false\nisKeyguardShowing=true", stderr: "")
        let result = await Unlocker(adb: Adb(executable: exe, runner: runner)).unlockOnce(serial: "R58", pin: nil)
        #expect(result == .dismissedSwipe)
        #expect(!runner.calls.contains { $0.contains("text") })
    }
}
