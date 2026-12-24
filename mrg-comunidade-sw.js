"use strict";
self.addEventListener("install",event=>event.waitUntil(self.skipWaiting()));
self.addEventListener("activate",event=>event.waitUntil(self.clients.claim()));
let androidQueue=Promise.resolve();
let ringing=null;
function enqueueAndroid(action){
  const task=androidQueue.then(action);
  androidQueue=task.catch(()=>{});
  return task;
}
function cancelRing(tag){
  if(ringing?.tag===tag)ringing=null;
}
async function quietAndroid(item,read=false){
  if(!item||ringing!==item)return;
  const list=await self.registration.getNotifications({tag:item.tag});
  if(ringing!==item)return;
  const current=list.find(n=>n.tag===item.tag);
  ringing=null;
  if(!current)return;
  if(read){current.close();return;}
  await self.registration.showNotification("Comunidade MRG",{
    ...item.options,renotify:false,silent:true,timestamp:current.timestamp||item.start
  });
}
self.addEventListener("notificationclose",e=>cancelRing(e.notification.tag));
self.addEventListener("message",e=>{
  if(!ringing||e.data?.type!=="mrg-chat-read"||!e.source?.url)return;
  const url=new URL(e.source.url);
  if(url.origin!==self.location.origin||url.pathname!=="/comunidade.html")return;
  const item=ringing;
  if(Number.isFinite(e.data.before)&&item.start<e.data.before)
    e.waitUntil(enqueueAndroid(()=>quietAndroid(item,true)).catch(()=>{}));
});
async function notifyAndroid(total){
  const prefix="mrg-comunidade-mensagens";
  const tag=prefix+"-"+(self.crypto?.randomUUID?.()||Date.now()+"-"+Math.random());
  const options={
    body:total===1?"Você recebeu uma nova mensagem.":"Você tem "+total+" mensagens não lidas.",
    icon:"/comunidade-soldado-192.png",badge:"/comunidade-soldado-192.png",
    tag,renotify:true,requireInteraction:false,
    data:{route:"/comunidade.html"}
  };
  const start=Date.now();
  await self.registration.showNotification("Comunidade MRG",options);
  const item=ringing={tag,options,start};
  const timer=new Promise(resolve=>setTimeout(resolve,5000))
    .then(()=>enqueueAndroid(()=>quietAndroid(item))).catch(()=>{});
  try{
    const notices=await self.registration.getNotifications();
    if(notices.some(n=>n.tag===tag)){
      for(const n of notices){
        if(n.tag!==tag&&(n.tag===prefix||n.tag?.startsWith(prefix+"-")))n.close();
      }
    }
  }catch{}
  return {timer};
}
self.addEventListener("push",event=>{
  let total=1;
  try{total=Math.min(99,Math.max(1,Number(event.data?.json()?.unread)||1));}catch{}
  event.waitUntil((async()=>{
    if(/Android/i.test(self.navigator.userAgent||"")){
      const {timer}=await enqueueAndroid(()=>notifyAndroid(total));
      try{await self.navigator.setAppBadge?.(total);}catch{}
      await timer;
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
  if(ringing)cancelRing(event.notification.tag);
  event.notification.close();
  event.waitUntil((async()=>{
    const clients=await self.clients.matchAll({type:"window",includeUncontrolled:true});
    for(const view of clients){const u=new URL(view.url);if(u.origin===self.location.origin&&u.pathname==="/comunidade.html"){await view.focus();return;}}
    await self.clients.openWindow("/comunidade.html");
  })());
});
