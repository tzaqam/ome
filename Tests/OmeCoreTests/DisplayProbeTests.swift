import Testing
@testable import OmeCore

@Suite struct DisplayProbeTests {
    static let dumpsys = """
    ACTIVITY MANAGER ACTIVITIES (dumpsys activity activities)
    Display #0 (activities from top to bottom):
      RootTask #6609: type=home mode=fullscreen
          * Hist #0: ActivityRecord{525c51d u0 com.sec.android.app.launcher/.activities.LauncherActivity t6609}
      Resumed activities in task display areas (from top to bottom):
        ResumedActivity: ActivityRecord{525c51d u0 com.sec.android.app.launcher/.activities.LauncherActivity t6609}
    Display #44 (activities from top to bottom):
      RootTask #6635: type=standard mode=fullscreen
          * Hist #0: ActivityRecord{21b4e43 u0 com.android.settings/.Settings t6635}
    Display #2 (activities from top to bottom):
      Resumed activities in task display areas (from top to bottom):
      ResumedActivity: ActivityRecord{db20677 u0 com.nintendo.znca/.BootActivity t6650}
    ActivityTaskSupervisor state:
      mFocusedApp=ActivityRecord{db20677 u0 com.nintendo.znca/.BootActivity t6650}
    """

    @Test func parsesDisplayId() {
        #expect(DisplayProbe.displayId(fromLogLine: "[server] INFO: New display: 1920x1080/160 (id=43)") == 43)
        #expect(DisplayProbe.displayId(fromLogLine: "[server] INFO: Device: [samsung] samsung SM-G975F (Android 12)") == nil)
    }

    @Test func detectsActivityOnDisplay() {
        #expect(DisplayProbe.hasApp("com.android.settings", onDisplay: 44, dumpsys: Self.dumpsys))
        #expect(!DisplayProbe.hasApp("com.nintendo.znca", onDisplay: 2, dumpsys: Self.dumpsys))
        #expect(!DisplayProbe.hasApp("com.android.settings", onDisplay: 99, dumpsys: Self.dumpsys))
        #expect(!DisplayProbe.hasApp("com.android.settings", onDisplay: 4, dumpsys: Self.dumpsys))
    }

    @Test func android13PaddedHistEntriesCount() {
        let dumpsys = """
        Display #7 (activities from top to bottom):
          * Task{5261aff #12884 type=standard A=10372:org.videolan.vlc U=0 visible=true}
            * Hist  #0: ActivityRecord{b99ffe7 u0 org.videolan.vlc/.gui.MainActivity} t12884}
        Display #0 (activities from top to bottom):
        """
        #expect(DisplayProbe.hasApp("org.videolan.vlc", onDisplay: 7, dumpsys: dumpsys))
    }

    /// Going back from an app's first screen on One UI tablets leaves Samsung's secondary-display launcher there,
    /// a wallpaper the window cannot leave; it does not count as the app.
    @Test func secondaryLauncherIsNotTheApp() {
        let dumpsys = """
        Display #7 (activities from top to bottom):
          * Task{5261aff #12910 type=home}
              * Hist  #0: ActivityRecord{7ea14bc u0 com.sec.android.app.launcher/com.android.launcher3.secondarydisplay.SecondaryDisplayLauncher} t12910}
        Display #0 (activities from top to bottom):
        """
        #expect(!DisplayProbe.hasApp("org.videolan.vlc", onDisplay: 7, dumpsys: dumpsys))
    }

    /// "Back" on the app's first screen only moves its task behind Samsung's launcher on Android 13: the app is
    /// still listed on the display, but the window shows the wallpaper.
    @Test func appBehindTheLauncherDoesNotCount() {
        let dumpsys = """
        Display #54 (activities from top to bottom):
          * Task{b511662 #12990 type=home ?? U=0 visible=true}
            * Task{59dcb84 #12991 type=home A=10130:com.sec.android.app.launcher U=0 rootTaskId=12990 visible=true}
              * Hist  #0: ActivityRecord{216f016 u0 com.sec.android.app.launcher/com.android.launcher3.secondarydisplay.SecondaryDisplayLauncher} t12991}
          * Task{64129b9 #12992 type=standard A=10372:org.videolan.vlc U=0 visible=false}
            * Hist  #0: ActivityRecord{a2aef80 u0 org.videolan.vlc/.gui.MainActivity} t12992}
        Display #0 (activities from top to bottom):
        """
        #expect(!DisplayProbe.hasApp("org.videolan.vlc", onDisplay: 54, dumpsys: dumpsys))
    }

    @Test func appStartedAsItsOwnTaskIsAGuest() {
        let dumpsys = """
        Display #77 (activities from top to bottom):
          RootTask #6786: type=standard mode=fullscreen
            * Task{d445883 #6786 type=standard A=10496:com.example.tool U=0 visible=true mode=fullscreen translucent=false sz=1}
              * Hist #0: ActivityRecord{de8df3d u0 com.example.tool/.MainActivity t6786}
          RootTask #6785: type=standard mode=fullscreen
            * Task{59b479b #6785 type=standard A=10064:com.google.android.packageinstaller U=0 visible=false}
              * Hist #0: ActivityRecord{5ba4107 u0 com.google.android.packageinstaller/com.android.packageinstaller.DeleteStagedFileOnResult t6785}
          RootTask #6783: type=standard mode=fullscreen
            * Task{740356e #6783 type=standard A=10314:com.example.files U=0 visible=false}
              * Hist #0: ActivityRecord{a56b4e9 u0 com.example.files/.Main t6783}
        Display #0 (activities from top to bottom):
        """
        #expect(DisplayProbe.guest(onDisplay: 77, owner: "com.example.files", dumpsys: dumpsys)
                == .init(rootTaskId: 6786, package: "com.example.tool"))
        #expect(DisplayProbe.guest(onDisplay: 77, owner: "com.example.tool", dumpsys: dumpsys) == nil)
        #expect(DisplayProbe.guest(onDisplay: 0, owner: "com.example.files", dumpsys: dumpsys) == nil)
    }

    @Test func otherAppsInsideTheOwnersTaskAreNotGuests() {
        let dumpsys = """
        Display #12 (activities from top to bottom):
          * Task{64129b9 #12992 type=standard A=10372:com.example.files U=0 visible=true}
            * Hist  #1: ActivityRecord{a2aef81 u0 com.android.documentsui/.picker.PickActivity} t12992}
            * Hist  #0: ActivityRecord{a2aef80 u0 com.example.files/.MainActivity} t12992}
        """
        #expect(DisplayProbe.guest(onDisplay: 12, owner: "com.example.files", dumpsys: dumpsys) == nil)
    }

    /// Android 13 has no RootTask lines; nested tasks name their root, and the launcher on top is no guest.
    @Test func android13TasksAndHomeOnTop() {
        let guestOnTop = """
        Display #54 (activities from top to bottom):
          * Task{64129ba #12993 type=standard A=10373:com.example.tool U=0 visible=true}
            * Hist  #0: ActivityRecord{a2aef82 u0 com.example.tool/.Main} t12993}
          * Task{64129b9 #12992 type=standard A=10372:org.videolan.vlc U=0 visible=false}
            * Hist  #0: ActivityRecord{a2aef80 u0 org.videolan.vlc/.gui.MainActivity} t12992}
        """
        #expect(DisplayProbe.guest(onDisplay: 54, owner: "org.videolan.vlc", dumpsys: guestOnTop)
                == .init(rootTaskId: 12993, package: "com.example.tool"))
        let homeOnTop = """
        Display #54 (activities from top to bottom):
          * Task{b511662 #12990 type=home ?? U=0 visible=true}
            * Task{59dcb84 #12991 type=home A=10130:com.sec.android.app.launcher U=0 rootTaskId=12990 visible=true}
              * Hist  #0: ActivityRecord{216f016 u0 com.sec.android.app.launcher/com.android.launcher3.secondarydisplay.SecondaryDisplayLauncher} t12991}
          * Task{64129b9 #12992 type=standard A=10372:org.videolan.vlc U=0 visible=false}
            * Hist  #0: ActivityRecord{a2aef80 u0 org.videolan.vlc/.gui.MainActivity} t12992}
        """
        #expect(DisplayProbe.guest(onDisplay: 54, owner: "org.videolan.vlc", dumpsys: homeOnTop) == nil)
    }
}
