import AVFoundation

/// Lee en voz alta los avisos que llegan con la app abierta. Suena aunque el
/// teléfono esté en silencio, como en Android, y baja la música mientras habla.
final class Locutor: NSObject, AVSpeechSynthesizerDelegate {
    static let compartido = Locutor()

    private let sintetizador = AVSpeechSynthesizer()
    /// Un mismo evento llega por el aviso y por el tiempo real: se dice una vez
    private var dichos: [String: Date] = [:]

    private override init() {
        super.init()
        sintetizador.delegate = self
    }

    /// Llamar desde el hilo principal.
    func decir(_ texto: String, urgente: Bool, clave: String?) {
        let limpio = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpio.isEmpty else { return }
        let ahora = Date()
        dichos = dichos.filter { ahora.timeIntervalSince($0.value) < 120 }
        if let clave = clave, !clave.isEmpty {
            if dichos[clave] != nil { return }
            dichos[clave] = ahora
        }
        let sesion = AVAudioSession.sharedInstance()
        try? sesion.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? sesion.setActive(true)
        // Una emergencia no espera detrás de un aviso de batería
        if urgente && sintetizador.isSpeaking {
            sintetizador.stopSpeaking(at: .immediate)
        }
        sintetizador.speak(VozAviso.frase(limpio, urgente: urgente))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        soltar()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        soltar()
    }

    /// Al terminar la cola, la música vuelve a su volumen.
    private func soltar() {
        guard !sintetizador.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
