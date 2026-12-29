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

/// Graba sirena (si hay) + pausa + voz en un .caf de 16 bits, el formato de
/// sirena.wav, con la voz ya subida de volumen.
final class Grabacion {
    private let destino: URL
    private let sirena: URL?
    private let sintetizador = AVSpeechSynthesizer()
    private let cola = DispatchQueue(label: "avisos.grabacion")
    private let formato = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 22_050, channels: 1, interleaved: true)!
    private var archivo: AVAudioFile?
    private var escritos: AVAudioFrameCount = 0
    private var conVoz = false
    /// La voz se junta entera antes de escribirla, para subirle el volumen
    private var voz: [Int16] = []
    private(set) var gananciaUsada: Float = 1
    private var listo: ((Bool) -> Void)?

    /// iOS no toca un sonido de notificación de más de 30 s: usa el de siempre
    private var maximo: AVAudioFrameCount { AVAudioFrameCount(formato.sampleRate * 29) }

    private let campanilla: Bool

    /// `campanilla`: dos notas antes de la voz, para el aviso que no lleva
    /// sirena. Sin ellas el aviso empezaría hablando, y una frase corta se pierde.
    init(destino: URL, sirena: URL?, campanilla: Bool = false) {
        self.destino = destino
        self.sirena = sirena
        self.campanilla = campanilla
    }

    func grabar(_ texto: String, urgente: Bool, listo: @escaping (Bool) -> Void) {
        cola.async { [self] in
            self.listo = listo
            do {
                archivo = try AVAudioFile(forWriting: destino, settings: formato.settings, commonFormat: .pcmFormatInt16, interleaved: true)
            } catch {
                return cerrar()
            }
            Sonidos.abrir(destino)
            if let sirena = sirena, let buffer = Self.leer(sirena) {
                escribir(buffer)
                escribir(silencio(segundos: 0.3))
            } else if campanilla {
                escribir(notas())
                escribir(silencio(segundos: 0.25))
            }
            // Si la síntesis se cuelga, se cierra con lo que haya
            cola.asyncAfter(deadline: .now() + 20) { [weak self] in self?.cerrar() }
            sintetizador.write(VozAviso.frase(texto, urgente: urgente)) { [weak self] buffer in
                guard let self = self else { return }
                let pcm = buffer as? AVAudioPCMBuffer
                self.cola.async {
                    guard let pcm = pcm, pcm.frameLength > 0 else { return self.cerrar() }
                    self.juntar(pcm)
                }
            }
        }
    }

    /// Se llama una sola vez: al terminar la voz, al fallar o al vencer el plazo.
    private func cerrar() {
        guard let listo = listo else { return }
        self.listo = nil
        if let buffer = vozAmplificada(), escribir(buffer) { conVoz = true }
        archivo = nil  // cierra el archivo
        Sonidos.abrir(destino)
        if !conVoz { try? FileManager.default.removeItem(at: destino) }
        listo(conVoz)
    }

    @discardableResult
    private func escribir(_ entrada: AVAudioPCMBuffer) -> Bool {
        guard let archivo = archivo, escritos < maximo, let buffer = Self.convertir(entrada, a: formato) else { return false }
        if buffer.frameLength > maximo - escritos {
            buffer.frameLength = maximo - escritos
        }
        do {
            try archivo.write(from: buffer)
            escritos += buffer.frameLength
            return true
        } catch {
            return false
        }
    }

    private func juntar(_ entrada: AVAudioPCMBuffer) {
        guard let buffer = Self.convertir(entrada, a: formato), let datos = buffer.int16ChannelData else { return }
        guard voz.count < Int(maximo) else { return }
        voz.append(contentsOf: UnsafeBufferPointer(start: datos[0], count: Int(buffer.frameLength)))
    }

    /// La voz del teléfono sale mucho más baja que la sirena: se sube hasta
    /// un nivel parejo y los picos se redondean en vez de recortarse.
    private func vozAmplificada() -> AVAudioPCMBuffer? {
        guard !voz.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: AVAudioFrameCount(voz.count)),
              let salida = buffer.int16ChannelData?[0] else { return nil }
        let ganancia = Self.ganancia(voz)
        gananciaUsada = ganancia
        for (i, muestra) in voz.enumerated() {
            salida[i] = Int16(Self.limitar(Float(muestra) / 32_768 * ganancia) * 32_767)
        }
        buffer.frameLength = AVAudioFrameCount(voz.count)
        voz = []
        return buffer
    }

    /// Lleva el nivel medio de lo hablado al que cada uno eligió (VolumenVoz).
    /// El de fábrica queda por encima de la sirena: en el parlante del teléfono
    /// la voz se pierde antes. Sin pasar de 24 veces.
    static func ganancia(_ muestras: [Int16]) -> Float {
        var suma: Float = 0
        var hablado = 0
        for muestra in muestras {
            let valor = Float(muestra) / 32_768
            if abs(valor) > 0.005 {  // las pausas no cuentan
                suma += valor * valor
                hablado += 1
            }
        }
        guard hablado > 0 else { return 1 }
        let medio = (suma / Float(hablado)).squareRoot()
        return min(24, max(0.25, VolumenVoz.objetivo() / medio))
    }

    /// Hasta 0.5 pasa igual; de ahí en adelante se acerca a 1 sin llegar.
    static func limitar(_ valor: Float) -> Float {
        let magnitud = abs(valor)
        if magnitud <= 0.5 { return valor }
        let suave = 0.5 + 0.5 * tanh((magnitud - 0.5) / 0.5)
        return valor < 0 ? -suave : suave
    }

    /// Dos notas que suben (la y re), con el final apagándose.
    private func notas() -> AVAudioPCMBuffer {
        let frecuencia = formato.sampleRate
        let porNota = Int(frecuencia * 0.28)
        let buffer = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: AVAudioFrameCount(porNota * 2))!
        buffer.frameLength = AVAudioFrameCount(porNota * 2)
        let salida = buffer.int16ChannelData![0]
        for (n, tono) in [880.0, 1174.66].enumerated() {
            for i in 0..<porNota {
                let t = Double(i) / frecuencia
                let entrada = min(1, t / 0.008)
                let caida = exp(-t * 9)
                salida[n * porNota + i] = Int16(sin(2 * Double.pi * tono * t) * entrada * caida * 0.8 * 32_767)
            }
        }
        return buffer
    }

    private func silencio(segundos: Double) -> AVAudioPCMBuffer {
        let cuadros = AVAudioFrameCount(formato.sampleRate * segundos)
        let buffer = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: cuadros)!
        buffer.frameLength = cuadros
        buffer.int16ChannelData?[0].initialize(repeating: 0, count: Int(cuadros))
        return buffer
    }

    private static func leer(_ url: URL) -> AVAudioPCMBuffer? {
        guard let archivo = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: archivo.processingFormat, frameCapacity: AVAudioFrameCount(archivo.length))
        else { return nil }
        do {
            try archivo.read(into: buffer)
            return buffer
        } catch {
            return nil
        }
    }

    /// La voz del teléfono sale en su propio formato (a veces float, a veces
    /// a otra frecuencia): todo se lleva al del archivo.
    private static func convertir(_ entrada: AVAudioPCMBuffer, a formato: AVAudioFormat) -> AVAudioPCMBuffer? {
        if entrada.format == formato { return entrada }
        guard let conversor = AVAudioConverter(from: entrada.format, to: formato) else { return nil }
        let proporcion = formato.sampleRate / entrada.format.sampleRate
        let capacidad = AVAudioFrameCount(Double(entrada.frameLength) * proporcion) + 1024
        guard let salida = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: capacidad) else { return nil }
        var entregado = false
        var error: NSError?
        let estado = conversor.convert(to: salida, error: &error) { _, estadoEntrada in
            if entregado {
                estadoEntrada.pointee = .endOfStream
                return nil
            }
            entregado = true
            estadoEntrada.pointee = .haveData
            return entrada
        }
        return estado == .error || error != nil ? nil : salida
    }
}

/// Los sonidos grabados van a la carpeta compartida con la app: iOS busca ahí
/// (Library/Sounds del grupo) los sonidos de las notificaciones.
enum Sonidos {
    static let grupo = "group.com.falconseguridadtotal.alarma"

    static func carpeta() -> URL? {
        guard let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: grupo) else { return nil }
        let carpeta = base.appendingPathComponent("Library/Sounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        abrir(carpeta)
        return carpeta
    }

    /// Con el teléfono bloqueado iOS no puede leer un archivo protegido, y el
    /// aviso sale con el sonido de siempre: los sonidos van sin protección.
    /// La app lo hace al abrir, porque bloqueado tampoco se puede cambiar.
    static func abrir(_ url: URL) {
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.none], ofItemAtPath: url.path)
    }

    /// La fecha va en el nombre para poder limpiar sin leer fechas de archivos
    /// (esa API exige declarar un motivo ante Apple).
    static func nombreNuevo(evento: String?, ahora: Date = Date()) -> String {
        let segundos = Int(ahora.timeIntervalSince1970)
        let id = (evento ?? "").filter { $0.isNumber }
        return "aviso-\(segundos)-\(id.isEmpty ? UUID().uuidString : id).caf"
    }

    /// Los de más de un día ya sonaron.
    static func limpiar(_ carpeta: URL, ahora: Date = Date()) {
        let limite = Int(ahora.timeIntervalSince1970) - 86_400
        let archivos = (try? FileManager.default.contentsOfDirectory(atPath: carpeta.path)) ?? []
        for nombre in archivos where nombre.hasPrefix("aviso-") {
            let partes = nombre.split(separator: "-")
            if partes.count > 1, let segundos = Int(partes[1]), segundos < limite {
                try? FileManager.default.removeItem(at: carpeta.appendingPathComponent(nombre))
            }
        }
    }
}

/// Qué tan fuerte quiere cada uno la voz de los avisos, de 0 a 100. Lo elige
/// en la app y lo lee también la extensión, así que va en un archivo de la
/// carpeta compartida (y sin protección, para leerlo con el teléfono bloqueado).
enum VolumenVoz {
    static let porDefecto = 80

    private static func archivo() -> URL? {
        guard Sonidos.carpeta() != nil else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Sonidos.grupo)?
            .appendingPathComponent("Library/volumen-voz.txt")
    }

    static func leer() -> Int {
        guard let archivo = archivo(), let texto = try? String(contentsOf: archivo, encoding: .utf8),
              let nivel = Int(texto.trimmingCharacters(in: .whitespacesAndNewlines)) else { return porDefecto }
        return min(100, max(0, nivel))
    }

    static func guardar(_ nivel: Int) {
        guard let archivo = archivo() else { return }
        try? String(min(100, max(0, nivel))).write(to: archivo, atomically: true, encoding: .utf8)
        Sonidos.abrir(archivo)
    }

    /// Nivel medio buscado: de -20 dB con la barra en cero a -3 dB al tope.
    static func objetivo(_ nivel: Int = leer()) -> Float {
        0.1 * pow(7, Float(nivel) / 100)
    }
}
