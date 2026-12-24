"use strict";
self.addEventListener("install",event=>event.waitUntil(self.skipWaiting()));
self.addEventListener("activate",event=>event.waitUntil(self.clients.claim()));
self.addEventListener("push",event=>{
  let total=1;
  try{total=Math.min(99,Math.max(1,Number(event.data?.json()?.unread)||1));}catch{}
  event.waitUntil((async()=>{
    if(/Android/i.test(self.navigator.userAgent||"")){
      const at=Date.now();
      async function receipt(result){
        try{
          const cache=await caches.open("mrg-comunidade-push-local-v1");
          await cache.put("/comunidade.html?ultimo-aviso",new Response(JSON.stringify({at,result})));
        }catch{}
      }
      try{
      await self.registration.showNotification("Comunidade MRG",{body:total===1?"Você recebeu uma nova mensagem.":"Você tem "+total+" mensagens não lidas.",
        icon:"/comunidade-chat-192.png",tag:"mrg-comunidade-mensagens",renotify:true,vibrate:[100,60,100],data:{route:"/comunidade.html",at}});
      }catch(error){
        await receipt("failed");
        throw error;
      }
      try{await self.navigator.setAppBadge?.(total);}catch{}
      await receipt("shown");
      return;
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
    for(const view of clients){const u=new URL(view.url);if(u.origin===self.location.origin&&u.pathname==="/comunidade.html"){await view.focus();return;}}
    await self.clients.openWindow("/comunidade.html");
  })());
});
