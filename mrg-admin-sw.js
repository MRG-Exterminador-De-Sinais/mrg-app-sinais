// Instalação isolada do ADM; não armazena dados financeiros nem respostas.
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()));
self.addEventListener('fetch',e=>{
 const u=new URL(e.request.url);
 if(e.request.mode==='navigate'&&u.origin===self.location.origin&&u.pathname==='/admin.html')e.respondWith(fetch(e.request));
});
