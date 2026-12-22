import Testing
@testable import OmeCore

@Suite(.inSpanish) struct SetupGuideTests {
    func status(phone: PhoneState = .ready("X"), companion: CompanionState = .linked, notifications: Bool? = true,
                expired: Bool = false) -> SetupStatus {
        var s = SetupStatus(adbFound: true, phone: phone, companion: companion, macNotifications: notifications)
        s.phoneSearchExpired = expired
        return s
    }

    @Test func missingPhoneAsksToConnect() {
        let page = SetupGuide.page(for: status(phone: .missing, companion: .waiting))
        #expect(page == .init(symbol: "cable.connector", title: "Conecta el teléfono", steps: [], action: nil))
    }

    @Test func expiredSearchShowsUsbDebuggingSteps() {
        let page = SetupGuide.page(for: status(phone: .missing, companion: .waiting, expired: true))
        #expect(page.title == "Activa la depuración USB")
        #expect(page.steps == ["Ajustes › Acerca del teléfono", "Toca 7 veces \"Número de compilación\"",
                               "Opciones de desarrollador › Depuración USB"])
    }

    @Test func unauthorizedAsksToAccept() {
        let page = SetupGuide.page(for: status(phone: .unauthorized, companion: .waiting))
        #expect(page == .init(symbol: "iphone.radiowaves.left.and.right", title: "Acepta en el teléfono",
                              steps: ["Marca \"Permitir siempre desde esta computadora\""], action: nil))
    }

    @Test func companionConnecting() {
        #expect(SetupGuide.page(for: status(companion: .waiting)).title == "Conectando con el teléfono")
    }

    @Test func companionInstalling() {
        #expect(SetupGuide.page(for: status(companion: .installing)).title == "Instalando la app de apoyo")
    }

    @Test func companionFailureOffersRetry() {
        let page = SetupGuide.page(for: status(companion: .failed("No se pudo instalar la app de apoyo")))
        #expect(page == .init(symbol: "exclamationmark.triangle", title: "No se pudo instalar la app de apoyo",
                              steps: [], action: .retryCompanion))
    }

    @Test func deniedNotificationsOpenSettings() {
        #expect(SetupGuide.page(for: status(notifications: false)).action == .openMacNotifications)
    }

    @Test func doneWhenComplete() {
        #expect(SetupGuide.page(for: status()) == .init(symbol: "checkmark.circle", title: "Listo", steps: [], action: .done))
    }
}
