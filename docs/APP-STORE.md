# FST Alarma en App Store (Apple) — kit de publicación

Hermano de `PLAY-STORE.md`, y sigue el mismo camino que `docs/APP-STORE.md` de
TrueTracker. Las declaraciones se reusan entre tiendas: **si cambia una aquí,
cambia también allá**, o una de las dos queda falsa.

Escrito el 19-12-2026. Aquí no hay Mac: la app se compila y se abre en un iPhone
simulado dentro de GitHub (`.github/workflows/ios.yml`). **Nunca se ha probado en
un iPhone real.**

## Datos fijos

| | |
|---|---|
| ID de paquete | `com.falconseguridadtotal.alarma` (el mismo de Android) |
| Cuenta de Apple | la de TrueTracker: RAMIREZ Y DI BARROS BROTHERS SPA, equipo `329QY892U6` |
| Vendedor que verá el cliente | el nombre de la SpA, no el de Falcón Seguridad Total |
| Proyecto de Firebase | `falcon-seguridad-total` |
| Versión | la de `packages/console/package.json`; el número de compilación lo pone la corrida |
| Equipos | iPhone con iOS 15 o posterior. Sin iPad: una vez publicado no se puede quitar |

## Orden de los pasos

1. **Firebase** → proyecto `falcon-seguridad-total` → Agregar app → iOS → ID
   `com.falconseguridadtotal.alarma`. Descargar `GoogleService-Info.plist`.
   **No va al repositorio**, que es público: se guarda como secreto (paso 5).
2. **developer.apple.com** → Identifiers → nuevo App ID
   `com.falconseguridadtotal.alarma` con *Push Notifications* y *Time Sensitive
   Notifications*.
3. **Clave APNs (`.p8`)** en Firebase → Configuración → Cloud Messaging → app de
   iOS. Si la de TrueTracker se creó para todo el equipo, sirve la misma; si se
   limitó a su app, hay que crear otra. Se descarga una sola vez. Sin ella los
   avisos nunca llegan.
4. **App Store Connect** → nueva app: plataforma iOS, idioma principal español,
   SKU `fst-alarma-ios`. La clave de API (rol *Admin*) puede ser la misma de
   TrueTracker.
5. **Secretos en GitHub** (repositorio `monitoring` → Settings → Secrets and
   variables → Actions). Los de TrueTracker no se comparten solos, hay que
   cargarlos también aquí:

   | Secreto | Contenido |
   |---|---|
   | `FIREBASE_IOS_PLIST` | el texto completo del `GoogleService-Info.plist` |
   | `APPLE_TEAM_ID` | `329QY892U6` |
   | `ASC_KEY_ID` | ID de la clave de API |
   | `ASC_ISSUER_ID` | Issuer ID de la misma página |
   | `ASC_KEY_P8` | el texto completo del `.p8` de la clave de API (no el de APNs) |

6. Registrar el UDID de al menos un iPhone en Devices: la firma automática lo
   pide. Sirve el mismo que se use para TrueTracker.
6b. **Para la voz con la app cerrada** (desde el 21-12-2026), en developer.apple.com:
   - Identifiers → filtro *App Groups* → **+** → `group.com.falconseguridadtotal.alarma`.
   - En el App ID `com.falconseguridadtotal.alarma`, marcar *App Groups* y elegir ese grupo.
   - La extensión usa un ID propio, `com.falconseguridadtotal.alarma.avisos`. La
     firma automática lo registra sola en la primera subida, pero sin el grupo, y
     esa subida falla («doesn't match the entitlements file's value for
     application-groups»). Abrir ese App ID, marcar *App Groups*, elegir el mismo
     grupo y volver a correr el flujo.
7. GitHub → Actions → *iOS* → Run workflow, marcando «subir». El botón aparece
   cuando el flujo está en `main`.
8. **Probar en un iPhone real con TestFlight** (lista abajo). El servidor ya
   tiene que estar desplegado con el bloque de Apple en los avisos.
9. Encender la cuenta de pruebas (`PLAY-STORE.md`, «Cuenta de prueba»), llenar la
   ficha y enviar a revisión.

Apple no exige los 12 testers de Play.

Apple exige compilar con Xcode 26; el flujo usa `macos-26`. **Desde abril de 2027
exigirá Xcode 27** (aviso ITMS-90725 que recibió TrueTracker el 19-12-2026):
cambiar el flujo a `macos-27` antes de esa fecha. El repositorio es público, así
que los minutos de macOS en GitHub no se cobran.

## Qué cambia respecto de Android

| | Android | iPhone |
|---|---|---|
| Alarma con la app cerrada | sirena y lectura en voz alta | sirena de 3 segundos y después la frase, en un solo sonido de hasta 29 s (lo graba la extensión Avisos) |
| Aviso con la app abierta | lo lee el servicio nativo | lo lee la app (`Locutor.swift`), aunque el teléfono esté en silencio |
| Teléfono en silencio | suena igual | **no suena**: vibra y aparece en pantalla |
| Modos de concentración | según el canal | las alarmas pasan, si el usuario no lo apaga |
| Confirmación de entrega | el teléfono confirma, y si no, se reenvía a los 30 s | no confirma; no se reenvía |
| Ahorro de batería | paso propio en Configuración | no hace falta |

Cómo habla con la app cerrada: iOS no deja que una app cerrada haga sonar
nada. El servidor marca el aviso con `mutable-content` y la extensión Avisos
(`ios/App/Avisos/NotificationService.swift`) lo recibe antes de que se muestre,
graba la frase con la voz en español del teléfono y la deja como sonido de esa
notificación en la carpeta compartida del grupo. Si falla o no alcanza el tiempo,
el aviso sale con su sonido de siempre. Quien apagó la voz en sus preferencias
recibe `habla` vacío y solo oye la sirena o el tono.

Para sonar en silencio, Apple exige un permiso especial, *Critical Alerts*, que
se pide por formulario y aprueba caso por caso. Una central de alarmas es un uso
defendible; se puede pedir después de publicar. Mientras no lo den, **no
prometerlo ni en la ficha ni a los clientes**.

## Probar en el iPhone antes de enviar

- [ ] El contenido no queda debajo del notch ni de la barra inferior, en los tres temas.
      Cerrar y abrir la app varias veces: en TrueTracker la cabecera a veces quedaba
      debajo de la barra de estado al arrancar. FST no debería tenerlo, porque la
      parte nativa encaja la página dentro del área segura y no depende de `env()`
- [ ] Aviso con la app cerrada: llega, suena la sirena, después se oye la frase, y al tocarlo abre el aviso
- [ ] Aviso común con la app cerrada (armado o corte de luz): se oye la frase, sin sirena
- [ ] Aviso con la app abierta: se lee una sola vez, también con el teléfono en silencio
- [ ] Apagar la voz en las preferencias: el siguiente aviso suena sin frase
- [ ] Con música sonando: baja mientras habla y vuelve después
- [ ] Negar las notificaciones: la app explica qué pasa y lleva a Ajustes
- [ ] Escribir en los formularios: la pantalla no se queda ampliada
- [ ] Iniciar sesión, cerrar la app, abrirla: la sesión sigue
- [ ] Armar y desarmar un panel que lo permita
- [ ] Cerrar sesión: ya no llegan avisos a ese teléfono

## Ficha

**Nombre** (27 de 30): `FST Alarma — Monitoreo 24 h`

**Subtítulo** (28 de 30): `Su alarma, desde el teléfono`

**Palabras clave** (máx. 100 bytes): `alarma,seguridad,monitoreo,panel,sensor,robo,pánico,casa,negocio,armar,central,avisos,Falcón`

**Texto promocional** (máx. 170): Sepa en el momento qué pasa en su casa o negocio: avisos de alarma, quién armó o desarmó y el estado de cada panel conectado a nuestra central.

**Descripción** (máx. 4000):

```
FST Alarma es la aplicación para los clientes de Falcón Seguridad Total, la
central de monitoreo de alarmas de Santa Ana de Coro.

Si su alarma está conectada a nuestra central, esta app le muestra lo que pasa
en su sitio y le avisa en el momento, sin tener que llamar a nadie.

AVISOS AL INSTANTE
• La alarma de su sitio llega al teléfono con sonido de sirena
• Pánico, incendio, coacción y emergencia médica entran como aviso prioritario
• Armado y desarmado, cortes de electricidad, batería baja y fallas de
  comunicación
• Usted elige qué avisos quiere recibir y cuáles no

SUS ALARMAS, DE UN VISTAZO
• Todos sus sitios en una pantalla: cuáles están armados y cuáles no
• Cuándo fue la última señal de cada panel y quién armó o desarmó
• El historial de lo que pasó, día por día

CONTROL DEL PANEL
• En los equipos que lo permiten, arme y desarme desde el teléfono
• Modo ausente y modo casa, con el estado de cada zona
• Toda orden queda registrada con su nombre y la hora

SU LISTA DE LLAMADAS
• A quién llamamos si entra una alarma, y en qué orden
• Agregue, cambie o quite contactos usted mismo; la central lo ve al instante
• Quién de ellos está autorizado a cancelar una alarma

BOTÓN DE PÁNICO
• Un botón que abre una emergencia en la central. Hay que mantenerlo presionado,
  para que no se dispare sin querer

SU CUENTA
• El estado de su mensualidad y hasta cuándo está cubierto
• Las personas que usted autorizó a ver la alarma, y su acceso

La app no reemplaza al servicio de monitoreo: quien atiende una alarma, llama a
su lista de contactos y coordina con las autoridades es el personal de la
central, las 24 horas, según su contrato. El sonido de los avisos depende de la
configuración de su teléfono: en modo silencio no suenan.

FST Alarma requiere una cuenta que crea la central. Si su alarma todavía no está
conectada a Falcón Seguridad Total, escríbanos y le decimos cómo hacerlo.

La app no usa la ubicación del teléfono, ni la cámara, ni el micrófono, ni sus
contactos.
```

**Categoría**: Utilidades. Secundaria: Estilo de vida. **Precio**: gratis.
**Soporte**: https://falconseguridadtotal.com · **Privacidad**:
https://falconseguridadtotal.com/privacidad/

**Capturas**: `packages/console/assets/appstore/iphone-1..4.png` (1290×2796, la
medida de 6,9"; Apple las reduce para el resto). Datos inventados. Se regeneran
junto con las de Play: `bash scripts/capturas-play.sh`.

## Etiqueta de privacidad

Igual que `PrivacyInfo.xcprivacy` y Data Safety. Todo vinculado al usuario, para
el funcionamiento de la app, **sin seguimiento** (*tracking*):

| Dato | Motivo |
|---|---|
| Nombre y correo | la cuenta, creada por la central |
| Teléfono | la lista de llamadas que carga el propietario |
| ID del dispositivo | token de notificaciones |
| Otros datos de uso | quién armó y desarmó, y cuándo |
| Otros datos de diagnóstico | en qué etapa quedó el registro de avisos y qué versión corre |

Ubicación, fotos, contactos, micrófono y datos financieros: **no**.

**Edad**: sin contenido público, compras ni publicidad; «no» a todo lo sensible.
**Cifrado**: solo HTTPS, ya declarado en `Info.plist`.

## Notas para el revisor

Usuario `pruebas@falconseguridadtotal.com`; la clave está en el servidor
(`/opt/monitoring/pruebas-credenciales.txt`) y se escribe solo en App Store
Connect. **No borrar la cuenta Pruebas**: la usan las dos tiendas.

```
FST Alarma is the companion app for customers of Falcón Seguridad Total, an
alarm monitoring company in Venezuela. Accounts are created by our monitoring
centre when a customer signs a service contract: the app has no sign-up and no
in-app purchases. The monthly fee shown in the app is for a physical service
(24/7 monitoring of an alarm panel installed at the customer's property) and
cannot be paid inside the app.

Please use the demo account provided. Its alarm panel is simulated and sends
daily activity (opening, closing, periodic tests).

Panic button: holding it for 1.5 seconds sends a real emergency to our
operators. You may test it with the demo account; our staff know that account
is for review and will not dispatch anyone.

Native features: push notifications with a custom alarm sound and time-sensitive
delivery, and access to system settings for notification permissions.

Account and data deletion: privacidad@falconseguridadtotal.com, as described at
https://falconseguridadtotal.com/privacidad/#eliminacion
```

Antes de enviar, **avisar a los operadores**: un pánico del cliente «Pruebas»
durante la revisión es de Apple; se cierra y no se llama a nadie.

## Riesgos de la revisión

1. **Regla 4.2 (funcionalidad mínima)**: una app de Capacitor puede leerse como
   «esto es solo un sitio web». Nos defienden los avisos, que deben funcionar ese
   día con la cuenta de pruebas.
2. **Regla 5.1.1(v) (borrar la cuenta desde la app)**: se exige a las apps que
   permiten crear cuentas. El cliente no se registra, pero el propietario **sí
   agrega personas** desde «Personas con acceso a la app», y un revisor puede
   leerlo como creación de cuentas. Para Play se decidió no agregar el borrado
   (03-10-2026). Si Apple lo objeta, la salida es un «Pedir la eliminación de mi
   cuenta» en la pestaña Cuenta.
3. **Regla 3.1.1 (compras dentro de la app)**: no aplica a un servicio físico.
   Está explicado en la nota.

## Cada versión nueva

1. Subir la versión en `packages/console/package.json` (y en `build.gradle`, para
   Android). Apple no acepta repetir una versión ya publicada.
2. Empujar a `dev`: el flujo compila y abre la app en el simulador.
3. Con el cambio en `main`, correr *iOS* marcando «subir».
