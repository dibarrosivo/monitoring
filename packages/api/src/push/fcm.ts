import { createHmac, createSign } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { CANAL_PUSH, SONIDO_ALARMA, type CanalPush } from '@monitoring/shared';
import { secretoSesiones } from '../secretos.js';

/**
 * Envío por Firebase Cloud Messaging (API HTTP v1) sin SDK: la cuenta de
 * servicio firma un JWT, Google lo cambia por un token de acceso de una
 * hora, y con ese token se manda cada mensaje. Si no hay credenciales
 * configuradas (FIREBASE_CREDENCIALES apunta a un archivo inexistente), el
 * push queda apagado y el resto del sistema ni se entera.
 */

interface CuentaServicio {
  project_id: string;
  client_email: string;
  private_key: string;
  token_uri: string;
}

let cuenta: CuentaServicio | null | undefined;
let tokenAcceso: { valor: string; vence: number } | null = null;

function cargarCuenta(): CuentaServicio | null {
  if (cuenta !== undefined) return cuenta;
  const ruta = process.env.FIREBASE_CREDENCIALES;
  try {
    cuenta = ruta ? (JSON.parse(readFileSync(ruta, 'utf8')) as CuentaServicio) : null;
  } catch {
    cuenta = null;
  }
  return cuenta;
}

export function pushDisponible(): boolean {
  return cargarCuenta() !== null;
}

function base64url(entrada: Buffer | string): string {
  return Buffer.from(entrada).toString('base64').replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_');
}

async function obtenerTokenAcceso(): Promise<string> {
  const c = cargarCuenta();
  if (!c) throw new Error('Push sin configurar');
  if (tokenAcceso && tokenAcceso.vence > Date.now() + 60_000) return tokenAcceso.valor;
  const ahora = Math.floor(Date.now() / 1000);
  const cabecera = base64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const cuerpo = base64url(
    JSON.stringify({ iss: c.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: c.token_uri, iat: ahora, exp: ahora + 3600 }),
  );
  const firma = createSign('RSA-SHA256').update(`${cabecera}.${cuerpo}`).sign(c.private_key);
  const jwt = `${cabecera}.${cuerpo}.${base64url(firma)}`;
  const respuesta = await fetch(c.token_uri, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: jwt }),
  });
  if (!respuesta.ok) throw new Error(`Google no dio token de acceso: ${respuesta.status} ${await respuesta.text()}`);
  const datos = (await respuesta.json()) as { access_token: string; expires_in: number };
  tokenAcceso = { valor: datos.access_token, vence: Date.now() + datos.expires_in * 1000 };
  return tokenAcceso.valor;
}

/** Clave de acuse firmada: el teléfono la devuelve con el estado de entrega y de la voz, sin sesión. */
export function claveEco(usuarioId: number, eventoId: string | undefined): string {
  const cuerpo = `${usuarioId}.${eventoId ?? '0'}.${Math.floor(Date.now() / 1000)}`;
  const firma = createHmac('sha256', secretoSesiones()).update(cuerpo).digest('hex').slice(0, 24);
  return `${cuerpo}.${firma}`;
}

export function verificarEco(clave: string): { usuarioId: number; eventoId: string } | null {
  const partes = clave.split('.');
  if (partes.length !== 4) return null;
  const cuerpo = partes.slice(0, 3).join('.');
  const firma = createHmac('sha256', secretoSesiones()).update(cuerpo).digest('hex').slice(0, 24);
  if (firma !== partes[3]) return null;
  if (Math.floor(Date.now() / 1000) - Number(partes[2]) > 3600) return null;
  return { usuarioId: Number(partes[0]), eventoId: partes[1]! };
}

export interface MensajePush {
  titulo: string;
  cuerpo: string;
  /** Lo que el teléfono dice en voz alta (motor de voz de Android) con la app cerrada */
  habla?: string;
  /** 'alarmas' suena fuerte y pasa el modo silencio; 'avisos' es una notificación normal */
  canal: CanalPush;
  datos?: Record<string, string>;
}

export type ResultadoPush = 'enviado' | 'token-invalido' | 'error';

/** Esperas entre reintentos; su largo fija la cantidad de intentos (3). */
export const ESPERAS_REINTENTO_MS = [400, 1500];
const TIEMPO_LIMITE_MS = 10_000;

/**
 * POST a FCM con reintentos. Traído de TrueTracker (fleetview ad3727e), donde
 * producción mostró ETIMEDOUT sueltos hacia Google: sin reintento ese aviso se
 * perdía para siempre, porque el catch solo lo anotaba. En una app de alarmas
 * eso pesa más todavía.
 *
 * Reintenta los fallos de red y lo que FCM marca como transitorio (429 y 5xx).
 * Un 4xx real (token muerto, mensaje inválido) se devuelve tal cual, porque no
 * mejora reintentando. Cada intento tiene su propio límite de tiempo: sin él,
 * una conexión colgada dejaba el envío esperando para siempre.
 *
 * Si se agotan los intentos lanza un error, como antes: quien llama lo anota
 * como 'error' y NO borra el token, porque que se caiga la red no es culpa del
 * teléfono.
 */
export async function postConReintento(
  url: string,
  acceso: string,
  cuerpo: unknown,
  esperas: number[] = ESPERAS_REINTENTO_MS,
): Promise<Response> {
  let ultimo = '';
  for (let intento = 0; intento <= esperas.length; intento++) {
    if (intento > 0) await new Promise((listo) => setTimeout(listo, esperas[intento - 1]));
    try {
      const r = await fetch(url, {
        method: 'POST',
        headers: { authorization: `Bearer ${acceso}`, 'content-type': 'application/json' },
        body: JSON.stringify(cuerpo),
        signal: AbortSignal.timeout(TIEMPO_LIMITE_MS),
      });
      if (r.status !== 429 && r.status < 500) return r;
      ultimo = `HTTP ${r.status}`;
    } catch (error) {
      ultimo = (error as Error).message ?? String(error);
    }
  }
  throw new Error(`FCM inaccesible tras ${esperas.length + 1} intentos: ${ultimo}`);
}

/** Lo que FCM devolvió, traducido: enviado, token muerto, o un error que hay que anotar. */
async function interpretar(respuesta: Response): Promise<ResultadoPush> {
  if (respuesta.ok) return 'enviado';
  const texto = await respuesta.text();
  if (respuesta.status === 404 || texto.includes('UNREGISTERED') || texto.includes('INVALID_ARGUMENT')) return 'token-invalido';
  throw new Error(`FCM ${respuesta.status}: ${texto.slice(0, 200)}`);
}

/**
 * La parte del mensaje que solo lee iPhone; Android la ignora. iOS no despierta
 * a una app cerrada para que arme su propio aviso, así que el texto y la sirena
 * tienen que ir acá: con solo datos, al iPhone no le llegaría nada visible.
 * `time-sensitive` atraviesa los modos de concentración, no el interruptor de
 * silencio: eso exige un permiso especial de Apple (ver docs/APP-STORE.md).
 * `mutable-content` hace pasar el aviso por la extensión Avisos de la app, que
 * graba `habla` con la voz del teléfono y la usa de sonido: es la única forma
 * de que hable con la app cerrada. Sin texto que decir no hace falta.
 */
export function bloqueApns(mensaje: MensajePush, ahora = Date.now()) {
  const alarma = mensaje.canal === 'alarmas';
  const habla = mensaje.habla ?? mensaje.cuerpo;
  return {
    headers: {
      'apns-priority': '10',
      'apns-expiration': String(Math.floor(ahora / 1000) + 3600),
      // Un reenvío del mismo evento reemplaza al anterior en vez de duplicarlo
      ...(mensaje.datos?.eventoId ? { 'apns-collapse-id': `evento-${mensaje.datos.eventoId}` } : {}),
    },
    payload: {
      aps: {
        alert: { title: mensaje.titulo, body: mensaje.cuerpo },
        sound: alarma ? SONIDO_ALARMA : 'default',
        'interruption-level': alarma ? 'time-sensitive' : 'active',
        ...(habla ? { 'mutable-content': 1 } : {}),
      },
    },
  };
}

/** Manda un mensaje a un teléfono. 'token-invalido' significa que hay que borrar ese token. */
export async function enviarPush(token: string, mensaje: MensajePush, usuarioId = 0): Promise<ResultadoPush> {
  const c = cargarCuenta();
  if (!c) return 'error';
  const acceso = await obtenerTokenAcceso();
  // Solo datos, sin bloque "notification": así Android entrega el mensaje al
  // servicio nativo de la app aunque esté cerrada, y es la app la que arma la
  // notificación y la dice en voz alta. Con "notification" el sistema la
  // mostraría solo, muda y sin contexto.
  const respuesta = await postConReintento(`https://fcm.googleapis.com/v1/projects/${c.project_id}/messages:send`, acceso, {
    message: {
      token,
      data: { ...(mensaje.datos ?? {}), titulo: mensaje.titulo, cuerpo: mensaje.cuerpo, habla: mensaje.habla === undefined ? mensaje.cuerpo : mensaje.habla, canal: mensaje.canal, eco: claveEco(usuarioId, mensaje.datos?.eventoId) },
      android: { priority: 'high', ttl: '3600s' },
      apns: bloqueApns(mensaje),
    },
  });
  return interpretar(respuesta);
}

/**
 * Reenvío como notificación simple: mensaje CON bloque "notification", que
 * Android muestra por su cuenta aunque la app esté muerta. Sin voz, pero
 * llega. Es la red de seguridad cuando el teléfono no acusó el mensaje de
 * datos (Xiaomi y otros que matan procesos en segundo plano).
 */
export async function enviarPushSimple(token: string, mensaje: MensajePush): Promise<ResultadoPush> {
  const c = cargarCuenta();
  if (!c) return 'error';
  const acceso = await obtenerTokenAcceso();
  const respuesta = await postConReintento(`https://fcm.googleapis.com/v1/projects/${c.project_id}/messages:send`, acceso, {
    message: {
      token,
      notification: { title: mensaje.titulo, body: mensaje.cuerpo },
      data: { ...(mensaje.datos ?? {}), reenvio: '1' },
      android: {
        priority: 'high',
        notification: {
          // La misma etiqueta con que la app muestra el aviso original
          // (AvisosService.java): si los dos llegan, Android deja uno solo
          ...(mensaje.datos?.eventoId ? { tag: `evento-${mensaje.datos.eventoId}` } : {}),
          channel_id: CANAL_PUSH[mensaje.canal],
          sound: mensaje.canal === 'alarmas' ? SONIDO_ALARMA : 'default',
          notification_priority: mensaje.canal === 'alarmas' ? 'PRIORITY_MAX' : 'PRIORITY_HIGH',
        },
      },
      apns: bloqueApns(mensaje),
    },
  });
  return interpretar(respuesta);
}
