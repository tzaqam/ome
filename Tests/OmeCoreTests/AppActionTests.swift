import Foundation
import Testing
@testable import OmeCore

@Suite(.inSpanish) struct AppActionTests {
    @Test func systemAppsUninstallForUserZero() {
        #expect(AppAction.uninstall.shellCommand(package: "com.x", isSystem: false) == ["pm", "uninstall", "com.x"])
        #expect(AppAction.uninstall.shellCommand(package: "com.x", isSystem: true) == ["pm", "uninstall", "--user", "0", "com.x"])
        #expect(AppAction.forceStop.shellCommand(package: "com.x", isSystem: false) == ["am", "force-stop", "com.x"])
        #expect(AppAction.clearData.shellCommand(package: "com.x", isSystem: true) == ["pm", "clear", "com.x"])
    }

    @Test func pmFailureIsNotSuccess() {
        #expect(!AppAction.succeeded(.uninstall, stdout: "Failure [DELETE_FAILED_INTERNAL_ERROR]\n"))
        #expect(AppAction.succeeded(.clearData, stdout: "Success\n"))
        #expect(AppAction.succeeded(.forceStop, stdout: ""))
    }

    @Test func destructiveActionsAskFirst() {
        #expect(AppAction.allCases.filter { $0.confirmation(appName: "x") != nil } == [.clearData, .uninstall])
        #expect(AppAction.uninstall.confirmation(appName: "Chrome")?.message == "¿Desinstalar Chrome?")
        #expect(AppAction.forceStop.confirmation(appName: "Chrome") == nil)
    }

    @Test func restartAndClearRelaunch() {
        #expect(AppAction.allCases.filter(\.relaunches) == [.restart, .clearData])
        #expect(AppAction.allCases.filter(\.closesWindow) == [.forceStop, .uninstall])
    }

    @Test func systemListMatchesWholePackageName() {
        let output = "package:com.android.chrome\npackage:com.android.chromex\n"
        #expect(AppAction.lists("com.android.chrome", in: output))
        #expect(!AppAction.lists("com.android.chr", in: output))
    }

    @Test func performReportsPmFailureLine() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 1, stdout: "Failure [DELETE_FAILED_INTERNAL_ERROR]\n", stderr: "")
        let adb = Adb(executable: URL(fileURLWithPath: "/opt/homebrew/bin/adb"), runner: runner)
        await #expect(throws: AppActionError.failed("Failure [DELETE_FAILED_INTERNAL_ERROR]")) {
            try await AppAction.uninstall.perform(package: "com.x", isSystem: false, adb: adb, serial: "R58")
        }
    }

    @Test func performFallsBackToStderr() async {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 255, stdout: "", stderr: "error: device offline\n")
        let adb = Adb(executable: URL(fileURLWithPath: "/opt/homebrew/bin/adb"), runner: runner)
        await #expect(throws: AppActionError.failed("error: device offline")) {
            try await AppAction.clearData.perform(package: "com.x", isSystem: false, adb: adb, serial: "R58")
        }
    }
}
