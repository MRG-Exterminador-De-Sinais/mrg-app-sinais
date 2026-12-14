'use strict';

const { contextBridge, ipcRenderer } = require('electron');

let activeSlot = null;
let observer = null;
let resizeHookInstalled = false;
let scrollTrackingInstalled = false;
let scrollTrackingFrame = null;
let lastSlotPayloadKey = '';
let ultimaBuscaFaixaLegada = 0;
const FRAME_WIDTH = 670;
const FRAME_HEIGHT = 500;

function applyP2Geometry(element) {
  const layout = document.querySelector('.p2-layout');
  const width = FRAME_WIDTH;
  const height = FRAME_HEIGHT;
  element.style.setProperty('box-sizing', 'border-box', 'important');
  element.style.setProperty('width', `${width}px`, 'important');
  element.style.setProperty('min-width', `${width}px`, 'important');
  element.style.setProperty('max-width', `${width}px`, 'important');
  element.style.setProperty('height', `${height}px`, 'important');
  element.style.setProperty('min-height', `${height}px`, 'important');
  element.style.setProperty('max-height', `${height}px`, 'important');
  if (layout) {
    layout.style.setProperty('grid-template-columns', `280px ${width}px minmax(300px, 1fr)`, 'important');
    layout.style.setProperty('gap', '9px', 'important');
  }
}

function corDaMoldura() {
  const estilo = getComputedStyle(document.documentElement);
  const p3 = estilo.getPropertyValue('--mrg-analista-cor').trim();
  const p2 = estilo.getPropertyValue('--p2pred').trim();
  return (activeSlot?.page === 'P3' ? (p3 || p2) : (p2 || p3)) || '#38bdf8';
}

function ocultarFaixaLegada() {
  if (document.documentElement.dataset.mrgFaixaLegadaOculta === '1') return;
  const agora = Date.now();
  if (agora - ultimaBuscaFaixaLegada < 1000) return;
  ultimaBuscaFaixaLegada = agora;
  const alvo = Array.from(document.querySelectorAll('body *')).find((node) => {
    const texto = (node.textContent || '').replace(/\s+/g, ' ').trim().toUpperCase();
    const rect = node.getBoundingClientRect();
    return texto.includes('MRG EXTERMINADOR DE SINAIS') && texto.includes('AVIATOR 1WIN') && texto.includes('DEPOSITAR') && rect.height > 20 && rect.height < 160;
  });
  if (alvo) {
    alvo.style.setProperty('display', 'none', 'important');
    document.documentElement.dataset.mrgFaixaLegadaOculta = '1';
  }
}

function prepararP3SemMolduraDuplicada(element) {
  if (activeSlot?.page !== 'P3') return;
  const core = element.querySelector('#mrgAviatorCore');
  // O casco interno era de um WebView antigo. No PC o Aviator é BrowserView;
  // mantê-lo visível cria a segunda moldura, sobretudo na borda inferior.
  if (core && core !== element) core.style.setProperty('display', 'none', 'important');
}

function publishSlot() {
  if (!activeSlot) return;
  const element = document.getElementById(activeSlot.slotId);
  if (!element) {
    ipcRenderer.send('mrg:aviator-slot', { visible: false });
    return;
  }
  const rect = element.getBoundingClientRect();
  ocultarFaixaLegada();
  const visible = rect.width > 40 && rect.height > 40 && document.visibilityState === 'visible';
  // Esta moldura existe somente no aplicativo. Ela e preparada uma vez, sem
  // redesenhar o DOM a cada quadro de rolagem.
  if (element.dataset.mrgV2Frame !== '1') {
    element.dataset.mrgV2Frame = '1';
    element.classList.add('mrg-v2-aviator-frame');
    element.style.setProperty('background', 'var(--mrg-v10-frame-color,#38bdf8)', 'important');
    element.style.setProperty('padding', '12px', 'important');
    element.style.setProperty('border', '0', 'important');
    element.style.setProperty('border-radius', '16px', 'important');
    element.style.setProperty('box-shadow', '0 0 16px var(--mrg-v10-frame-color,#38bdf8)', 'important');
    const styleId = 'mrg-v2-native-frame-style';
    if (!document.getElementById(styleId)) {
      const style = document.createElement('style');
      style.id = styleId;
      style.textContent = '.mrg-v2-aviator-frame::before{display:none!important;background:transparent!important}';
      document.head.appendChild(style);
    }
  }
  element.style.setProperty('--mrg-v10-frame-color', corDaMoldura(), 'important');
  const payload = {
    visible,
    page: activeSlot.page,
    slotId: activeSlot.slotId,
    // BrowserView fica alguns pixels dentro do slot. Assim a moldura da página
    // continua na frente/ao redor do jogo, sem ser coberta pelo conteúdo nativo.
    // O jogo fica inteiramente dentro da moldura. A faixa colorida substitui
    // o espaço preto que antes aparecia entre a página e o BrowserView.
    frameInset: 12,
    bounds: { x: Math.round(rect.left), y: Math.round(rect.top), width: Math.round(rect.width), height: Math.round(rect.height) }
  };
  const key = `${payload.visible}:${payload.bounds.x}:${payload.bounds.y}:${payload.bounds.width}:${payload.bounds.height}`;
  if (key === lastSlotPayloadKey) return;
  lastSlotPayloadKey = key;
  ipcRenderer.send('mrg:aviator-slot', payload);
}

function instalarRastreamentoDeRolagem() {
  if (scrollTrackingInstalled) return;
  scrollTrackingInstalled = true;

  // Scroll dentro de .app não dispara resize. BrowserView é uma camada nativa
  // fora do HTML, portanto precisa receber as novas coordenadas do slot a cada
  // quadro enquanto a página se move. Assim ele sobe e desaparece junto com o
  // restante da P2/P3, sem cobrir o histórico abaixo.
  let ultimoEnvio = 0;
  const acompanhar = (agora) => {
    if (agora - ultimoEnvio >= 24) {
      ultimoEnvio = agora;
      publishSlot();
    }
    scrollTrackingFrame = requestAnimationFrame(acompanhar);
  };
  scrollTrackingFrame = requestAnimationFrame(acompanhar);
  window.addEventListener('scroll', publishSlot, { passive: true, capture: true });
  document.addEventListener('scroll', publishSlot, { passive: true, capture: true });
  window.addEventListener('pagehide', () => {
    if (scrollTrackingFrame) cancelAnimationFrame(scrollTrackingFrame);
    scrollTrackingFrame = null;
  }, { once: true });
}

function mountAviator(options) {
  if (!options || !options.slotId) return;
  activeSlot = { page: String(options.page || ''), slotId: String(options.slotId), source: String(options.source || '1WIN') };
  if (observer) observer.disconnect();
  observer = new ResizeObserver(publishSlot);
  const start = () => {
    const el = document.getElementById(activeSlot.slotId);
    if (el) {
      applyP2Geometry(el);
      prepararP3SemMolduraDuplicada(el);
      observer.observe(el);
    }
    publishSlot();
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start, { once: true }); else start();
  if (!resizeHookInstalled) {
    resizeHookInstalled = true;
    window.addEventListener('resize', publishSlot, { passive: true });
    window.addEventListener('scroll', publishSlot, { passive: true, capture: true });
    document.addEventListener('visibilitychange', publishSlot);
  }
  instalarRastreamentoDeRolagem();
}

contextBridge.exposeInMainWorld('MRG_APP_SHELL', {
  isNative: true,
  isApp: true,
  platform: 'PC',
  contractVersion: 5,
  supportsApostaBoom: true,
  abrirPagina: (page) => ipcRenderer.send('mrg:open-page', Number(page)),
  mountAviator
});

window.addEventListener('beforeunload', () => ipcRenderer.send('mrg:aviator-slot', { visible: false }));
