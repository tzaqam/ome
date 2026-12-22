import Foundation

public enum SetupGuide {
    public enum Action: Equatable, Sendable {
        case retryCompanion, openMacNotifications, done
    }

    public struct Page: Equatable, Sendable {
        public let symbol: String
        public let title: String
        public let steps: [String]
        public let action: Action?

        public init(symbol: String, title: String, steps: [String], action: Action?) {
            self.symbol = symbol
            self.title = title
            self.steps = steps
            self.action = action
        }
    }

    public static func page(for status: SetupStatus) -> Page {
        guard status.adbFound else {
            return Page(symbol: "terminal", title: tr("Instala adb", "Install adb"), steps: ["brew install android-platform-tools"], action: nil)
        }
        switch status.phone {
        case .missing where status.phoneSearchExpired:
            return Page(symbol: "cable.connector", title: tr("Activa la depuración USB", "Turn On USB Debugging"),
                        steps: [tr("Ajustes › Acerca del teléfono", "Settings › About phone"), tr("Toca 7 veces \"Número de compilación\"", "Tap \"Build number\" 7 times"),
                                tr("Opciones de desarrollador › Depuración USB", "Developer options › USB debugging")],
                        action: nil)
        case .missing:
            return Page(symbol: "cable.connector", title: tr("Conecta el teléfono", "Connect the Phone"), steps: [], action: nil)
        case .unauthorized:
            return Page(symbol: "iphone.radiowaves.left.and.right", title: tr("Acepta en el teléfono", "Accept on the Phone"),
                        steps: [tr("Marca \"Permitir siempre desde esta computadora\"", "Check \"Always allow from this computer\"")], action: nil)
        case .ready:
            break
        }
        switch status.companion {
        case .waiting:
            return Page(symbol: "cable.connector", title: tr("Conectando con el teléfono", "Connecting to the Phone"), steps: [], action: nil)
        case .installing:
            return Page(symbol: "arrow.down.app", title: tr("Instalando la app de apoyo", "Installing the Companion App"), steps: [], action: nil)
        case let .failed(reason):
            return Page(symbol: "exclamationmark.triangle", title: reason, steps: [], action: .retryCompanion)
        case .linked:
            break
        }
        if status.macNotifications == false {
            return Page(symbol: "bell.slash", title: tr("Notificaciones desactivadas", "Notifications Off"), steps: [], action: .openMacNotifications)
        }
        return Page(symbol: "checkmark.circle", title: tr("Listo", "Done"), steps: [], action: .done)
    }
}
