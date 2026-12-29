import { registerPlugin } from '@capacitor/core';
import { esNativo } from '../api.js';

/**
 * Puente al plugin nativo de permisos (ver PermisosPlugin.java). En el
 * navegador no existe: todo devuelve "no aplica".
 */
export interface EstadoPermisos {
  fabricante: string;
  modelo: string;
  /** Xiaomi, Huawei, Oppo, Vivo, Samsung: matan apps en segundo plano si no se las autoriza */
  necesitaInicioAutomatico: boolean;
  notificaciones: boolean;
  bateriaSinRestriccion: boolean;
}

interface PluginPermisos {
  estado(): Promise<EstadoPermisos>;
  pedirBateria(): Promise<void>;
  abrirInicioAutomatico(): Promise<{ abierto: string }>;
  abrirAjustesApp(): Promise<{ abierto: string }>;
  barras(o: { oscuro: boolean; fondo: string }): Promise<void>;
  /** Solo iPhone: lee el texto con la voz del teléfono, aunque esté en silencio */
  hablar(o: { texto: string; urgente?: boolean; clave?: string }): Promise<void>;
  /** Solo iPhone: qué tan fuerte sale la voz de los avisos en este teléfono, de 0 a 100 */
  volumenVoz(): Promise<{ nivel: number }>;
  fijarVolumenVoz(o: { nivel: number }): Promise<{ nivel: number }>;
}

const Permisos = registerPlugin<PluginPermisos>('Permisos');

export async function estadoPermisos(): Promise<EstadoPermisos | null> {
  if (!esNativo()) return null;
  try {
    return await Permisos.estado();
  } catch {
    return null;
  }
}
export const pedirBateria = () => Permisos.pedirBateria().catch(() => undefined);
export const abrirInicioAutomatico = () => Permisos.abrirInicioAutomatico().catch(() => undefined);
export const abrirAjustesApp = () => Permisos.abrirAjustesApp().catch(() => undefined);

export const hablarNativo = (texto: string, urgente = false, clave?: string) =>
  Permisos.hablar({ texto, urgente, clave }).catch(() => undefined);

/** null donde no existe: Android, la web, o una app de iPhone anterior a la barra. */
export const leerVolumenVoz = (): Promise<number | null> =>
  Permisos.volumenVoz().then((r) => r.nivel).catch(() => null);
export const fijarVolumenVoz = (nivel: number) => Permisos.fijarVolumenVoz({ nivel }).catch(() => undefined);

/** Franjas de la barra de estado y de navegación al tono del tema (solo en la app). */
export function pintarBarrasDelSistema(oscuro: boolean, fondo: string): void {
  if (!esNativo()) return;
  Permisos.barras({ oscuro, fondo }).catch(() => undefined);
}

const CLAVE_INICIO_AUTO = 'monitoring.inicioAutomaticoListo';
export function inicioAutomaticoMarcado(): boolean {
  try {
    return localStorage.getItem(CLAVE_INICIO_AUTO) === 'si';
  } catch {
    return false;
  }
}
export function marcarInicioAutomatico(listo: boolean): void {
  try {
    if (listo) localStorage.setItem(CLAVE_INICIO_AUTO, 'si');
    else localStorage.removeItem(CLAVE_INICIO_AUTO);
  } catch {
    // sin almacenamiento, se vuelve a preguntar
  }
}
