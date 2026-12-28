/* Existing P5 optional notification logic, now shared by the web and native panels. */
(function(){'use strict';
function create({isActive,toast}){
const alertKey='mrg_p5_alertas_v1';let alertOn=false,lastPink=null,lastPub=-Infinity,alertAudio=null,toastTimer=null;
try{alertOn=localStorage.getItem(alertKey)==='1'}catch{}
function alertUI(b){if(b){b.classList.toggle('on',alertOn);window.MRG_FREE_BELL.paint(b,alertOn)}}
function alertToast(text){const e=toast();e.textContent=text;e.hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>{e.hidden=true},6000)}
function triplo(){try{const C=window.AudioContext||window.webkitAudioContext;if(!C)return;const a=alertAudio||new C();alertAudio=a;if(a.state==='suspended')void a.resume().catch(()=>{});const ini=a.currentTime+.03;for(let n=0;n<3;n++){const o=a.createOscillator(),v=a.createGain(),t=ini+n*.23;o.type='sine';o.frequency.setValueAtTime(650,t);o.frequency.exponentialRampToValueAtTime(400,t+.15);v.gain.setValueAtTime(.0001,t);v.gain.exponentialRampToValueAtTime(.17,t+.03);v.gain.exponentialRampToValueAtTime(.0001,t+.18);o.connect(v);v.connect(a.destination);o.start(t);o.stop(t+.19)}}catch{}}
async function alertToggle(){if(!isActive())return;alertOn=!alertOn;try{localStorage.setItem(alertKey,alertOn?'1':'0')}catch{}if(!alertOn)return;
 let permissionPromise=null;try{if('Notification'in window&&Notification.permission==='default')permissionPromise=Notification.requestPermission()}catch{}
 try{const C=window.AudioContext||window.webkitAudioContext;if(C){alertAudio=alertAudio||new C();await alertAudio.resume()}}catch{}
 try{if(permissionPromise)await permissionPromise}catch{}
 if(!isActive()||!alertOn)return;
 const granted='Notification'in window&&Notification.permission==='granted';alertToast(granted?'Notificações da P5 ativadas.':'Avisos na página ativados. A permissão de notificações do aparelho não está disponível ou autorizada.')}
async function deviceNotify(msg){if(!isActive()||!alertOn||!('Notification'in window)||Notification.permission!=='granted')return;try{const reg=await navigator.serviceWorker?.getRegistration();if(reg?.active&&typeof reg.showNotification==='function'){await reg.showNotification('MRG P5 · Atualização do painel',{body:msg,tag:'mrg-p5-painel'});return}}catch{}try{new Notification('MRG P5 · Atualização do painel',{body:msg,tag:'mrg-p5-painel'})}catch{}}
function alertCheck(s){
 const type=String(s?.tipo_publicado||'').trim().toUpperCase();
 const raw=String(s?.gerado_em||s?.atualizado_em||'');const stamp=Date.parse(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?$/.test(raw)?raw+'-03:00':raw);
 let confidence=Number(String(s?.confianca_publicada??'').replace('%','').replace(',','.'));
 if(!type||!Number.isFinite(stamp)||!Number.isFinite(confidence)||stamp<=lastPub)return;
 if(confidence>0&&confidence<=1)confidence*=100;
 const qualified=type.includes('ROSA')&&confidence>48;const prev=lastPink;lastPink=qualified;lastPub=stamp;
 if(prev!==false||!qualified||!alertOn||!isActive()||Date.now()-stamp>300000||stamp>Date.now()+60000)return;
 const msg='Norte do Analista · atualização de classificação rosa. Classificação experimental, sem garantia de resultado.';
 alertToast(msg);triplo();try{navigator.vibrate?.([100,80,100,80,100])}catch{}void deviceNotify(msg);
}

return {paint:alertUI,async toggle(button){await alertToggle();alertUI(button)},check:alertCheck,reset(){lastPink=null;lastPub=-Infinity;clearTimeout(toastTimer);const e=toast();if(e)e.hidden=true},get on(){return alertOn}};
}
window.MRG_P5_ALERTA={create};
})();
