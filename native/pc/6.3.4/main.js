'use strict';

const { app, BrowserWindow, BrowserView, ipcMain, shell } = require('electron');
const path = require('path');

// A lista online e a P3 oficial sao a unica fonte dos paineis.
// Este aplicativo conserva somente UM navegador nativo do Aviator.
const OFFICIAL_ORIGIN = 'https://mrg-app-sinais.vercel.app';
const AVIATOR_URL = 'https://1wxbwl.com/casino/play/v_spribe:aviator';
const APOSTABOOM_AVIATOR_URL = 'https://apostaboom.bet/spribe/aviator-elite';
// Zoom inicial aprovado pelo usuário. P2 e P3 usam exatamente o mesmo valor.
const DEFAULT_AVIATOR_ZOOM = 0.65;
const MIN_AVIATOR_ZOOM = 0.55;
const MAX_AVIATOR_ZOOM = 0.90;
const PAGE_URLS = {
  1: `${OFFICIAL_ORIGIN}/p1.html`,
  2: `${OFFICIAL_ORIGIN}/p2.html`,
  3: `${OFFICIAL_ORIGIN}/`,
  4: `${OFFICIAL_ORIGIN}/p4.html`
};

let win = null;
let aviatorView = null;
let apostaBoomView = null;
let currentPage = 1;
let aviatorZoom = DEFAULT_AVIATOR_ZOOM;
let lastAviatorBounds = null;

function isAllowedAviatorUrl(value) {
  try {
    const url = new URL(value);
    return url.protocol === 'https:' && (url.hostname === '1wxbwl.com' || url.hostname === '1win.com' || url.hostname.endsWith('.1win.com'));
  } catch (_) { return false; }
}

function isAllowedApostaBoomUrl(value) {
  try {
    const url = new URL(value);
    return url.protocol === 'https:' && (url.hostname === 'apostaboom.bet' || url.hostname.endsWith('.apostaboom.bet'));
  } catch (_) { return false; }
}

function activeAviatorView() {
  return currentPage === 4 ? apostaBoomView : aviatorView;
}

function hideAviator() {
  if (lastAviatorBounds === 'hidden') return;
  for (const view of [aviatorView, apostaBoomView]) {
    if (view) view.setBounds({ x: 0, y: 0, width: 0, height: 0 });
  }
  lastAviatorBounds = 'hidden';
}

function forceAviatorZoom() {
  if (!aviatorView && !apostaBoomView) return;
  // Zoom nativo do Chromium: preserva o fluxo real do Aviator. A tentativa de
  // escala CSS foi removida porque deformava a página interna do jogo.
  for (const view of [aviatorView, apostaBoomView]) {
    if (!view) continue;
    try { view.webContents.setZoomFactor(aviatorZoom); } catch (_) {}
    try { view.webContents.setZoomLevel(Math.log(aviatorZoom) / Math.log(1.2)); } catch (_) {}
  }
}

function atualizarControleZoomNativo() {
  if (!aviatorView) return;
  const percent = Math.round(aviatorZoom * 100);
  // Este controle vive dentro da BrowserView do Aviator. Ele não pertence ao
  // HTML da P2/P3, portanto não acompanha a rolagem dos painéis.
  aviatorView.webContents.executeJavaScript(`(() => {
    let style = document.getElementById('mrg-zoom-lateral-style');
    if (!style) {
      style = document.createElement('style'); style.id = 'mrg-zoom-lateral-style';
      style.textContent = '#mrg-zoom-lateral{position:fixed!important;left:118px!important;top:4px!important;z-index:2147483647!important;display:flex!important;flex-direction:row!important;align-items:center!important;gap:5px!important;height:24px!important;padding:1px 5px!important;border:1px solid rgba(165,220,255,.55)!important;border-radius:6px!important;background:rgba(4,13,22,.72)!important;box-shadow:0 1px 6px rgba(0,0,0,.35)!important;font:700 11px Arial,sans-serif!important;color:#d9f2ff!important;letter-spacing:.25px!important;user-select:none!important}#mrg-zoom-lateral button{width:20px!important;height:20px!important;padding:0!important;border:1px solid rgba(165,220,255,.55)!important;border-radius:4px!important;background:#11273b!important;color:#fff!important;font:800 16px/16px Arial,sans-serif!important;cursor:pointer!important}#mrg-zoom-lateral .mrg-zoom-word{font-size:11px!important;line-height:12px!important;white-space:nowrap!important}#mrg-zoom-lateral .mrg-zoom-value{font-size:11px!important;color:#83eaff!important;line-height:12px!important}';
      (document.head || document.documentElement).appendChild(style);
    }
    let box = document.getElementById('mrg-zoom-lateral');
    if (!box) { box = document.createElement('div'); box.id = 'mrg-zoom-lateral'; document.body.appendChild(box); }
    box.innerHTML = '<button type="button" data-mrg-aviator-zoom="minus" aria-label="Diminuir zoom">−</button><span class="mrg-zoom-word">ZOOM</span><span class="mrg-zoom-value">${percent}%</span><button type="button" data-mrg-aviator-zoom="plus" aria-label="Aumentar zoom">+</button>';
