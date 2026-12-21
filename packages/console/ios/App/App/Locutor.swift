import AVFoundation

/// Lee en voz alta los avisos que llegan con la app abierta. Suena aunque el
/// teléfono esté en silencio, como en Android, y baja la música mientras habla.
///
/// La voz del teléfono sale muy baja si se la deja hablar directo: cada frase
/// se graba primero con el volumen subido (Grabacion) y se toca esa grabación.
/// Si la grabación falla, habla directo.
final class Locutor: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    static let compartido = Locutor()

    private let sintetizador = AVSpeechSynthesizer()
    /// Un mismo evento llega por el aviso y por el tiempo real: se dice una vez
    private var dichos: [String: Date] = [:]
    private var pendientes: [(texto: String, urgente: Bool)] = []
    private var grabacion: Grabacion?
    private var reproductor: AVAudioPlayer?
    private var numero = 0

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
        if urgente {
            // Una emergencia no espera detrás de un aviso de batería
            pendientes.insert((limpio, true), at: 0)
            grabacion = nil
            reproductor?.stop()
            reproductor = nil
            if sintetizador.isSpeaking {
                sintetizador.stopSpeaking(at: .immediate)
            }
        } else {
            pendientes.append((limpio, false))
        }
        seguir()
    }

    private func seguir() {
        guard grabacion == nil, reproductor == nil, !sintetizador.isSpeaking else { return }
        guard !pendientes.isEmpty else { return soltar() }
        let (texto, urgente) = pendientes.removeFirst()
        numero += 1
        let destino = FileManager.default.temporaryDirectory.appendingPathComponent("voz-\(numero % 8).caf")
        try? FileManager.default.removeItem(at: destino)
        let grabacion = Grabacion(destino: destino, sirena: nil)
        self.grabacion = grabacion
        grabacion.grabar(texto, urgente: urgente) { [weak self] listo in
            DispatchQueue.main.async {
                // Si una emergencia la desplazó, esta grabación ya no se usa
                guard let self = self, self.grabacion === grabacion else { return }
                self.grabacion = nil
                self.sonar(listo ? destino : nil, texto: texto, urgente: urgente)
            }
        }
    }

    private func sonar(_ archivo: URL?, texto: String, urgente: Bool) {
        let sesion = AVAudioSession.sharedInstance()
        try? sesion.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? sesion.setActive(true)
        if let archivo = archivo, let reproductor = try? AVAudioPlayer(contentsOf: archivo) {
            reproductor.delegate = self
            reproductor.volume = 1
            self.reproductor = reproductor
            if reproductor.play() { return }
            self.reproductor = nil
        }
        sintetizador.speak(VozAviso.frase(texto, urgente: urgente))
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        terminado(player)
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        terminado(player)
    }

    private func terminado(_ player: AVAudioPlayer) {
        guard player === reproductor else { return }
        reproductor = nil
        seguir()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        seguir()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        seguir()
    }

    /// Al terminar la cola, la música vuelve a su volumen.
    private func soltar() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
