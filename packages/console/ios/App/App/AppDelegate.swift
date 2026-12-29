import UIKit
import Capacitor
import FirebaseCore
import FirebaseMessaging

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Deja la carpeta de sonidos legible con el teléfono bloqueado
        _ = Sonidos.carpeta()
        // Con un archivo de Firebase ausente o vacío, configure() cierra la app.
        // Sin avisos todavía sirve para ver la alarma y mandar un pánico.
        if let ruta = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
           let datos = NSDictionary(contentsOfFile: ruta), datos["GOOGLE_APP_ID"] is String,
           let opciones = FirebaseOptions(contentsOfFile: ruta) {
            FirebaseApp.configure(options: opciones)
        }
        return true
    }

    // El plugin de Capacitor entrega en iOS el token crudo de APNs, y el
    // servidor envía por FCM, que no lo acepta: se canjea por el token de FCM.
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        guard FirebaseApp.app() != nil else {
            let error = NSError(domain: "FSTAlarma", code: 1, userInfo: [NSLocalizedDescriptionKey: "Firebase sin configurar en esta compilación"])
            NotificationCenter.default.post(name: .capacitorDidFailToRegisterForRemoteNotifications, object: error)
            return
        }
        Messaging.messaging().apnsToken = deviceToken
        Messaging.messaging().token { token, error in
            if let error = error {
                NotificationCenter.default.post(name: .capacitorDidFailToRegisterForRemoteNotifications, object: error)
            } else if let token = token {
                NotificationCenter.default.post(name: .capacitorDidRegisterForRemoteNotifications, object: token)
            }
        }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NotificationCenter.default.post(name: .capacitorDidFailToRegisterForRemoteNotifications, object: error)
    }
}
