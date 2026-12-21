import AVFoundation
import UserNotifications

/// Con la app cerrada, iOS no deja que la app hable. Esta extensión recibe el
/// aviso antes de que se muestre, graba la frase con la voz del teléfono
/// (detrás de la sirena, si es una alarma) y la pone de sonido de la
/// notificación. Si algo falla o se acaba el tiempo, el aviso sale igual con
/// su sonido de siempre: lo que no puede pasar es que no llegue.
///
/// El servidor la activa con `mutable-content` (bloqueApns en fcm.ts).
class NotificationService: UNNotificationServiceExtension {
    private let cerrojo = NSLock()
    private var entregar: ((UNNotificationContent) -> Void)?
    private var contenido: UNMutableNotificationContent?
    private var grabacion: Grabacion?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        guard let copia = request.content.mutableCopy() as? UNMutableNotificationContent else {
            contentHandler(request.content)
            return
        }
        entregar = contentHandler
        contenido = copia

        let datos = request.content.userInfo
        let texto = ((datos["habla"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texto.isEmpty, let carpeta = Sonidos.carpeta() else {
            terminar(sonido: nil)
            return
        }
        Sonidos.limpiar(carpeta)
        let alarma = (datos["canal"] as? String) == "alarmas"
        let nombre = Sonidos.nombreNuevo(evento: datos["eventoId"] as? String)
        let grabacion = Grabacion(
            destino: carpeta.appendingPathComponent(nombre),
            sirena: alarma ? Bundle.main.url(forResource: "sirena", withExtension: "wav") : nil
        )
        self.grabacion = grabacion
        grabacion.grabar(texto, urgente: alarma) { [weak self] listo in
            self?.terminar(sonido: listo ? nombre : nil)
        }
    }

    /// iOS da unos 30 s: si la voz no estuvo lista, sale con el sonido original.
    override func serviceExtensionTimeWillExpire() {
        terminar(sonido: nil)
    }

    private func terminar(sonido: String?) {
        cerrojo.lock()
        let entregar = self.entregar
        self.entregar = nil
        cerrojo.unlock()
        guard let entregar = entregar, let contenido = contenido else { return }
        if let sonido = sonido {
            contenido.sound = UNNotificationSound(named: UNNotificationSoundName(sonido))
        }
        entregar(contenido)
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
        return carpeta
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

/// Graba sirena + pausa + voz en un .caf de 16 bits, el formato de sirena.wav.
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

    init(destino: URL, sirena: URL?) {
        self.destino = destino
        self.sirena = sirena
    }

    func grabar(_ texto: String, urgente: Bool, listo: @escaping (Bool) -> Void) {
        cola.async { [self] in
            self.listo = listo
            do {
                archivo = try AVAudioFile(forWriting: destino, settings: formato.settings, commonFormat: .pcmFormatInt16, interleaved: true)
            } catch {
                return cerrar()
            }
            if let sirena = sirena, let buffer = Self.leer(sirena) {
                escribir(buffer)
                escribir(silencio(segundos: 0.3))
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

    /// Lleva el nivel medio de lo hablado a -12 dB, sin pasar de 16 veces.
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
        return min(16, max(1, 0.25 / medio))
    }

    /// Hasta 0.6 pasa igual; de ahí en adelante se acerca a 1 sin llegar.
    static func limitar(_ valor: Float) -> Float {
        let magnitud = abs(valor)
        if magnitud <= 0.6 { return valor }
        let suave = 0.6 + 0.4 * tanh((magnitud - 0.6) / 0.4)
        return valor < 0 ? -suave : suave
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
