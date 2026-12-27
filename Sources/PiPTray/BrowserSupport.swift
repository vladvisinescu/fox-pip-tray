import Foundation

enum Browser: String, CaseIterable {
    case firefox = "org.mozilla.firefox"
    case waterfox = "net.waterfox.waterfox"

    var name: String { self == .firefox ? "Firefox" : "Waterfox" }
}

enum PlaybackAction: CaseIterable {
    case mute, pause

    var identifier: String { self == .pause ? "playpause" : "audio" }

    func title(reverse: Bool) -> String {
        switch self {
        case .pause: return reverse ? "Play All" : "Pause All"
        case .mute: return reverse ? "Unmute All" : "Mute All"
        }
    }

    // The browser's language can differ from macOS and from the other browser.
    // The button ID stays the same when playback changes. Never infer state from ID alone.
    func reverse(for label: String) -> Bool? {
        switch (self, label) {
        case (.pause, "Pause"), (.pause, "Pausa"), (.pause, "Pausar"),
             (.pause, "Anhalten"), (.pause, "Pauză"):
            return false
        case (.pause, "Play"), (.pause, "Reproducir"), (.pause, "Lecture"),
             (.pause, "Abspielen"), (.pause, "Riproduci"), (.pause, "Reproduzir"),
             (.pause, "Redă"):
            return true
        case (.mute, "Mute"), (.mute, "Silenciar"), (.mute, "Couper le son"),
             (.mute, "Ton aus"), (.mute, "Disattiva audio"), (.mute, "Dezactivează sonorul"):
            return false
        case (.mute, "Unmute"), (.mute, "Restaurar sonido"), (.mute, "Activar el sonido"),
             (.mute, "Desilenciar"), (.mute, "Activar sonido"), (.mute, "Réactiver le son"),
             (.mute, "Ton an"), (.mute, "Attiva audio"), (.mute, "Ativar som"),
             (.mute, "Repor som"), (.mute, "Activează sonorul"):
            return true
        default: return nil
        }
    }
}

enum PiPIdentity {
    static func matches(title: String?) -> Bool {
        switch title {
        case "Picture-in-Picture", "Picture-in-picture", "Bild-im-Bild", "Incrustation vidéo",
             "Vídeo em janela flutuante", "Imagine în imagine": return true
        default: return false
        }
    }

    static func mergedOrder(previous: [Int], current: [Int]) -> [Int] {
        let active = Set(current)
        return previous.filter(active.contains) + active.subtracting(previous).sorted()
    }
}
