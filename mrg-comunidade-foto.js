/* Visualizador local de fotos da Comunidade. Não faz consultas nem altera mensagens. */
(() => {
 'use strict';
 const dialog=document.createElement('dialog');
 dialog.id='mrgFotoMensagem';
 dialog.setAttribute('aria-label','Foto da mensagem em tela cheia');
 const style=document.createElement('style');
 style.textContent=`
 #mrgFotoMensagem{position:fixed;inset:0;margin:0;padding:0!important;border:0!important;border-radius:0!important;width:100vw!important;height:100vh!important;height:100dvh!important;max-width:none!important;max-height:none!important;background:#07090c;color:white;overflow:hidden;overscroll-behavior:contain}
 #mrgFotoMensagem::backdrop{background:#07090c}
 #mrgFotoMensagem .mrgFotoStage{position:absolute;inset:0;display:grid;grid-template: minmax(0,1fr) / minmax(0,1fr);place-items:center;overflow:hidden;touch-action:none;cursor:zoom-out;user-select:none;-webkit-user-select:none}
 #mrgFotoMensagem img{display:block;max-width:100%;max-height:100%;width:auto;height:auto;object-fit:contain;pointer-events:none;transform-origin:center;grid-area:1/1}
 #mrgFotoMensagem .mrgFotoClose{position:absolute;z-index:1;top:calc(8px + env(safe-area-inset-top,0px));right:calc(8px + env(safe-area-inset-right,0px));width:44px;height:44px;padding:0;border:1px solid #ffffff66;background:#1a1e24d9;color:#fff;border-radius:50%;font-size:29px;line-height:1}
 img.mrgFotoAbrir{cursor:zoom-in}
 img.mrgFotoAbrir:focus-visible{outline:3px solid #31a96b;outline-offset:2px}
 `;
 document.head.append(style);
 const stage=document.createElement('div'),photo=document.createElement('img'),closeButton=document.createElement('button');
 stage.className='mrgFotoStage';photo.alt='Foto ampliada';photo.draggable=false;
 closeButton.type='button';closeButton.className='mrgFotoClose';closeButton.textContent='×';closeButton.setAttribute('aria-label','Fechar foto');
 stage.append(photo);dialog.append(stage,closeButton);document.body.append(dialog);
 let source=null,scale=1,x=0,y=0,gesture=null,tap=null,dragged=false,tapReady=false;
 const points=new Map();
 const draw=()=>{
  const mx=Math.max(0,(photo.offsetWidth*scale-stage.clientWidth)/2),my=Math.max(0,(photo.offsetHeight*scale-stage.clientHeight)/2);
  x=Math.max(-mx,Math.min(mx,x));y=Math.max(-my,Math.min(my,y));
  photo.style.transform='translate('+x+'px,'+y+'px) scale('+scale+')';
 };
 function zoom(next,cx,cy,dx=0,dy=0){
  next=Math.max(1,Math.min(5,next));
  const r=stage.getBoundingClientRect(),px=cx-r.left-r.width/2,py=cy-r.top-r.height/2,ratio=next/scale;
  x=px-(px-x)*ratio+dx;y=py-(py-y)*ratio+dy;scale=next;draw();
 }
 function close(){if(dialog.open)dialog.close();}
 function reset(){source=null;points.clear();gesture=tap=null;dragged=tapReady=false;scale=1;x=y=0;photo.removeAttribute('src');draw();}
 dialog.addEventListener('close',()=>{if(dialog.open)return;reset();});
 closeButton.addEventListener('click',close);
 photo.addEventListener('load',draw);
 window.addEventListener('resize',()=>{if(dialog.open)draw()});
 const pair=()=>{
  const [a,b]=[...points.values()];
  return {cx:(a.x+b.x)/2,cy:(a.y+b.y)/2,d:Math.max(1,Math.hypot(a.x-b.x,a.y-b.y))};
 };
 stage.addEventListener('pointerdown',e=>{
  if(e.button!==0)return;
  tapReady=false;e.preventDefault();stage.setPointerCapture(e.pointerId);
  points.set(e.pointerId,{x:e.clientX,y:e.clientY});
  if(points.size===1){tap={x:e.clientX,y:e.clientY,t:performance.now()};dragged=false;}
  else {dragged=true;gesture=pair();}
 });
 stage.addEventListener('pointermove',e=>{
  const old=points.get(e.pointerId);if(!old)return;
  points.set(e.pointerId,{x:e.clientX,y:e.clientY});
  if(points.size>=2){
   const p=pair();if(gesture)zoom(scale*p.d/gesture.d,gesture.cx,gesture.cy,p.cx-gesture.cx,p.cy-gesture.cy);gesture=p;dragged=true;
  }else{
   if(tap&&Math.hypot(e.clientX-tap.x,e.clientY-tap.y)>8)dragged=true;
   if(dragged&&scale>1){x+=e.clientX-old.x;y+=e.clientY-old.y;draw();}
  }
 });
 function finish(e){
  if(!points.has(e.pointerId))return;
  points.delete(e.pointerId);
  if(e.type==='pointercancel'||points.size||e.type==='pointerup'&&tap&&Math.hypot(e.clientX-tap.x,e.clientY-tap.y)>8)dragged=true;
  if(!points.size){
   tapReady=e.type==='pointerup'&&!dragged&&tap&&performance.now()-tap.t<500;
   gesture=tap=null;dragged=false;
  }else gesture=points.size>=2?pair():null;
 }
 stage.addEventListener('pointerup',finish);stage.addEventListener('pointercancel',finish);
 stage.addEventListener('click',e=>{e.preventDefault();e.stopPropagation();if(tapReady){tapReady=false;close();}});
 stage.addEventListener('wheel',e=>{e.preventDefault();zoom(scale*Math.exp(-e.deltaY*.002),e.clientX,e.clientY)},{passive:false});
 dialog.addEventListener('keydown',e=>{
  if(e.key==='+'||e.key==='='||e.key==='-'||e.key==='0'){
   e.preventDefault();const r=stage.getBoundingClientRect();zoom(e.key==='0'?1:scale*(e.key==='-'?1/1.4:1.4),r.left+r.width/2,r.top+r.height/2);
  }
 });
 function open(img){
  if(!img?.isConnected||!img.src||!img.complete||!img.naturalWidth)return;
  if(dialog.open||document.querySelector('dialog[open]'))return;source=img;scale=1;x=y=0;photo.src=img.currentSrc||img.src;draw();
  dialog.showModal();closeButton.focus({preventScroll:true});
 }
 function bind(img,beforeOpen){
  img.classList.add('mrgFotoAbrir');img.tabIndex=0;
  img.setAttribute('role','button');img.setAttribute('aria-label','Abrir foto em tela cheia');
  const activate=e=>{e.stopPropagation();e.preventDefault();beforeOpen?.();open(img);};
  img.addEventListener('click',activate);
  img.addEventListener('keydown',e=>{if(e.key==='Enter'||e.key===' ')activate(e)});
 }
 new MutationObserver(()=>{if(dialog.open&&source&&!source.isConnected)close()}).observe(document.body,{childList:true,subtree:true});
 window.mrgFotoMensagem={bind,open,close};
})();
