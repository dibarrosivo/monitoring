import { useEffect, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  crearUsuario,
  editarUsuario,
  guardarHombreMuerto,
  listarUsuarios,
  verConfiguracion,
} from '../api.js';
import type { UsuarioAdmin } from '../tipos.js';

import { BOTON, BOTON_MINI, BOTON_MINI_ROJO, CAMPO } from '../estilos.js';
import { CLAVE_MINIMA } from '@monitoring/shared';

export function Usuarios({ usuarioActualId }: { usuarioActualId: number }) {
  const { data: usuarios, isLoading } = useQuery({ queryKey: ['usuarios'], queryFn: () => listarUsuarios() });

  if (isLoading) return <p className="text-tenue">Cargando usuarios…</p>;

  return (
    <div className="max-w-3xl flex flex-col gap-4">
      <ConfigPresencia />
      <FormularioUsuario />
      <ul className="bg-superficie border border-borde rounded-sm">
        {(usuarios ?? []).map((usuario) => (
          <FilaUsuario key={usuario.id} usuario={usuario} esUsuarioActual={usuario.id === usuarioActualId} />
        ))}
      </ul>
    </div>
  );
}

/** Parámetros del control de presencia (hombre muerto) de toda la central. */
function ConfigPresencia() {
  const clienteConsultas = useQueryClient();
  const { data: config } = useQuery({ queryKey: ['configuracion'], queryFn: verConfiguracion });
  const [activo, setActivo] = useState(true);
  const [intervaloMin, setIntervaloMin] = useState('30');
  const [respuestaSeg, setRespuestaSeg] = useState('90');
  const [guardado, setGuardado] = useState(false);

  useEffect(() => {
    if (config?.hombreMuerto) {
      setActivo(config.hombreMuerto.activo);
      setIntervaloMin(String(config.hombreMuerto.intervaloMin));
      setRespuestaSeg(String(config.hombreMuerto.respuestaSeg));
    }
  }, [config]);

  const guardar = useMutation({
    mutationFn: () =>
      guardarHombreMuerto({
        activo,
        intervaloMin: Number(intervaloMin),
        respuestaSeg: Number(respuestaSeg),
      }),
    onSuccess: () => {
      setGuardado(true);
      setTimeout(() => setGuardado(false), 3000);
      void clienteConsultas.invalidateQueries({ queryKey: ['configuracion'] });
    },
  });

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        guardar.mutate();
      }}
      className="bg-superficie border border-borde rounded-sm p-4 flex flex-wrap gap-3 items-center"
    >
      <h2 className="w-full text-tenue text-xs uppercase tracking-wider">Control de presencia (hombre muerto)</h2>
      <label className="flex items-center gap-2 text-sm">
        <input type="checkbox" checked={activo} onChange={(e) => setActivo(e.target.checked)} />
        Activado
      </label>
      <label className={`flex items-center gap-1.5 text-sm ${activo ? 'text-texto' : 'text-tenue'}`}>
        cada
        <input
          type="number"
          min="1"
          max="480"
          value={intervaloMin}
          onChange={(e) => setIntervaloMin(e.target.value)}
          disabled={!activo}
          className={`${CAMPO} w-20 font-datos`}
        />
        min
      </label>
      <label className={`flex items-center gap-1.5 text-sm ${activo ? 'text-texto' : 'text-tenue'}`}>
        respuesta
        <input
          type="number"
          min="10"
          max="600"
          value={respuestaSeg}
          onChange={(e) => setRespuestaSeg(e.target.value)}
          disabled={!activo}
          className={`${CAMPO} w-20 font-datos`}
        />
        s
      </label>
      <button type="submit" disabled={guardar.isPending} className={BOTON}>
        Guardar
      </button>
      {guardado && <span className="text-ok text-sm">Guardado — aplica en las consolas en menos de un minuto</span>}
      {guardar.isError && <span className="text-prio1 text-sm">No se pudo guardar</span>}
    </form>
  );
}

function FormularioUsuario() {
  const clienteConsultas = useQueryClient();
  const [datos, setDatos] = useState({ nombre: '', email: '', clave: '', rol: 'operador' as 'admin' | 'supervisor' | 'operador' });
  const [error, setError] = useState<string | null>(null);
  const crear = useMutation({
    mutationFn: () => crearUsuario(datos),
    onSuccess: () => {
      setDatos({ nombre: '', email: '', clave: '', rol: 'operador' });
      setError(null);
      void clienteConsultas.invalidateQueries({ queryKey: ['usuarios'] });
    },
    onError: (err) => setError(err instanceof Error ? err.message : 'No se pudo crear'),
  });

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        crear.mutate();
      }}
      className="bg-superficie border border-borde rounded-sm p-4 flex flex-wrap gap-2 items-center"
    >
      <h2 className="w-full text-tenue text-xs uppercase tracking-wider">Nuevo operador</h2>
      <input value={datos.nombre} onChange={(e) => setDatos({ ...datos, nombre: e.target.value })} placeholder="Nombre" required className={CAMPO} />
      <input value={datos.email} onChange={(e) => setDatos({ ...datos, email: e.target.value })} type="email" placeholder="Email" required className={CAMPO} />
      <input
        value={datos.clave}
        onChange={(e) => setDatos({ ...datos, clave: e.target.value })}
        type="text"
        placeholder={`Clave (mín. ${CLAVE_MINIMA})`}
        required
        minLength={CLAVE_MINIMA}
        className={`${CAMPO} font-datos`}
      />
      <select value={datos.rol} onChange={(e) => setDatos({ ...datos, rol: e.target.value as 'admin' | 'supervisor' | 'operador' })} className={CAMPO}>
        <option value="operador">Operador</option>
        <option value="supervisor">Supervisor</option>
        <option value="admin">Administrador</option>
      </select>
      <button type="submit" disabled={crear.isPending} className={BOTON}>
        Crear usuario
      </button>
      {error && <span className="text-prio1 text-xs">{error}</span>}
    </form>
  );
}

function FilaUsuario({ usuario, esUsuarioActual }: { usuario: UsuarioAdmin; esUsuarioActual: boolean }) {
  const clienteConsultas = useQueryClient();
  const [claveNueva, setClaveNueva] = useState<string | null>(null);
  const refrescar = () => void clienteConsultas.invalidateQueries({ queryKey: ['usuarios'] });

  const [aviso, setAviso] = useState<{ ok: boolean; texto: string } | null>(null);
  const editar = useMutation({
    mutationFn: (cambios: { activo?: boolean; rol?: 'admin' | 'supervisor' | 'operador'; clave?: string }) => editarUsuario(usuario.id, cambios),
    onSuccess: (_fila, cambios) => {
      setClaveNueva(null);
      setAviso(cambios.clave ? { ok: true, texto: 'Clave cambiada' } : null);
      refrescar();
    },
    onError: (err) => setAviso({ ok: false, texto: (err as Error).message || 'No se pudo guardar' }),
  });
  const faltan = claveNueva === null ? 0 : CLAVE_MINIMA - claveNueva.length;

  return (
    <li className={`px-4 py-2.5 border-b border-borde/50 last:border-0 flex flex-wrap gap-3 items-center text-sm ${usuario.activo ? '' : 'opacity-50'}`}>
      <span className="font-semibold">{usuario.nombre}</span>
      <span className="font-datos text-tenue break-all min-w-0">{usuario.email}</span>
      <span className={usuario.rol === 'admin' ? 'text-acento text-xs uppercase' : 'text-tenue text-xs uppercase'}>{usuario.rol}</span>
      {!usuario.activo && <span className="text-prio2 text-xs">INACTIVO</span>}
      {esUsuarioActual && <span className="text-ok text-xs">(usted)</span>}

      <span className="ml-auto flex flex-wrap gap-3 items-center min-w-0 max-w-full">
        {claveNueva === null ? (
          <button
            onClick={() => {
              setAviso(null);
              setClaveNueva('');
            }}
            className={BOTON_MINI}
          >
            Restablecer clave
          </button>
        ) : (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              if (faltan <= 0) editar.mutate({ clave: claveNueva });
            }}
            className="flex flex-wrap gap-3 items-center min-w-0 max-w-full"
          >
            <input
              value={claveNueva}
              onChange={(e) => setClaveNueva(e.target.value)}
              placeholder={`Clave nueva (mínimo ${CLAVE_MINIMA})`}
              autoFocus
              autoComplete="new-password"
              className={`${CAMPO} font-datos w-52 max-w-full`}
            />
            {faltan > 0 && <span className="text-tenue text-xs">{faltan === 1 ? 'falta 1 carácter' : `faltan ${faltan} caracteres`}</span>}
            <button type="submit" disabled={faltan > 0 || editar.isPending} className={BOTON_MINI}>
              {editar.isPending ? 'Aplicando…' : 'Aplicar'}
            </button>
            <button type="button" onClick={() => setClaveNueva(null)} className={BOTON_MINI}>
              Cancelar
            </button>
          </form>
        )}
        {aviso && <span className={`text-xs ${aviso.ok ? 'text-ok' : 'text-prio1'}`}>{aviso.texto}</span>}
        {!esUsuarioActual && (
          <>
            {usuario.rol !== 'cliente' && (
              <select
                value={usuario.rol}
                onChange={(e) => editar.mutate({ rol: e.target.value as 'admin' | 'supervisor' | 'operador' })}
                className={`${CAMPO} text-xs`}
                title="Rol"
              >
                <option value="operador">Operador</option>
                <option value="supervisor">Supervisor</option>
                <option value="admin">Administrador</option>
              </select>
            )}
            <button onClick={() => editar.mutate({ activo: !usuario.activo })} className={usuario.activo ? BOTON_MINI_ROJO : BOTON_MINI}>
              {usuario.activo ? 'Desactivar' : 'Reactivar'}
            </button>
          </>
        )}
      </span>
    </li>
  );
}
