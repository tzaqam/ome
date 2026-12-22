import Foundation

public enum ManufacturerHints {
    private enum Family { case xiaomi, oppo, vivo, other }

    private static func family(_ manufacturer: String) -> Family {
        switch manufacturer.lowercased() {
        case "xiaomi", "redmi", "poco": .xiaomi
        case "oppo", "realme", "oneplus": .oppo
        case "vivo": .vivo
        default: .other
        }
    }

    public static func installBlocked(manufacturer: String, code: String?) -> String? {
        switch (family(manufacturer), code) {
        case (.xiaomi, "INSTALL_FAILED_USER_RESTRICTED"): tr("Activa \"Instalar vía USB\" en Opciones de desarrollador", "Turn on \"Install via USB\" in Developer options")
        case (.vivo, "INSTALL_FAILED_ABORTED"): tr("Acepta la instalación en el teléfono", "Accept the install on the phone")
        default: nil
        }
    }

    public static func inputBlocked(manufacturer: String) -> String {
        switch family(manufacturer) {
        case .xiaomi: tr("Activa \"Depuración USB (ajustes de seguridad)\" en Opciones de desarrollador", "Turn on \"USB debugging (Security settings)\" in Developer options")
        case .oppo: tr("Desactiva \"Supervisión de permisos\" en Opciones de desarrollador", "Turn off \"Permission monitoring\" in Developer options")
        case .vivo, .other: tr("El teléfono no permite clics desde la Mac", "The phone doesn't allow clicks from the Mac")
        }
    }

    /// The scrcpy server logs this exception when the maker withholds INJECT_EVENTS from adb's shell user.
    public static func isInputBlocked(serverLogLine line: String) -> Bool {
        line.contains("SecurityException") && line.contains("INJECT_EVENTS")
    }

    public static func manufacturer(adb: Adb, serial: String) async -> String {
        let result = try? await adb.shell(serial: serial, ["getprop", "ro.product.manufacturer"])
        return result?.stdout.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    public static func openDeveloperSettings(adb: Adb, serial: String) async {
        _ = try? await adb.shell(serial: serial, ["am", "start", "--display", "0", "-a",
                                                  "android.settings.APPLICATION_DEVELOPMENT_SETTINGS"])
    }
}
