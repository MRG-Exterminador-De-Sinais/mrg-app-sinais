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
  if (!aviatorView) return;
  // Zoom nativo do Chromium: preserva o fluxo real do Aviator. A tentativa de
  // escala CSS foi removida porque deformava a página interna do jogo.
  try { aviatorView.webContents.setZoomFactor(aviatorZoom); } catch (_) {}
  try { aviatorView.webContents.setZoomLevel(Math.log(aviatorZoom) / Math.log(1.2)); } catch (_) {}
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
  })()`).catch(() => {});
}

function alterarZoomAviator(request) {
  const delta = Number(request?.delta);
  const proximo = aviatorZoom + (Number.isFinite(delta) ? delta : 0);
  aviatorZoom = Math.max(MIN_AVIATOR_ZOOM, Math.min(MAX_AVIATOR_ZOOM, Math.round(proximo * 100) / 100));
  forceAviatorZoom();
  atualizarControleZoomNativo();
}

function setAviatorBounds(payload) {
  const view = activeAviatorView();
  if (!win || !view || !payload || !payload.visible || ![2, 3, 4].includes(currentPage)) return hideAviator();
  const bounds = payload.bounds || {};
  const x = Number(bounds.x) || 0;
  const y = Number(bounds.y) || 0;
  const width = Math.max(1, Number(bounds.width) || 0);
  const height = Math.max(1, Number(bounds.height) || 0);
  const inset = Math.max(0, Math.min(18, Number(payload.frameInset) || 0));
  const content = win.getContentBounds();
  // O BrowserView não possui overflow próprio. Por isso o recorte precisa ser
  // calculado aqui: ao rolar a página, a parte do jogo acima/abaixo da janela
  // é reduzida e desaparece junto com a página, sem ficar presa em y=0.
  const left = Math.max(0, x + inset);
  const top = Math.max(0, y + inset);
  const right = Math.min(content.width, x + width - inset);
  const bottom = Math.min(content.height, y + height - inset);
  if (right - left < 1 || bottom - top < 1 || width < 80 || height < 80) return hideAviator();
  const nextBounds = {
    x: Math.round(left),
    y: Math.round(top),
    width: Math.max(1, Math.round(right - left)),
    height: Math.max(1, Math.round(bottom - top))
  };
  const key = `${nextBounds.x}:${nextBounds.y}:${nextBounds.width}:${nextBounds.height}`;
  if (lastAviatorBounds === key) return;
  for (const candidate of [aviatorView, apostaBoomView]) {
    if (candidate && candidate !== view) candidate.setBounds({ x: 0, y: 0, width: 0, height: 0 });
  }
  view.setBounds(nextBounds);
  lastAviatorBounds = key;
}

function openPage(page) {
  const number = Number(page);
  if (!PAGE_URLS[number] || !win) return;
  currentPage = number;
  hideAviator();
  win.loadURL(PAGE_URLS[number], { extraHeaders: 'Cache-Control: no-cache\r\n' }).catch((error) => console.error('[MRG V2] Falha ao abrir painel:', error.message));
}

function createWindow() {
  win = new BrowserWindow({
    width: 1410, height: 940, minWidth: 980, minHeight: 650,
    backgroundColor: '#030709', title: 'MRG Exterminador de Sinais', icon: path.join(__dirname, 'soldado_mrg.ico'),
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, sandbox: false, nodeIntegration: false, webSecurity: true, spellcheck: false }
  });
  win.removeMenu();

  aviatorView = new BrowserView({ webPreferences: { partition: 'persist:mrg-aviator-1win-v2', preload: path.join(__dirname, 'aviator-preload.js'), contextIsolation: true, sandbox: true, nodeIntegration: false, webSecurity: true } });
  apostaBoomView = new BrowserView({ webPreferences: { partition: 'persist:mrg-aviator-apostaboom-v1', preload: path.join(__dirname, 'aviator-preload.js'), contextIsolation: true, sandbox: true, nodeIntegration: false, webSecurity: true } });
  win.addBrowserView(aviatorView);
  win.addBrowserView(apostaBoomView);
  hideAviator();
  aviatorView.webContents.setWindowOpenHandler(({ url }) => {
    if (isAllowedAviatorUrl(url)) return { action: 'allow' };
    shell.openExternal(url).catch(() => {});
    return { action: 'deny' };
  });
  aviatorView.webContents.on('will-navigate', (event, url) => { if (!isAllowedAviatorUrl(url)) event.preventDefault(); });
  aviatorView.webContents.on('dom-ready', () => { forceAviatorZoom(); atualizarControleZoomNativo(); });
  aviatorView.webContents.on('did-finish-load', () => {
    forceAviatorZoom();
    setTimeout(forceAviatorZoom, 400);
    setTimeout(forceAviatorZoom, 1500);
    setTimeout(forceAviatorZoom, 3500);
    setTimeout(atualizarControleZoomNativo, 500);
    setTimeout(atualizarControleZoomNativo, 1600);
  });
  aviatorView.webContents.loadURL(AVIATOR_URL).catch((error) => console.error('[MRG V2] Falha no Aviator:', error.message));
  apostaBoomView.webContents.setWindowOpenHandler(({ url }) => {
    if (isAllowedApostaBoomUrl(url)) return { action: 'allow' };
    shell.openExternal(url).catch(() => {});
    return { action: 'deny' };
  });
  apostaBoomView.webContents.on('will-navigate', (event, url) => { if (!isAllowedApostaBoomUrl(url)) event.preventDefault(); });
  apostaBoomView.webContents.loadURL(APOSTABOOM_AVIATOR_URL).catch((error) => console.error('[MRG P4] Falha no Aviator ApostaBoom:', error.message));

  win.webContents.setWindowOpenHandler(({ url }) => {
    try { if (new URL(url).origin !== OFFICIAL_ORIGIN) shell.openExternal(url).catch(() => {}); } catch (_) {}
    return { action: 'deny' };
  });
  win.webContents.on('will-navigate', (event, url) => { try { if (new URL(url).origin !== OFFICIAL_ORIGIN) event.preventDefault(); } catch (_) { event.preventDefault(); } });
  win.on('resize', () => hideAviator());
  win.on('closed', () => { win = null; aviatorView = null; apostaBoomView = null; });
  openPage(1);
}

ipcMain.on('mrg:open-page', (_event, page) => openPage(page));
ipcMain.on('mrg:aviator-slot', (_event, payload) => setAviatorBounds(payload));
ipcMain.on('mrg:aviator-zoom', (_event, request) => alterarZoomAviator(request));

app.setName('MRG Exterminador de Sinais');
// Usa o perfil padrao do aplicativo oficial.
if (!app.requestSingleInstanceLock()) app.quit();
app.whenReady().then(createWindow);
app.on('second-instance', () => { if (win && !win.isDestroyed()) { win.show(); win.focus(); } });
app.on('window-all-closed', () => app.quit());
