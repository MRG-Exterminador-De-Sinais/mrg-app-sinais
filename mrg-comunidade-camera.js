/* Câmera do chat MRG. A galeria é sempre escolhida pelo seletor nativo. */
(() => {
 'use strict';
 const dlg=document.createElement('dialog');dlg.id='mrgCameraChat';dlg.setAttribute('aria-label','Câmera e galeria');
 dlg.innerHTML='<video autoplay muted playsinline></video><button type="button" class="camClose" aria-label="Fechar câmera">×</button><p class="camStatus" role="status">Abrindo câmera…</p><div class="camBottom"><button type="button" class="camRecent" aria-label="Abrir fotos ou vídeos recentes da galeria"><span><svg aria-hidden="true" viewBox="0 0 24 24" width="26" height="26" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="3"/><circle cx="9" cy="8" r="1.5"/><path d="m4 17 5-5 3 3 3-4 6 6"/></svg></span><strong>Fotos recentes</strong><span class="camArrow" aria-hidden="true">⌃</span></button><div class="camControls"><button type="button" class="camGallery" aria-label="Abrir galeria"><svg aria-hidden="true" viewBox="0 0 24 24" width="26" height="26" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="3"/><circle cx="9" cy="8" r="1.5"/><path d="m4 17 5-5 3 3 3-4 6 6"/></svg></button><button type="button" class="camShutter" aria-label="Tirar foto"></button><button type="button" class="camFlip" aria-label="Alternar câmera">↻</button></div><div class="camModes"><button type="button" data-mode="video" aria-pressed="false">VÍDEO</button><button type="button" data-mode="photo" aria-pressed="true">FOTO</button></div></div>';
 const css=document.createElement('style');css.textContent=`
 #mrgCameraChat{position:fixed;inset:0;margin:0;padding:0!important;border:0!important;border-radius:0!important;width:100vw!important;height:100vh!important;height:100dvh!important;max-width:none!important;max-height:none!important;background:#090909;color:white;overflow:hidden}
 #mrgCameraChat::backdrop{background:#090909}
 #mrgCameraChat video{position:absolute;inset:0;width:100%;height:100%;object-fit:contain;pointer-events:none;background:#111}
 #mrgCameraChat button{color:white;border:0;touch-action:manipulation}
 #mrgCameraChat .camClose{position:absolute;top:calc(12px + env(safe-area-inset-top,0px));left:12px;width:46px;height:46px;background:#222b;border-radius:50%;padding:0;font-size:32px}
 #mrgCameraChat .camStatus{position:absolute;top:calc(65px + env(safe-area-inset-top,0px));left:12px;right:12px;margin:0;color:#fff;font-size:14px;text-align:center;text-shadow:0 1px 3px #000;pointer-events:none}
 #mrgCameraChat .camBottom{position:absolute;left:0;right:0;bottom:0;background:linear-gradient(transparent,#080808e8 25%,#080808);padding-bottom:calc(11px + env(safe-area-inset-bottom,0px));display:grid;gap:10px}
 #mrgCameraChat .camRecent{width:100%;display:flex;align-items:center;justify-content:center;gap:12px;min-height:48px;background:#212121b8;border-radius:0;font-size:15px;padding:8px 18px}
 #mrgCameraChat .camRecent span:first-child{font-size:25px}#mrgCameraChat .camArrow{font-size:32px;line-height:1}
 #mrgCameraChat .camControls{display:grid;grid-template-columns:1fr 92px 1fr;justify-items:center;align-items:center;gap:8px;padding:3px max(12px,env(safe-area-inset-left,0px))}
 #mrgCameraChat .camGallery,#mrgCameraChat .camFlip{width:52px;height:52px;border-radius:50%;padding:0;background:#373737b8;font-size:27px;display:grid;place-items:center}
 #mrgCameraChat .camShutter{background:#fff;width:76px;height:76px;border:4px solid #ddd;border-radius:50%;padding:0;box-shadow:inset 0 0 0 3px #222}
 #mrgCameraChat[data-mode=video] .camShutter{background:#e64645}
 #mrgCameraChat .camModes{display:flex;justify-content:center;gap:22px}
 #mrgCameraChat .camModes button{background:transparent;font-size:15px;padding:8px 14px;font-weight:700;outline:none}
 #mrgCameraChat .camModes button[aria-pressed=true]{color:#ffcf72}
 #directCompose .camDirectBtn{background:#25465e;color:#fff;margin:0;border-radius:50%;font-size:19px}
 `;
 document.head.append(css);document.body.append(dlg);
 const video=dlg.querySelector('video'),status=dlg.querySelector('.camStatus'),recent=dlg.querySelector('.camRecent'),shutter=dlg.querySelector('.camShutter'),flip=dlg.querySelector('.camFlip');
 const gallery=document.createElement('input'),nativePhoto=document.createElement('input'),nativeVideo=document.createElement('input');
 for(const el of [gallery,nativePhoto,nativeVideo]){el.type='file';el.hidden=true;document.body.append(el);}
 nativePhoto.accept='image/*';nativePhoto.setAttribute('capture','environment');
 nativeVideo.accept='video/*';nativeVideo.setAttribute('capture','environment');
 let context=null,pending=null,stream=null,serial=0,facing='environment',mode='photo';
 function stop(){serial++;if(stream)stream.getTracks().forEach(t=>t.stop());stream=null;video.srcObject=null;}
 function close(){stop();context=null;if(dlg.open)dlg.close();}
 function modeTo(value){
  mode=value;dlg.dataset.mode=value;
  for(const b of dlg.querySelectorAll('[data-mode]'))b.setAttribute('aria-pressed',String(b.dataset.mode===value));
  recent.querySelector('strong').textContent=value==='photo'?'Fotos recentes':'Vídeos recentes';
  shutter.setAttribute('aria-label',value==='photo'?'Tirar foto':'Gravar vídeo');
  if(value==='video')status.textContent='Toque no botão vermelho para gravar com a câmera do aparelho.';
  else status.textContent=video.readyState>=2?'':'Câmera do aparelho disponível no botão branco.';
 }
 async function start(){
  stop();const id=serial,requestedFacing=facing;
  status.textContent='Abrindo câmera…';
  if(!navigator.mediaDevices?.getUserMedia){status.textContent='Use o botão branco para abrir a câmera do aparelho.';return;}
  try{
   const s=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:requestedFacing},width:{ideal:1280},height:{ideal:720}},audio:false});
   if(id!==serial||!dlg.open){s.getTracks().forEach(t=>t.stop());return;}
   stream=s;video.srcObject=s;video.muted=true;
   await video.play().catch(()=>{});
   if(id===serial&&dlg.open)status.textContent=mode==='video'?'Toque no botão vermelho para gravar com a câmera do aparelho.':'';
  }catch{
   if(id===serial&&dlg.open)status.textContent='Câmera não disponível aqui. Você ainda pode usar a câmera ou galeria do aparelho.';
  }
 }
 function open(callback){
  if(typeof callback!=='function'||document.querySelector('dialog[open]'))return;
  context=callback;pending=null;facing='environment';modeTo('photo');shutter.disabled=false;dlg.showModal();start();
 }
 function pick(input,type){
  if(!context)return;
  pending={callback:context,type,input};input.value='';
  close();input.click();
 }
 function pickGallery(){
  gallery.accept=mode==='photo'?'image/*,.heic,.heif':'video/*,.mov,.m4v';
  pick(gallery,mode==='photo'?'image':'video');
 }
 for(const input of [gallery,nativePhoto,nativeVideo]){
  input.addEventListener('change',()=>{
   const f=input.files[0],job=pending;input.value='';
   if(!job||job.input!==input)return;pending=null;if(f)job.callback(f,job.type);
  });
  input.addEventListener('cancel',()=>{if(pending?.input===input)pending=null;});
 }
 dlg.querySelector('.camClose').onclick=close;
 dlg.addEventListener('cancel',e=>{e.preventDefault();close()});
 dlg.addEventListener('close',()=>{if(!dlg.open&&context){stop();context=null;}});
 dlg.querySelector('.camGallery').onclick=pickGallery;recent.onclick=pickGallery;
 flip.onclick=()=>{facing=facing==='environment'?'user':'environment';start()};
 for(const b of dlg.querySelectorAll('[data-mode]'))b.onclick=()=>modeTo(b.dataset.mode);
 shutter.onclick=()=>{
  if(!context)return;
  if(mode==='video'){nativeVideo.setAttribute('capture',facing);pick(nativeVideo,'video');return;}
  if(!stream||video.readyState<2||!video.videoWidth){nativePhoto.setAttribute('capture',facing);pick(nativePhoto,'image');return;}
  const callback=context,id=serial;shutter.disabled=true;
  try{
   const max=1600,w=video.videoWidth,h=video.videoHeight,k=Math.min(1,max/Math.max(w,h));
   const c=document.createElement('canvas');c.width=Math.max(1,Math.round(w*k));c.height=Math.max(1,Math.round(h*k));
   c.getContext('2d').drawImage(video,0,0,c.width,c.height);
   c.toBlob(blob=>{
    shutter.disabled=false;if(id!==serial||context!==callback||!dlg.open)return;
    if(!blob){status.textContent='Não foi possível tirar a foto. Use a galeria.';return;}
    close();callback(new File([blob],'foto-mrg.jpg',{type:'image/jpeg'}),'image');
   },'image/jpeg',.82);
  }catch{shutter.disabled=false;status.textContent='Não foi possível capturar. Use a galeria.'}
 };
 document.addEventListener('visibilitychange',()=>{if(document.hidden&&dlg.open)close();});
 window.addEventListener('pagehide',close);
 window.mrgCameraChat={open,close};
})();
