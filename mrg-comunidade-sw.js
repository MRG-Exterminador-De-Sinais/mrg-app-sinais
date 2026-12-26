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
  let total=1;
  try{total=Math.min(99,Math.max(1,Number(event.data?.json()?.unread)||1));}catch{}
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
