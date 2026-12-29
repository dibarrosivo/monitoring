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
            sirena: alarma ? Bundle.main.url(forResource: "sirena", withExtension: "wav") : nil,
            campanilla: !alarma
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
