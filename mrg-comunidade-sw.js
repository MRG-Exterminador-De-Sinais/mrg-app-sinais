"use strict";
self.addEventListener("install",event=>event.waitUntil(self.skipWaiting()));
self.addEventListener("activate",event=>event.waitUntil(self.clients.claim()));
self.addEventListener("push",event=>{
  let total=1;
  try{total=Math.min(99,Math.max(1,Number(event.data?.json()?.unread)||1));}catch{}
  event.waitUntil((async()=>{
    const android=/Android/i.test(self.navigator.userAgent||"");
    const options={body:total===1?"Você recebeu uma nova mensagem.":"Você tem "+total+" mensagens não lidas.",
      icon:"/comunidade-chat-192.png",tag:"mrg-comunidade-mensagens",renotify:true,vibrate:[100,60,100],data:{route:"/comunidade.html"}};
    // Android: recuperar a apresentação anterior, sem solicitar o atributo silent.
    // iPhone: preservar o aviso confirmado no aparelho e a solicitação de som.
    if(!android)options.silent=false;
    try{await self.registration.showNotification("Comunidade MRG",options);}
    catch(e){if(!android)throw e;await self.registration.showNotification("Comunidade MRG",{body:options.body,icon:options.icon,data:options.data});}
    if(typeof self.navigator.setAppBadge==="function"){
      try{await self.navigator.setAppBadge(total);}catch{}
    }
  })());
});
self.addEventListener("notificationclick",event=>{
  event.notification.close();
  event.waitUntil((async()=>{
    const clients=await self.clients.matchAll({type:"window",includeUncontrolled:true});
    for(const view of clients){const u=new URL(view.url);if(u.origin===self.location.origin&&u.pathname==="/comunidade.html"){await view.focus();return;}}
    await self.clients.openWindow("/comunidade.html");
  })());
});
