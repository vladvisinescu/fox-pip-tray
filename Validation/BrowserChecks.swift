import Foundation

@main
struct BrowserChecks {
    static func main() {
        let cases = [
            ("Picture-in-Picture", "Pause", "Play", "Mute", "Unmute"),
            ("Picture-in-Picture", "Pausar", "Reproducir", "Silenciar", "Restaurar sonido"),
            ("Picture-in-picture", "Pausar", "Reproducir", "Silenciar", "Activar el sonido"),
            ("Picture-in-Picture", "Pausa", "Reproducir", "Silenciar", "Activar sonido"),
            ("Picture-in-Picture", "Pausar", "Reproducir", "Silenciar", "Desilenciar"),
            ("Incrustation vidéo", "Pause", "Lecture", "Couper le son", "Réactiver le son"),
            ("Bild-im-Bild", "Anhalten", "Abspielen", "Ton aus", "Ton an"),
            ("Picture-in-Picture", "Pausa", "Riproduci", "Disattiva audio", "Attiva audio"),
            ("Picture-in-Picture", "Pausar", "Reproduzir", "Silenciar", "Ativar som"),
            ("Vídeo em janela flutuante", "Pausa", "Reproduzir", "Silenciar", "Repor som"),
            ("Imagine în imagine", "Pauză", "Redă", "Dezactivează sonorul", "Activează sonorul")
        ]
        for (window, pause, play, mute, unmute) in cases {
            precondition(PiPIdentity.matches(title: window))
            precondition(PlaybackAction.pause.reverse(for: pause) == false)
            precondition(PlaybackAction.pause.reverse(for: play) == true)
            precondition(PlaybackAction.mute.reverse(for: mute) == false)
            precondition(PlaybackAction.mute.reverse(for: unmute) == true)
        }
        precondition(!PiPIdentity.matches(title: nil))
        precondition(!PiPIdentity.matches(title: "Picture-in-Picture — Firefox"))
        precondition(PlaybackAction.pause.reverse(for: "Unmute") == nil)
        precondition(PlaybackAction.mute.reverse(for: "Unknown") == nil)
        precondition(Browser(rawValue: "example.firefox") == nil)
        precondition(PiPIdentity.mergedOrder(previous: [9, 3], current: [3, 10, 9]) == [9, 3, 10])
        precondition(PiPIdentity.mergedOrder(previous: [9, 3, 10], current: [10, 9]) == [9, 10])
        precondition(PiPIdentity.mergedOrder(previous: [9], current: []) == [])
        print("Passed PiP controls for seven languages, regional variants and shared window ordering.")
    }
}
