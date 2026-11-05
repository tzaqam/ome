import Testing
@testable import OmeCore

@Suite(.inSpanish) struct ManufacturerHintsTests {
    @Test func xiaomiInstallBlockNamesTheSwitch() {
        #expect(ManufacturerHints.installBlocked(manufacturer: "Xiaomi", code: "INSTALL_FAILED_USER_RESTRICTED")
            == "Activa \"Instalar vía USB\" en Opciones de desarrollador")
        #expect(ManufacturerHints.installBlocked(manufacturer: "POCO", code: "INSTALL_FAILED_USER_RESTRICTED") != nil)
        #expect(ManufacturerHints.installBlocked(manufacturer: "samsung", code: "INSTALL_FAILED_USER_RESTRICTED") == nil)
        #expect(ManufacturerHints.installBlocked(manufacturer: "Xiaomi", code: nil) == nil)
    }

    @Test func vivoAsksToAcceptOnThePhone() {
        #expect(ManufacturerHints.installBlocked(manufacturer: "vivo", code: "INSTALL_FAILED_ABORTED")
            == "Acepta la instalación en el teléfono")
    }

    @Test func inputBlockIsTheInjectionSecurityExceptionOnly() {
        #expect(ManufacturerHints.isInputBlocked(serverLogLine: "java.lang.SecurityException: Injecting input events requires the caller (or the source of the instrumentation, if any) to have the INJECT_EVENTS permission."))
        #expect(!ManufacturerHints.isInputBlocked(serverLogLine: "INFO: INJECT_EVENTS granted"))
        #expect(!ManufacturerHints.isInputBlocked(serverLogLine: "java.lang.SecurityException: Permission Denial"))
    }

    @Test func inputBlockHintPerFamily() {
        #expect(ManufacturerHints.inputBlocked(manufacturer: "Redmi")
            == "Activa \"Depuración USB (ajustes de seguridad)\" en Opciones de desarrollador")
        #expect(ManufacturerHints.inputBlocked(manufacturer: "realme").contains("Supervisión de permisos"))
        #expect(ManufacturerHints.inputBlocked(manufacturer: "OnePlus").contains("Supervisión de permisos"))
        #expect(ManufacturerHints.inputBlocked(manufacturer: "Google") == "El teléfono no permite clics desde la Mac")
    }
}
