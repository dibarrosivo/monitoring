import type { FastifyRequest } from 'fastify';
import { z } from 'zod';
import { crearLimitador } from '../limite.js';

/**
 * Los teléfonos mandan cada error suelto de la app a la ruta de diagnóstico.
 * El 09-11-2026 un error en bucle en un solo teléfono mandó ~280 por segundo
 * durante horas; el servidor anotó cada uno, el disco se llenó y la central
 * quedó caída 1 h 15 min. Desde entonces se anotan como mucho `max` por
 * usuario en cada ventana; los demás solo se cuentan y el total sale en la
 * siguiente línea que sí se escribe.
 */
export function crearFiltroDiagnostico(opciones: { max: number; ventanaMs: number } = { max: 10, ventanaMs: 60_000 }) {
  const limitador = crearLimitador(opciones);
  const omitidos = new Map<string, number>();

  return {
    /** Devuelve cuántos se omitieron desde la última línea escrita, o null si este tampoco se escribe. */
    anotar(usuario: string, ahora = Date.now()): { omitidos: number } | null {
      if (!limitador.permitir(usuario, ahora)) {
        omitidos.set(usuario, (omitidos.get(usuario) ?? 0) + 1);
        return null;
      }
      const n = omitidos.get(usuario) ?? 0;
      omitidos.delete(usuario);
      return { omitidos: n };
    },
  };
}

const esquema = z.object({ etapa: z.string().max(40), detalle: z.string().max(400).nullable() });
const filtro = crearFiltroDiagnostico();

/** Lo comparten la ruta del personal y la de clientes: un solo tope por usuario. */
export function anotarDiagnostico(request: FastifyRequest): void {
  const datos = esquema.safeParse(request.body);
  if (!datos.success) return;
  const paso = filtro.anotar(request.user.email);
  if (!paso) return;
  request.log.warn({ push: datos.data, usuario: request.user.email, ...(paso.omitidos ? { omitidos: paso.omitidos } : {}) }, 'Diagnóstico de push del teléfono');
}
