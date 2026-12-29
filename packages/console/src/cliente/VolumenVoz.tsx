import { useEffect, useState } from 'react';
import { esIOS, esNativo } from '../api.js';
import { fijarVolumenVoz, leerVolumenVoz } from './permisos.js';
import { hablar } from './voz.js';

/**
 * Barra para elegir qué tan fuerte sale la voz de los avisos. Solo en el
 * iPhone, donde la app graba la voz y puede subirla o bajarla; se guarda en
 * el teléfono, no en la cuenta: cada teléfono suena distinto.
 */
export function VolumenVoz() {
  const [nivel, setNivel] = useState<number | null>(null);

  useEffect(() => {
    if (esNativo() && esIOS()) void leerVolumenVoz().then(setNivel);
  }, []);

  if (nivel === null) return null;

  function cambiar(nuevo: number) {
    setNivel(nuevo);
    void fijarVolumenVoz(nuevo);
  }

  return (
    <div className="flex flex-col gap-2">
      <span className="font-semibold">Volumen de la voz</span>
      <span className="text-tenue text-xs">Qué tan fuerte lee los avisos este teléfono. El tope lo pone el volumen del propio teléfono.</span>
      <div className="flex items-center gap-3">
        <input
          type="range"
          min={0}
          max={100}
          step={10}
          value={nivel}
          onChange={(e) => cambiar(Number(e.target.value))}
          aria-label="Volumen de la voz"
          className="flex-1 min-w-0 accent-acento"
        />
        <span className="font-datos text-xs text-tenue w-9 text-right">{nivel}%</span>
        <button type="button" onClick={() => hablar('Así se oyen los avisos')} className="border border-borde rounded-lg px-2 py-1.5 text-xs text-tenue hover:text-texto">
          Probar
        </button>
      </div>
    </div>
  );
}
