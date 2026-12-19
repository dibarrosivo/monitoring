/** Deja pasar cada clave una vez por ventana. Con claves siempre distintas, tampoco pasan más de `max`. */
export function crearFiltroRepetidos(ventanaMs: number, max = 20): (clave: string, ahora?: number) => boolean {
  const vistas = new Map<string, number>();
  return (clave, ahora = Date.now()) => {
    for (const [k, t] of vistas) if (ahora - t >= ventanaMs) vistas.delete(k);
    if (vistas.has(clave) || vistas.size >= max) return false;
    vistas.set(clave, ahora);
    return true;
  };
}
