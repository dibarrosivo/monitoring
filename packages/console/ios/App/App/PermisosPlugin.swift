import UIKit
import UserNotifications
import Capacitor

/// La parte de iPhone de PermisosPlugin.java. Aquí no existen el ahorro de
/// batería por app ni el inicio automático: solo el permiso de notificaciones,
/// las barras del sistema y la voz.
@objc(PermisosPlugin)
public class PermisosPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "PermisosPlugin"
    public let jsName = "Permisos"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "estado", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "abrirAjustesApp", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "barras", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hablar", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "volumenVoz", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "fijarVolumenVoz", returnType: CAPPluginReturnPromise),
    ]

    @objc func estado(_ call: CAPPluginCall) {
        UNUserNotificationCenter.current().getNotificationSettings { ajustes in
            call.resolve([
                "fabricante": "Apple",
                "modelo": "iPhone",
                "necesitaInicioAutomatico": false,
                "notificaciones": ajustes.authorizationStatus == .authorized,
                "bateriaSinRestriccion": true,
            ])
        }
    }

    @objc func abrirAjustesApp(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard let url = URL(string: UIApplication.openSettingsURLString) else {
                call.reject("No se pudo abrir los ajustes")
                return
            }
            UIApplication.shared.open(url)
            call.resolve(["abierto": "ajustes"])
        }
    }

    @objc func barras(_ call: CAPPluginCall) {
        let oscuro = call.getBool("oscuro") ?? true
        let fondo = call.getString("fondo") ?? (oscuro ? "#0a1626" : "#ffffff")
        guard let color = Self.color(fondo) else {
            call.reject("color inválido: \(fondo)")
            return
        }
        DispatchQueue.main.async { [weak self] in
            (self?.bridge?.viewController?.parent as? ContenedorViewController)?.pintarBarras(oscuro: oscuro, fondo: color)
            call.resolve()
        }
    }

    /// Lee un aviso con la app abierta (ver Locutor). Con la app cerrada lo
    /// lee la extensión Avisos.
    @objc func hablar(_ call: CAPPluginCall) {
        let texto = call.getString("texto") ?? ""
        let urgente = call.getBool("urgente") ?? false
        let clave = call.getString("clave")
        DispatchQueue.main.async {
            Locutor.compartido.decir(texto, urgente: urgente, clave: clave)
            call.resolve()
        }
    }

    /// Qué tan fuerte sale la voz de los avisos en este teléfono (0 a 100).
    @objc func volumenVoz(_ call: CAPPluginCall) {
        call.resolve(["nivel": VolumenVoz.leer()])
    }

    @objc func fijarVolumenVoz(_ call: CAPPluginCall) {
        VolumenVoz.guardar(call.getInt("nivel") ?? VolumenVoz.porDefecto)
        call.resolve(["nivel": VolumenVoz.leer()])
    }

    /// Acepta #rrggbb y #rgb: el CSS minificado abrevia #ffffff a #fff.
    private static func color(_ texto: String) -> UIColor? {
        var hex = texto.hasPrefix("#") ? String(texto.dropFirst()) : texto
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let n = UInt32(hex, radix: 16) else { return nil }
        return UIColor(red: CGFloat((n >> 16) & 0xff) / 255, green: CGFloat((n >> 8) & 0xff) / 255, blue: CGFloat(n & 0xff) / 255, alpha: 1)
    }
}
