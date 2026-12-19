import UIKit
import Capacitor

/// El puente de Capacitor, con el plugin propio de la app registrado.
class PuenteViewController: CAPBridgeViewController {
    override open func capacitorDidLoad() {
        bridge?.registerPluginInstance(PermisosPlugin())
    }
}

/// Deja la consola dentro del área segura (fuera del notch y de la barra
/// inferior) y pinta las franjas con el color del tema. Es lo mismo que hace
/// MainActivity.java en Android: así ninguna pantalla necesita saber de notches.
class ContenedorViewController: UIViewController {
    private let puente = PuenteViewController()
    private var estiloBarra: UIStatusBarStyle = .lightContent

    override func viewDidLoad() {
        super.viewDidLoad()
        // Hasta que la consola avise su tema, el de por defecto: oscuro
        view.backgroundColor = UIColor(red: 10 / 255, green: 22 / 255, blue: 38 / 255, alpha: 1)
        addChild(puente)
        guard let web = puente.view else { return }
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        let seguro = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: seguro.topAnchor),
            web.bottomAnchor.constraint(equalTo: seguro.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: seguro.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: seguro.trailingAnchor),
        ])
        puente.didMove(toParent: self)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { estiloBarra }

    func pintarBarras(oscuro: Bool, fondo: UIColor) {
        view.backgroundColor = fondo
        estiloBarra = oscuro ? .lightContent : .darkContent
        setNeedsStatusBarAppearanceUpdate()
    }
}
