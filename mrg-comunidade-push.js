"use strict";
(()=>{
  if(!/Android/i.test(navigator.userAgent||''))return;
  // Community only. Never requests OS permission without a user gesture.
  if(typeof podeEnviar==="undefined"||!podeEnviar)return;
  const container=document.getElementById("com"), list=document.getElementById("convLista"),
        settings=document.getElementById("ajustesChat"), silencio=document.getElementById("mute");
  if(!container||!list||!settings)return;
  const supported=!!(navigator.serviceWorker&&window.Notification&&window.PushManager);
  const cfg={stamp:0,state:null,reg:null,sub:null,loading:false,refresh:false,erro:"",owner:null};
  const wrap=document.createElement("section");wrap.id="mrgPushAtivacao";wrap.hidden=true;
  wrap.style.cssText="margin:6px 0 10px;padding:9px 10px;border:1px solid #497a64;border-radius:10px;background:#142b27";
  const button=document.createElement("button");button.type="button";button.style.cssText="width:100%;text-align:center";
  const note=document.createElement("small");note.style.cssText="display:block;margin-top:5px";note.setAttribute("role","status");
  wrap.append(button,note);list.insertBefore(wrap,list.children[1]||null);
  const controls=document.createElement("p"), settingsBtn=document.createElement("button"), settingsNote=document.createElement("small");
  settingsBtn.type="button";settingsNote.style.display="block";settingsNote.setAttribute("role","status");
  controls.append(settingsBtn,settingsNote);settings.append(controls);
  const diagnostic=document.createElement("small");
  diagnostic.style.display="block";controls.append(diagnostic);
  async function lastPush(reg,state,started,stamp,owner){
    const version=()=>reg.active?.scriptURL?.split("?v=")[1]||"—";
    const display=msg=>{
      if(same(stamp,owner)&&active())diagnostic.textContent="Comunidade v14 · serviço "+version()+" · "+msg;
    };
    display("Verificando último aviso…");
    try{
      const cache=await caches.open("mrg-comunidade-push-local-v1");
      const item=await (await cache.match("/comunidade.html?ultimo-aviso"))?.json();
      if(Number.isFinite(item?.at)&&Date.now()-item.at<86400000){
        display(new Date(item.at).toLocaleTimeString("pt-BR")+
          (item.result==="shown"?" · navegador aceitou exibir.":item.result==="received"?" · recebido, exibição sem confirmação.":" · falha ao exibir."));
      }else{
        display("Sem registro local de aviso nas últimas 24 h.");
      }
    }catch{display("Não foi possível consultar o registro local.");}
  }
  const pilot=document.getElementById("piloto");
  if(pilot){
    const test=document.createElement("button"), result=document.createElement("p");
    test.type="button";test.textContent="Testar aviso neste Android";
    result.setAttribute("role","status");
    pilot.append(test,result);
    test.onclick=()=>{
      if(!active()||cfg.state.pausada||!cfg.reg?.active||container.hidden||!ativo){
        result.textContent="Teste indisponível com avisos pausados ou inativos.";return;
      }
      const channel=new MessageChannel();
      test.disabled=true;result.textContent="Testando…";
      const done=msg=>{clearTimeout(timer);channel.port1.close();test.disabled=false;result.textContent=msg;};
      const timer=setTimeout(()=>done("O serviço local não respondeu."),8000);
      channel.port1.onmessage=e=>done(({listed:"O navegador listou o aviso local.",absent:"O aviso foi aceito e não aparece na lista.",accepted:"O navegador aceitou o aviso local.",failed:"Falha ao exibir o aviso local."})[e.data]||"Resposta desconhecida.");
      try{cfg.reg.active.postMessage("mrg-local-test",[channel.port2]);}catch{done("Falha ao chamar o serviço local.");}
    };
  }
  let confirmed=null;
  async function syncAndroid(reg,state,stamp,owner){
    if(!state.ativo||permission()!=="granted"||cfg.loading)return;
    if(!cfg.sub&&!state.pausada){
      const sub=await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:bytes(state.publicKey)});
      if(!same(stamp,owner)||cfg.loading)return;
      cfg.sub=sub;
    }
    if(!cfg.sub||!cfg.sub.endpoint.startsWith("https://fcm.googleapis.com/"))return;
    const v=cfg.sub.toJSON();
    const payload={endpoint:v.endpoint,chave:v.keys?.p256dh,codigo:v.keys?.auth};
    const signature=JSON.stringify(payload);
    if(confirmed===signature)return;
    const result=await rpc("sincronizar_android",payload);
    if(!same(stamp,owner)||cfg.loading)return;
    if(!result?.ativo){cfg.sub=null;return;}
    confirmed=signature;
  }
  const status=t=>{note.textContent=t;settingsNote.textContent=t;};
  const same=(stamp,owner)=>stamp===cfg.stamp&&owner===cfg.owner&&!container.hidden&&ativo;
  const permission=()=>supported?Notification.permission:"unsupported";
  const active=()=>!!(cfg.state?.ativo&&cfg.sub&&permission()==="granted");
  async function rpc(a,p={}){
    const {data,error}=await chat.rpc("mrg_comunidade_push",{p_acao:a,p});
    if(error)throw Error(a==="estado"?"Não consegui verificar os avisos do chat.":"Não consegui salvar a configuração. Tente novamente.");
    return data;
  }
  async function badge(n){
    try{if(n&&typeof navigator.setAppBadge==="function")await navigator.setAppBadge(Math.min(99,n));else if(!n&&typeof navigator.clearAppBadge==="function")await navigator.clearAppBadge();}catch{}
  }
  function render(){
    if(container.hidden||!ativo)return;
    const ligado=active(), perm=permission();
    wrap.hidden=ligado&&!cfg.erro;controls.hidden=false;
    const label=ligado?"Desativar notificações":perm==="denied"?"Ver instruções de notificação":cfg.state===null?"Tentar ativar notificações":"🔔 Ativar notificações";
    for(const b of [button,settingsBtn]){b.textContent=cfg.loading?"Conectando…":label;b.disabled=cfg.loading||(!supported&&perm!=="denied");}
    if(!supported)status("O navegador não oferece avisos em segundo plano. Abra o ícone instalado da Comunidade em um Chrome ou Safari atualizado.");
    else if(perm==="denied")status("Permissão bloqueada. Nos ajustes do celular, abra Notificações da Comunidade MRG (ou do Chrome) e permita avisos; depois reabra o chat.");
    else if(cfg.erro)status(cfg.erro);
    else if(cfg.state&&!cfg.state.disponivel)status("Os avisos ainda não estão disponíveis para esta conta.");
    else if(ligado)status(cfg.state.pausada?"Avisos pausados no modo operação.":"Avisos autorizados neste Android.");
    else if(cfg.state?.ativo)status("A inscrição deste celular precisa ser refeita. Toque em Ativar.");
    else status("Receba avisos de novas mensagens com o chat fechado. Toque em Ativar e depois Permitir.");
    if(cfg.state?.ativo===false)badge(0);
  }
  function bytes(base){const raw=atob(base.replace(/-/g,"+").replace(/_/g,"/")+"=".repeat((4-base.length%4)%4));return Uint8Array.from(raw,c=>c.charCodeAt(0));}
  function matchesKey(sub, pub){
    if(!sub||!pub)return false;
    const actual=sub.options?.applicationServerKey;
    if(!actual)return true; // some WebKit versions do not expose the key
    const a=new Uint8Array(actual), b=bytes(pub);
    return a.length===b.length&&a.every((v,i)=>v===b[i]);
  }
  async function register(){
    if(cfg.reg?.active)return cfg.reg;
    // Use the returned Community registration, not the root MRG service worker.
    const reg=await navigator.serviceWorker.register("/mrg-comunidade-sw.js?v=10",{scope:"/comunidade.html"});
    if(!reg.active)await new Promise((resolve,reject)=>{
      const worker=reg.installing||reg.waiting;
      if(!worker){reject(Error("Não foi possível inicializar o serviço. Feche e reabra a Comunidade."));return;}
      let timer;const done=(err)=>{clearTimeout(timer);worker.removeEventListener("statechange",changed);err?reject(err):resolve();};
      const changed=()=>{if(worker.state==="activated"||reg.active)done();else if(worker.state==="redundant")done(Error("Não foi possível inicializar os avisos."));};
      timer=setTimeout(()=>done(Error("O serviço de avisos não iniciou. Feche e reabra a Comunidade.")),8000);
      worker.addEventListener("statechange",changed);changed();
    });
    reg.addEventListener("updatefound",()=>{
      const worker=reg.installing;
      worker?.addEventListener("statechange",()=>{if(worker.state==="activated")carregar();});
    });
    cfg.reg=reg;return reg;
  }
  async function carregar(){
    if(container.hidden||!ativo||document.visibilityState!=="visible"||cfg.loading||cfg.refresh)return;
    if(cfg.owner!==who){confirmed=null;cfg.stamp++;cfg.owner=who;cfg.state=null;cfg.sub=null;cfg.erro="";}
    const stamp=cfg.stamp,owner=cfg.owner;
    cfg.refresh=true;render();
    try{
      if(!supported)return;
      const started=Date.now();
      const state=await rpc("estado");if(!same(stamp,owner)||cfg.loading)return;
      cfg.state=state;
      if(state.disponivel){
        const reg=await register();if(!same(stamp,owner)||cfg.loading)return;
        const sub=await reg.pushManager.getSubscription();if(!same(stamp,owner)||cfg.loading)return;
        cfg.sub=matchesKey(sub,state.publicKey)?sub:null;
        if(!sub||cfg.sub){
          try{await syncAndroid(reg,state,stamp,owner);}
          catch{if(same(stamp,owner)&&!cfg.loading)cfg.erro="Não consegui sincronizar os avisos deste Android.";return;}
          if(!same(stamp,owner)||cfg.loading)return;
          if(cfg.erro==="Não consegui sincronizar os avisos deste Android.")cfg.erro="";
        }
        diagnostic.textContent='';
        if(active()&&Number.isFinite(state.naolidas))badge(state.naolidas);
        if(active())void lastPush(reg,state,started,stamp,owner);
      }
      if(active()&&silencio&&silencio.checked!==!!state.pausada){silencio.checked=!!state.pausada;try{localStorage.setItem(keyMute(),silencio.checked?'1':'0');}catch{}}
    }catch(e){if(same(stamp,owner))cfg.erro=e?.message||"Falha ao preparar os avisos. Toque para tentar novamente.";}
    finally{cfg.refresh=false;if(same(stamp,owner))render();else if(!container.hidden)queueMicrotask(carregar);}
  }
  async function clicar(){
    if(cfg.loading||!supported||!ativo||container.hidden)return;
    if(permission()==="denied"){render();return;}
    if(cfg.owner!==who){cfg.stamp++;cfg.owner=who;cfg.state=null;cfg.sub=null;}
    const stamp=cfg.stamp,owner=cfg.owner,disable=active();
    cfg.loading=true;cfg.erro="";render();
    try{
      // Preserve the notification prompt's user activation (particularly on iOS).
      const perm=disable?"granted":permission()==="granted"?"granted":await Notification.requestPermission();
      if(!same(stamp,owner))return;
      if(perm!=="granted"){cfg.erro="Permissão não concedida. Você pode tentar novamente quando quiser.";return;}
      const state=await rpc("estado");if(!same(stamp,owner))return;cfg.state=state;
      if(!state.disponivel){cfg.erro="Os avisos ainda não estão disponíveis para esta conta.";return;}
      const reg=await register();if(!same(stamp,owner))return;
      if(disable){
        await rpc("desativar");if(!same(stamp,owner))return;
        const sub=await reg.pushManager.getSubscription();if(sub)await sub.unsubscribe();
        cfg.sub=null;cfg.state={...state,ativo:false,pausada:false};return;
      }
      let sub=await reg.pushManager.getSubscription();if(!same(stamp,owner))return;
      if(sub&&!matchesKey(sub,state.publicKey)){await sub.unsubscribe();sub=null;}
      if(!sub)sub=await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:bytes(state.publicKey)});
      if(!same(stamp,owner))return;
      const v=sub.toJSON();
      if(!v.endpoint||!v.keys?.p256dh||!v.keys?.auth)throw Error("O navegador não forneceu a inscrição completa. Tente novamente.");
      await rpc("ativar",{endpoint:v.endpoint,chave:v.keys.p256dh,codigo:v.keys.auth});
      if(!same(stamp,owner))return;
      cfg.state={...state,ativo:true,pausada:false};cfg.sub=sub;
      if(silencio){silencio.checked=false;try{localStorage.setItem(keyMute(),'0');}catch{}}
    }catch(e){
      // Keep the browser subscription for a deliberate retry if the registration RPC failed.
      if(same(stamp,owner))cfg.erro=e?.message||"Não consegui ativar os avisos. Tente novamente.";
    }finally{
      cfg.loading=false;if(same(stamp,owner)){render();carregar();}else if(!container.hidden)carregar();
    }
  }
  button.onclick=settingsBtn.onclick=clicar;
  new MutationObserver(()=>{
    if(container.hidden){diagnostic.textContent="";cfg.stamp++;cfg.owner=null;cfg.state=null;cfg.sub=null;cfg.erro="";wrap.hidden=true;controls.hidden=true;badge(0);}
    else carregar();
  }).observe(container,{attributes:true,attributeFilter:["hidden"]});
  document.addEventListener("visibilitychange",carregar);
  window.addEventListener("focus",carregar);
  silencio?.addEventListener("change",async()=>{
    if(!cfg.state?.ativo)return;
    const stamp=cfg.stamp,owner=cfg.owner;
    try{await rpc("modo",{pausar:silencio.checked});if(same(stamp,owner)){cfg.erro="";carregar();}}
    catch{if(same(stamp,owner)){cfg.erro="Não consegui atualizar o modo operação. Tente novamente.";render();}}
  });
  let pendingRefresh;
  window.mrgPushAtualizar=()=>{clearTimeout(pendingRefresh);pendingRefresh=setTimeout(()=>{if(cfg.state?.ativo)carregar();},550);};
  carregar();
})();

"use strict";
(()=>{
  if(/Android/i.test(navigator.userAgent||''))return;
  // Community only. Never requests OS permission without a user gesture.
  if(typeof podeEnviar==="undefined"||!podeEnviar)return;
  const container=document.getElementById("com"), list=document.getElementById("convLista"),
        settings=document.getElementById("ajustesChat"), silencio=document.getElementById("mute");
  if(!container||!list||!settings)return;
  const supported=!!(navigator.serviceWorker&&window.Notification&&window.PushManager);
  const cfg={stamp:0,state:null,reg:null,sub:null,loading:false,refresh:false,erro:"",owner:null,repairAt:0};
  const wrap=document.createElement("section");wrap.id="mrgPushAtivacao";wrap.hidden=true;
  wrap.style.cssText="margin:6px 0 10px;padding:9px 10px;border:1px solid #497a64;border-radius:10px;background:#142b27";
  const button=document.createElement("button");button.type="button";button.style.cssText="width:100%;text-align:center";
  const note=document.createElement("small");note.style.cssText="display:block;margin-top:5px";note.setAttribute("role","status");
  wrap.append(button,note);list.insertBefore(wrap,list.children[1]||null);
  const controls=document.createElement("p"), settingsBtn=document.createElement("button"), settingsNote=document.createElement("small");
  settingsBtn.type="button";settingsNote.style.display="block";settingsNote.setAttribute("role","status");
  controls.append(settingsBtn,settingsNote);settings.append(controls);
  const status=t=>{note.textContent=t;settingsNote.textContent=t;};
  const same=(stamp,owner)=>stamp===cfg.stamp&&owner===cfg.owner&&!container.hidden&&ativo;
  const permission=()=>supported?Notification.permission:"unsupported";
  const choiceKey=()=>`mrg-comunidade-push-escolha-v1:${cfg.owner}`;
  function escolha(){try{return localStorage.getItem(choiceKey());}catch{return null;}}
  function lembrar(v){if(cfg.owner)try{localStorage.setItem(choiceKey(),v);}catch{}}
  const active=()=>!!(cfg.state?.ativo&&cfg.sub&&permission()==="granted");
  async function rpc(a,p={}){
    const {data,error}=await chat.rpc("mrg_comunidade_push",{p_acao:a,p});
    if(error)throw Error(a==="estado"?"Não consegui verificar os avisos do chat.":"Não consegui salvar a configuração. Tente novamente.");
    return data;
  }
  async function badge(n){
    try{if(n&&typeof navigator.setAppBadge==="function")await navigator.setAppBadge(Math.min(99,n));else if(!n&&typeof navigator.clearAppBadge==="function")await navigator.clearAppBadge();}catch{}
  }
  function render(){
    if(container.hidden||!ativo)return;
    const ligado=active(), perm=permission();
    // Não mostrar pedido de ativação enquanto a inscrição anterior está sendo conferida.
    wrap.hidden=(ligado&&!cfg.erro)||(cfg.refresh&&!cfg.state&&!cfg.erro);controls.hidden=false;
    const label=ligado?"✓ Notificações ativadas":perm==="denied"?"Ver instruções de notificação":cfg.state===null?"Tentar ativar notificações":"🔔 Ativar notificações";
    for(const b of [button,settingsBtn]){b.textContent=cfg.loading?"Conectando…":label;b.disabled=ligado||cfg.loading||cfg.refresh||(!supported&&perm!=="denied");}
    if(!supported)status("O navegador não oferece avisos em segundo plano. Abra o ícone instalado da Comunidade em um Chrome ou Safari atualizado.");
    else if(perm==="denied")status("Permissão bloqueada. Nos ajustes do celular, abra Notificações da Comunidade MRG (ou do Chrome) e permita avisos; depois reabra o chat.");
    else if(cfg.erro)status(cfg.erro);
    else if(cfg.state&&!cfg.state.disponivel)status("Os avisos ainda não estão disponíveis para esta conta.");
    else if(ligado)status(cfg.state.pausada?"Avisos pausados no modo operação.":"Avisos ativos neste celular, inclusive com o chat fechado. O som depende dos ajustes do aparelho.");
    else if(cfg.state?.ativo)status("A inscrição deste celular precisa ser refeita. Toque em Ativar.");
    else status("Receba avisos de novas mensagens com o chat fechado. Toque em Ativar e depois Permitir.");
    if(!cfg.refresh||cfg.state)badge(ligado?(window.mrgAlertasTotal?.()??cfg.state.naolidas):0);
  }
  function bytes(base){const raw=atob(base.replace(/-/g,"+").replace(/_/g,"/")+"=".repeat((4-base.length%4)%4));return Uint8Array.from(raw,c=>c.charCodeAt(0));}
  function matchesKey(sub, pub){
    if(!sub||!pub)return false;
    const actual=sub.options?.applicationServerKey;
    if(!actual)return true; // some WebKit versions do not expose the key
    const a=new Uint8Array(actual), b=bytes(pub);
    return a.length===b.length&&a.every((v,i)=>v===b[i]);
  }
  async function register(){
    if(cfg.reg?.active)return cfg.reg;
    // Use the returned Community registration, not the root MRG service worker.
    const reg=await navigator.serviceWorker.register("/mrg-comunidade-sw.js?v=7",{scope:"/comunidade.html"});
    if(!reg.active)await new Promise((resolve,reject)=>{
      const worker=reg.installing||reg.waiting;
      if(!worker){reject(Error("Não foi possível inicializar o serviço. Feche e reabra a Comunidade."));return;}
      let timer;const done=(err)=>{clearTimeout(timer);worker.removeEventListener("statechange",changed);err?reject(err):resolve();};
      const changed=()=>{if(worker.state==="activated"||reg.active)done();else if(worker.state==="redundant")done(Error("Não foi possível inicializar os avisos."));};
      timer=setTimeout(()=>done(Error("O serviço de avisos não iniciou. Feche e reabra a Comunidade.")),8000);
      worker.addEventListener("statechange",changed);changed();
    });
    cfg.reg=reg;return reg;
  }
  async function carregar(){
    if(container.hidden||!ativo||document.visibilityState!=="visible"||cfg.loading||cfg.refresh)return;
    if(cfg.owner!==who){cfg.stamp++;cfg.owner=who;cfg.state=null;cfg.sub=null;cfg.erro="";cfg.repairAt=0;}
    const stamp=cfg.stamp,owner=cfg.owner;
    cfg.refresh=true;render();
    try{
      if(!supported)return;
      const state=await rpc("estado");if(!same(stamp,owner)||cfg.loading)return;
      cfg.state=state;cfg.erro="";
      if(state.disponivel){
        const reg=await register();if(!same(stamp,owner)||cfg.loading)return;
        let sub=await reg.pushManager.getSubscription();if(!same(stamp,owner)||cfg.loading)return;
        cfg.sub=matchesKey(sub,state.publicKey)?sub:null;
        if(state.ativo&&permission()==="granted")lembrar("on");
        // Restaura a inscrição apenas se já houve consentimento neste aparelho.
        // Nunca chama requestPermission em segundo plano.
        if(permission()==="granted"&&escolha()==="on"&&(!state.ativo||!cfg.sub)&&Date.now()-cfg.repairAt>60000){
          cfg.repairAt=Date.now();
          try{
            if(sub&&!cfg.sub){await sub.unsubscribe();sub=null;}
            if(!sub)sub=await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:bytes(state.publicKey)});
            if(!same(stamp,owner)||cfg.loading)return;
            const v=sub.toJSON();
            if(!v.endpoint||!v.keys?.p256dh||!v.keys?.auth)throw Error("Inscrição incompleta");
            const pausada=state.ativo?!!state.pausada:!!silencio?.checked;
            await rpc("ativar",{endpoint:v.endpoint,chave:v.keys.p256dh,codigo:v.keys.auth});
            if(!same(stamp,owner)||cfg.loading)return;
            if(pausada)await rpc("modo",{pausar:true});
            if(!same(stamp,owner)||cfg.loading)return;
            cfg.state={...state,ativo:true,pausada};cfg.sub=sub;
          }catch{if(same(stamp,owner))cfg.erro="Não consegui restaurar os avisos automaticamente. Toque em Ativar para reconectar este aparelho.";}
        }
      }
      if(active()&&silencio&&silencio.checked!==!!cfg.state.pausada){silencio.checked=!!cfg.state.pausada;try{localStorage.setItem(keyMute(),silencio.checked?'1':'0');}catch{}}
    }catch(e){if(same(stamp,owner))cfg.erro=e?.message||"Falha ao preparar os avisos. Toque para tentar novamente.";}
    finally{cfg.refresh=false;if(same(stamp,owner))render();else if(!container.hidden)queueMicrotask(carregar);}
  }
  async function clicar(){
    if(cfg.loading||cfg.refresh||active()||!supported||!ativo||container.hidden)return;
    if(permission()==="denied"){render();return;}
    if(cfg.owner!==who){cfg.stamp++;cfg.owner=who;cfg.state=null;cfg.sub=null;cfg.repairAt=0;}
    const stamp=cfg.stamp,owner=cfg.owner;
    cfg.loading=true;cfg.erro="";render();
    try{
      // Preserve the notification prompt's user activation (particularly on iOS).
      const perm=permission()==="granted"?"granted":await Notification.requestPermission();
      if(!same(stamp,owner))return;
      if(perm!=="granted"){lembrar("off");cfg.erro="Permissão não concedida. Você pode tentar novamente nos ajustes.";return;}
      lembrar("on");
      const state=await rpc("estado");if(!same(stamp,owner))return;cfg.state=state;
      if(!state.disponivel){cfg.erro="Os avisos ainda não estão disponíveis para esta conta.";return;}
      const reg=await register();if(!same(stamp,owner))return;
      let sub=await reg.pushManager.getSubscription();if(!same(stamp,owner))return;
      if(sub&&!matchesKey(sub,state.publicKey)){await sub.unsubscribe();sub=null;}
      if(!sub)sub=await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:bytes(state.publicKey)});
      if(!same(stamp,owner))return;
      const v=sub.toJSON();
      if(!v.endpoint||!v.keys?.p256dh||!v.keys?.auth)throw Error("O navegador não forneceu a inscrição completa. Tente novamente.");
      await rpc("ativar",{endpoint:v.endpoint,chave:v.keys.p256dh,codigo:v.keys.auth});
      if(!same(stamp,owner))return;
      lembrar("on");cfg.state={...state,ativo:true,pausada:false};cfg.sub=sub;
      if(silencio){silencio.checked=false;try{localStorage.setItem(keyMute(),'0');}catch{}}
    }catch(e){
      // Keep the browser subscription for a deliberate retry if the registration RPC failed.
      if(same(stamp,owner))cfg.erro=e?.message||"Não consegui ativar os avisos. Tente novamente.";
    }finally{
      cfg.loading=false;if(same(stamp,owner)){render();carregar();}else if(!container.hidden)carregar();
    }
  }
  button.onclick=settingsBtn.onclick=clicar;
  new MutationObserver(()=>{
    if(container.hidden){cfg.stamp++;cfg.owner=null;cfg.state=null;cfg.sub=null;cfg.erro="";wrap.hidden=true;controls.hidden=true;badge(0);}
    else carregar();
  }).observe(container,{attributes:true,attributeFilter:["hidden"]});
  document.addEventListener("visibilitychange",carregar);
  window.addEventListener("focus",carregar);
  silencio?.addEventListener("change",async()=>{
    if(!cfg.state?.ativo)return;
    const stamp=cfg.stamp,owner=cfg.owner;
    try{await rpc("modo",{pausar:silencio.checked});if(same(stamp,owner)){cfg.erro="";carregar();}}
    catch{if(same(stamp,owner)){cfg.erro="Não consegui atualizar o modo operação. Tente novamente.";render();}}
  });
  let pendingRefresh;
  window.mrgPushAtualizar=()=>{clearTimeout(pendingRefresh);pendingRefresh=setTimeout(()=>{if(cfg.state?.ativo)carregar();},550);};
  carregar();
})();
