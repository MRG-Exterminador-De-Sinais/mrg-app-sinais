/* R22 - compact, accessible FREE notification button. No data or access changes. */
(function(){
'use strict';
const svg='<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true" focusable="false"><path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4"/><path class="mrg-free-bell-muted" d="M3 3l18 18"/></svg>';
function paint(button,on){
 if(!button)return;button.classList.add('mrg-free-bell');if(!button.querySelector('svg'))button.innerHTML=svg;
 button.setAttribute('aria-pressed',String(!!on));
 const label=on?'Desativar notificações':'Ativar notificações';button.title=label;button.setAttribute('aria-label',label);
}
if(!document.getElementById('mrg-free-bell-style')){
 const s=document.createElement('style');s.id='mrg-free-bell-style';
 s.textContent='.mrg-free-bell{width:42px!important;min-width:34px!important;max-width:42px!important;flex:0 0 42px!important;display:inline-grid!important;place-items:center!important;justify-self:center!important;padding:2px!important;box-sizing:border-box!important;color:#eee!important;opacity:.48!important;border:1px solid #707780!important;border-radius:6px!important;background:#1d2228!important}.mrg-free-bell[aria-pressed="true"]{opacity:1!important;border-color:#aab2bd!important;background:#353c45!important}.mrg-free-bell[hidden]{display:none!important}.mrg-free-bell svg{fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}.mrg-free-bell[aria-pressed="true"] .mrg-free-bell-muted{display:none}.mrg-free-bell:focus-visible{outline:2px solid #98d4ff!important}.mrg-free-actions{grid-template-columns:42px minmax(0,1fr) minmax(0,1fr)!important}.mrg-free-actions .b5-clock[hidden]{display:none!important}.mrg-free-actions:has(.b5-clock[hidden]){grid-template-columns:42px minmax(0,1fr)!important}.mrg-web-p2 .p2-alerta-area:has(.mrg-free-bell){display:flex!important;justify-content:center!important}.mrg-web-p2 #p2AlertaToggle.mrg-free-bell,.p5-main #p5AlertaToggle.mrg-free-bell{width:42px!important;max-width:42px!important;min-width:34px!important;justify-self:center!important}.mrg-web-p2 #p2AlertaToggle.mrg-free-bell:not(.on),.p5-main #p5AlertaToggle.mrg-free-bell:not(.on){opacity:.48!important}';
 document.head.append(s);
}
window.MRG_FREE_BELL={paint};
})();
