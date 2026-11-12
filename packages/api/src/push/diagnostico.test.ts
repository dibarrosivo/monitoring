import { describe, expect, it } from 'vitest';
import { crearFiltroDiagnostico } from './diagnostico.js';

describe('crearFiltroDiagnostico', () => {
  it('un teléfono en bucle no llena el registro: pasa el tope y el resto se cuenta', () => {
    const f = crearFiltroDiagnostico({ max: 3, ventanaMs: 1000 });
    const escritos = Array.from({ length: 1000 }, (_, i) => f.anotar('brayan', i / 10)).filter(Boolean);
    expect(escritos).toEqual([{ omitidos: 0 }, { omitidos: 0 }, { omitidos: 0 }]);
  });

  it('pasada la ventana vuelve a escribir y dice cuántos se saltó', () => {
    const f = crearFiltroDiagnostico({ max: 1, ventanaMs: 1000 });
    f.anotar('a', 0);
    f.anotar('a', 10);
    f.anotar('a', 20);
    expect(f.anotar('a', 1000)).toEqual({ omitidos: 2 });
    expect(f.anotar('a', 2000)).toEqual({ omitidos: 0 });
  });

  it('el bucle de un teléfono no tapa los reportes de los demás', () => {
    const f = crearFiltroDiagnostico({ max: 1, ventanaMs: 1000 });
    f.anotar('a', 0);
    expect(f.anotar('a', 1)).toBeNull();
    expect(f.anotar('b', 1)).toEqual({ omitidos: 0 });
  });
});
