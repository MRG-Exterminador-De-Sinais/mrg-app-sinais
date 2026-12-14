'use strict';

const { ipcRenderer } = require('electron');

// O jogo é remoto; esta ponte minúscula só recebe o clique dos dois botões
// injetados localmente pelo Electron. Não expõe Node nem dados do aplicativo.
document.addEventListener('click', (event) => {
  const button = event.target && event.target.closest
    ? event.target.closest('[data-mrg-aviator-zoom]')
    : null;
  if (!button) return;
  event.preventDefault();
  event.stopPropagation();
  ipcRenderer.send('mrg:aviator-zoom', {
    delta: button.dataset.mrgAviatorZoom === 'plus' ? 0.05 : -0.05
  });
}, true);
