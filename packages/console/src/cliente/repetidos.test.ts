import { describe, expect, it } from 'vitest';
import { crearFiltroRepetidos } from './repetidos.js';

describe('crearFiltroRepetidos', () => {
  it('el mismo error en bucle pasa una sola vez por ventana', () => {
    const pasa = crearFiltroRepetidos(1000);
    expect(Array.from({ length: 500 }, (_, i) => pasa('error', i)).filter(Boolean)).toHaveLength(1);
    expect(pasa('error', 1000)).toBe(true);
  });

  it('las etapas distintas pasan todas', () => {
    const pasa = crearFiltroRepetidos(1000);
    expect(['iniciando', 'registrando', 'registrado'].map((e) => pasa(e, 0))).toEqual([true, true, true]);
  });

  it('un bucle con textos siempre distintos también tiene tope', () => {
    const pasa = crearFiltroRepetidos(1000, 5);
    expect(Array.from({ length: 100 }, (_, i) => pasa(`error ${i}`, 0)).filter(Boolean)).toHaveLength(5);
  });
});
