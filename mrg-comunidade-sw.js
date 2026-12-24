"use strict";
self.addEventListener("install",event=>event.waitUntil(self.skipWaiting()));
self.addEventListener("activate",event=>event.waitUntil(self.clients.claim()));
if(/Android/i.test(self.navigator.userAgent||"")){
  self.addEventListener("message",event=>{
    if(event.data!=="mrg-local-test"||!event.ports[0]||!event.source?.url)return;
    const u=new URL(event.source.url);
    if(u.origin!==self.location.origin||u.pathname!=="/comunidade.html")return;
    event.waitUntil((async()=>{
      const reply=result=>event.ports[0].postMessage(result);
      const tag="mrg-comunidade-teste-local";
      try{
        await self.registration.showNotification("Comunidade MRG",{body:"Teste local de notificação neste Android.",tag,renotify:true,vibrate:[100,60,100]});
      }catch{return reply("failed");}
      try{
        const list=await self.registration.getNotifications({tag});
        reply(list.some(n=>n.tag===tag)?"listed":"absent");
      }catch{reply("accepted");}
    })());
  });
}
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
      const received=receipt("received");
      try{
      await self.registration.showNotification("Comunidade MRG",{body:total===1?"Você recebeu uma nova mensagem.":"Você tem "+total+" mensagens não lidas.",
        icon:"/comunidade-chat-192.png",tag:"mrg-comunidade-mensagens",renotify:true,vibrate:[100,60,100],data:{route:"/comunidade.html",at}});
      }catch(error){
        await received;
        await receipt("failed");
        throw error;
      }
      await Promise.all([received.then(()=>receipt("shown")),(async()=>{try{await self.navigator.setAppBadge?.(total);}catch{}})()]);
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
