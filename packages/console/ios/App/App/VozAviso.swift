import AVFoundation

/// La voz de los avisos. La usan la app abierta (Locutor) y la extensión
/// Avisos, que la graba como sonido de la notificación con la app cerrada:
/// así suena igual en los dos casos.
enum VozAviso {
    static func frase(_ texto: String, urgente: Bool) -> AVSpeechUtterance {
        let frase = AVSpeechUtterance(string: texto)
        frase.voice = voz()
        frase.rate = urgente ? AVSpeechUtteranceDefaultSpeechRate : AVSpeechUtteranceDefaultSpeechRate * 0.95
        return frase
    }

    /// La mejor voz en español del teléfono: primero las latinoamericanas y,
    /// de cada idioma, la de mejor calidad que esté descargada.
    static func voz() -> AVSpeechSynthesisVoice? {
        let voces = AVSpeechSynthesisVoice.speechVoices()
        for idioma in ["es-MX", "es-US", "es-419", "es-CO", "es-ES"] {
            let candidatas = voces.filter { $0.language == idioma }
            if let mejor = candidatas.max(by: { $0.quality.rawValue < $1.quality.rawValue }) {
                return mejor
            }
        }
        return AVSpeechSynthesisVoice(language: "es-MX") ?? voces.first { $0.language.hasPrefix("es") }
    }
}
