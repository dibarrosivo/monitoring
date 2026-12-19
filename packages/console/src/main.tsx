import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { esIOS } from './api.js';
import { App } from './App.js';
import './index.css';
import { aplicarTema, temaGuardado } from './tema.js';

// El tema se aplica antes de pintar nada, para no parpadear en el arranque
aplicarTema(temaGuardado());

// iOS acerca la página al tocar un campo con letra menor de 16 px, y no la devuelve
if (esIOS()) document.querySelector('meta[name="viewport"]')?.setAttribute('content', 'width=device-width, initial-scale=1, maximum-scale=1');

const clienteConsultas = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: 5_000,
      refetchOnWindowFocus: true,
    },
  },
});

createRoot(document.getElementById('raiz')!).render(
  <StrictMode>
    <QueryClientProvider client={clienteConsultas}>
      <App />
    </QueryClientProvider>
  </StrictMode>,
);
