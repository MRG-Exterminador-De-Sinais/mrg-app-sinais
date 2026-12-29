"use strict";
self.addEventListener("install",event=>event.waitUntil(self.skipWaiting()));
self.addEventListener("activate",event=>event.waitUntil(self.clients.claim()));
let androidQueue=Promise.resolve();
async function notifyAndroid(total){
  const prefix="mrg-comunidade-mensagens";
  const tag=prefix+"-"+(self.crypto?.randomUUID?.()||Date.now()+"-"+Math.random());
  await self.registration.showNotification("Comunidade MRG",{
    body:total===1?"Você recebeu uma nova mensagem.":"Você tem "+total+" mensagens não lidas.",
    icon:"/comunidade-soldado-192.png",badge:"/comunidade-soldado-192.png",
    tag,renotify:true,requireInteraction:false,
    data:{route:"/comunidade.html"}
  });
  try{
    const notices=await self.registration.getNotifications();
    if(notices.some(n=>n.tag===tag)){
      for(const n of notices){
        if(n.tag!==tag&&(n.tag===prefix||n.tag?.startsWith(prefix+"-")))n.close();
      }
    }
  }catch{}
}
self.addEventListener("push",event=>{
  let total=1,entrega='';
  try{const p=event.data?.json()||{};total=Math.min(99,Math.max(1,Number(p.unread)||1));if(typeof p.entrega==='string')entrega=p.entrega;}catch{}
  event.waitUntil((async()=>{
    if(/Android/i.test(self.navigator.userAgent||"")){
      const next=androidQueue.then(()=>notifyAndroid(total));
      androidQueue=next.catch(()=>{});
      await next;
    }else{
      // Preserve iPhone's confirmed presentation.
      await self.registration.showNotification("Comunidade MRG",{body:total===1?"Você recebeu uma nova mensagem.":"Você tem "+total+" mensagens não lidas.",
        icon:"/comunidade-chat-192.png",tag:"mrg-comunidade-mensagens",renotify:true,silent:false,vibrate:[100,60,100],data:{route:"/comunidade.html"}});
    }
    if(typeof self.navigator.setAppBadge==="function"){
      try{await self.navigator.setAppBadge(total);}catch{}
    }
    // Only the device that successfully displayed the notification can acknowledge delivery.
    if(entrega&&entrega.length<=8192&&/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]{43}$/.test(entrega)){
      for(let tentativa=0;tentativa<2;tentativa++){
        const controller=new AbortController(),timer=setTimeout(()=>controller.abort(),4000);
        try{const r=await fetch("https://bflptqejltvwfjhixwpj.supabase.co/functions/v1/mrg-comunidade-push?entrega=1",{method:"POST",headers:{"Content-Type":"text/plain"},body:entrega,cache:"no-store",credentials:"omit",redirect:"error",signal:controller.signal});if(r.ok||r.status===401)break;}catch{}finally{clearTimeout(timer);}
      }
    }
  })());
});
self.addEventListener("notificationclick",event=>{
  event.notification.close();
  event.waitUntil((async()=>{
    const clients=await self.clients.matchAll({type:"window",includeUncontrolled:true});
    const id=event.notification.data?.live;
    if(typeof id==='string'&&/^[a-f0-9-]{36}$/.test(id)){
      for(const view of clients){
        const u=new URL(view.url);
        if(u.origin===self.location.origin&&u.pathname==='/comunidade.html'){
          await view.focus();view.postMessage({mrgLive:id});return;
        }
      }
      await self.clients.openWindow('/comunidade.html?live='+id);return;
    }
    for(const view of clients){const u=new URL(view.url);if(u.origin===self.location.origin&&u.pathname==="/comunidade.html"){await view.focus();return;}}
    await self.clients.openWindow("/comunidade.html");
  })());
});
