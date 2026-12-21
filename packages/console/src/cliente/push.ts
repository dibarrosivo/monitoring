import { PushNotifications } from '@capacitor/push-notifications';
import { CANAL_PUSH, SONIDO_ALARMA } from '@monitoring/shared';
import { esIOS, esNativo, pedir } from '../api.js';
import { crearFiltroRepetidos } from './repetidos.js';
import { hablar } from './voz.js';

/**
 * Avisos push con la app cerrada. Solo en la app instalada (Capacitor): el
 * teléfono pide permiso, Firebase le da un token y se lo mandamos al
 * servidor, que desde ahí le avisa aunque la app no esté abierta. Al cerrar
 * sesión el token se borra del servidor para que no lleguen avisos ajenos.
 *
 * Cada paso deja rastro en `estadoPush` (y en el servidor) para poder ver en
 * la pestaña Cuenta dónde se traba si un teléfono no recibe nada.
 */

const CLAVE_TOKEN_PUSH = 'monitoring.pushToken';
const CLAVE_ESTADO = 'monitoring.pushEstado';
let iniciado = false;
// Un error en bucle no puede inundar al servidor (caída del 09-11-2026)
const esNuevo = crearFiltroRepetidos(60_000);

export interface EstadoPush {
  etapa: 'no-nativo' | 'iniciando' | 'sin-plugin' | 'plugin-cargado' | 'canales-listos' | 'pidiendo-permiso' | 'permiso-negado' | 'registrando' | 'registrado' | 'error';
  detalle?: string;
  cuando: number;
}

export function estadoPush(): EstadoPush | null {
  try {
    const crudo = localStorage.getItem(CLAVE_ESTADO);
    return crudo ? (JSON.parse(crudo) as EstadoPush) : null;
  } catch {
    return null;
  }
}

function anotar(etapa: EstadoPush['etapa'], detalle?: string): void {
  const estado: EstadoPush = { etapa, detalle, cuando: Date.now() };
  try {
    localStorage.setItem(CLAVE_ESTADO, JSON.stringify(estado));
  } catch {
    // sin almacenamiento igual seguimos
  }
  window.dispatchEvent(new CustomEvent('push-estado', { detail: estado }));
  // El servidor lo anota en su registro: es la única forma de ver qué pasó en un teléfono ajeno
  if (etapa !== 'no-nativo' && esNuevo(`${etapa}|${detalle ?? ''}`)) {
    void pedir(`${rutaDispositivos}/diagnostico`, {
      method: 'POST',
      body: JSON.stringify({ etapa, detalle: `[v${__VERSION_APP__}] ${detalle ?? ''}`.slice(0, 400) }),
    }).catch(() => undefined);
  }
}

// Cualquier error suelto de la app también llega al servidor mientras se diagnostica el push
if (typeof window !== 'undefined') {
  window.addEventListener('error', (e) => anotar('error', `js: ${e.message} @ ${e.filename}:${e.lineno}`));
  window.addEventListener('unhandledrejection', (e) => anotar('error', `promesa: ${e.reason instanceof Error ? e.reason.message : String(e.reason)}`));
}

type Plugin = typeof PushNotifications;

/** Una llamada nativa que no responde en 15 s se da por colgada y queda anotada. */
function conTope<T>(nombre: string, promesa: Promise<T>): Promise<T> {
  return new Promise<T>((resolver, rechazar) => {
    const t = setTimeout(() => rechazar(new Error(`${nombre}: sin respuesta en 15 s`)), 15_000);
    promesa.then(
      (v) => {
        clearTimeout(t);
        resolver(v);
      },
      (e) => {
        clearTimeout(t);
        rechazar(e);
      },
    );
  });
}

/**
 * El plugin viene en el paquete principal. OJO: nunca devolver el objeto del
 * plugin desde una función async ni pasarlo por un await: al resolver la
 * promesa, JavaScript le pregunta si tiene `.then`, y el puente de Capacitor
 * lo toma como una llamada nativa que no existe ("then() is not implemented").
 */
function plugin(): Plugin | null {
  if (!esNativo()) return null;
  if (!PushNotifications) {
    anotar('sin-plugin', 'módulo vacío');
    return null;
  }
  return PushNotifications;
}

async function crearCanales(push: Plugin): Promise<void> {
  try {
    // Canales de Android: el de alarmas suena con sirena y pasa el modo silencio del teléfono.
    // Android no deja cambiar un canal ya creado: si cambia el sonido, cambia el id (y el servidor lo acompaña).
    await conTope('canal alarmas', push.createChannel({ id: CANAL_PUSH.alarmas, name: 'Alarmas y emergencias', description: 'Alarmas de su sistema. Suenan con sirena, siempre.', importance: 5, sound: SONIDO_ALARMA, vibration: true, visibility: 1, lights: true }));
    await conTope('canal avisos', push.createChannel({ id: CANAL_PUSH.avisos, name: 'Avisos', description: 'Armados, desarmados, fallas y avisos de la central.', importance: 4, sound: 'default', vibration: true, visibility: 1 }));
    for (const viejo of ['alarmas', 'avisos']) await push.deleteChannel({ id: viejo }).catch(() => undefined);
    anotar('canales-listos');
  } catch (e) {
    // Un canal mal creado no puede impedir el registro: la notificación sale por el canal por defecto
    anotar('error', `canales: ${e instanceof Error ? e.message : String(e)}`);
  }
}

/**
 * Dónde registra el teléfono su token. La app de clientes usa su propia ruta
 * (es la que trae la versión publicada); el personal de la central usa la
 * común, porque el módulo del cliente rechaza cualquier otro rol.
 */
let rutaDispositivos = '/cliente/dispositivos';

export async function iniciarPush(alTocarAviso: () => void, opciones: { personal?: boolean } = {}): Promise<void> {
  rutaDispositivos = opciones.personal ? '/dispositivos-push' : '/cliente/dispositivos';
  if (iniciado) return;
  if (!esNativo()) {
    anotar('no-nativo');
    return;
  }
  anotar('iniciando');
  const push = plugin();
  if (!push) return;
  iniciado = true;
  anotar('plugin-cargado');

  // En iOS no hay canales: el sonido y la urgencia vienen en cada aviso (ver fcm.ts)
  if (!esIOS()) await crearCanales(push);

  try {
    await push.addListener('registration', (registro) => {
      try {
        localStorage.setItem(CLAVE_TOKEN_PUSH, registro.value);
      } catch {
        // sin almacenamiento igual se registra
      }
      pedir(rutaDispositivos, { method: 'POST', body: JSON.stringify({ token: registro.value, plataforma: esIOS() ? 'ios' : 'android' }) })
        .then(() => anotar('registrado'))
        .catch((e) => anotar('error', `servidor: ${e instanceof Error ? e.message : String(e)}`));
    });
    await push.addListener('registrationError', (e) => anotar('error', `firebase: ${JSON.stringify(e).slice(0, 200)}`));
    /*
     * Con la app abierta el aviso no se muestra: ya avisa el tiempo real. En
     * Android la voz la pone el servicio nativo aun así; en el iPhone nadie lo
     * diría, así que se lee aquí. El servidor manda `habla` vacío a quien
     * apagó la voz.
     */
    await push.addListener('pushNotificationReceived', (aviso) => {
      if (!esIOS()) return;
      const d = (aviso.data ?? {}) as Record<string, unknown>;
      const texto = typeof d.habla === 'string' ? d.habla : '';
      if (texto) hablar(texto, { urgente: d.canal === 'alarmas', clave: d.eventoId ? `evento-${String(d.eventoId)}` : undefined });
    });
    await push.addListener('pushNotificationActionPerformed', () => alTocarAviso());

    let permiso = await conTope('checkPermissions', push.checkPermissions());
    anotar('pidiendo-permiso', permiso.receive);
    if (permiso.receive === 'prompt' || permiso.receive === 'prompt-with-rationale') permiso = await push.requestPermissions();
    if (permiso.receive !== 'granted') {
      anotar('permiso-negado', permiso.receive);
      return;
    }
    anotar('registrando');
    await conTope('register', push.register());
  } catch (e) {
    anotar('error', e instanceof Error ? e.message : String(e));
  }
}

/** Vuelve a intentar el alta (botón en la pestaña Cuenta). */
export async function reintentarPush(alTocarAviso: () => void, opciones: { personal?: boolean } = {}): Promise<void> {
  iniciado = false;
  await iniciarPush(alTocarAviso, opciones);
}

/** Al cerrar sesión: el servidor deja de mandarle avisos a este teléfono. */
export async function detenerPush(): Promise<void> {
  let token: string | null = null;
  try {
    token = localStorage.getItem(CLAVE_TOKEN_PUSH);
    localStorage.removeItem(CLAVE_TOKEN_PUSH);
    localStorage.removeItem(CLAVE_ESTADO);
  } catch {
    // nada
  }
  if (!token) return;
  await pedir(rutaDispositivos, { method: 'DELETE', body: JSON.stringify({ token }) }).catch(() => undefined);
}
