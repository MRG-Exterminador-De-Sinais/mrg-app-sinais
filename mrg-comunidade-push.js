"use strict";
(()=>{
  // Loaded after comunidade-piloto.js as a classic defer script.
  if(typeof podeEnviar==="undefined"||!podeEnviar||!navigator.serviceWorker||!window.Notification||!window.PushManager)return;
  const cfg = {stamp:0,reg:null,state:null,loading:false,refresh:false};
  const uiEl = document.getElementById("ajustesChat");
  const container = document.getElementById("com");
  const silencio=document.getElementById("mute");
  if(!uiEl || !container)return;
  const wrap=document.createElement("div");wrap.hidden=true;
  const button=document.createElement("button");button.type="button";
  const note=document.createElement("small");note.style.display="block";note.setAttribute("role","status");
  wrap.append(button,note);uiEl.append(wrap);
  const status=t=>note.textContent=t;
  const num=n=>new Intl.NumberFormat("pt-BR").format(n);
  async function rpc(a,p={}){
    const {data,error}=await chat.rpc("mrg_comunidade_push",{p_acao:a,p});
    if(error)throw Error("Não foi possível verificar as notificações.");return data;
  }
  async function badge(n){
    try{if(n&&typeof navigator.setAppBadge==="function")await navigator.setAppBadge(Math.min(99,n));
    else if(!n&&typeof navigator.clearAppBadge==="function")await navigator.clearAppBadge();}catch{}
  }
  function render(){
    wrap.hidden=!cfg.state?.disponivel;
    if(wrap.hidden)return;
    const ligado=cfg.state.ativo&&Notification.permission==="granted";
    button.textContent=ligado?"Desativar notificações":"Ativar notificações";
    button.disabled=cfg.loading||!cfg.reg;
    status(ligado?(cfg.state.naolidas?num(cfg.state.naolidas)+" não lida(s). ":"")+(cfg.state.pausada?"Avisos pausados no modo operação.":"Alertas não exibem o texto das mensagens."):
      Notification.permission==="denied"?"Notificações bloqueadas nos ajustes do celular.":"Avisar de novas mensagens com o chat fechado. Ativar também desliga o modo operação.");
    badge(ligado?(window.mrgAlertasTotal?.()??cfg.state.naolidas):0);
  }
  async function carregar(){
    if(container.hidden||!ativo||document.visibilityState!=="visible"||cfg.loading||cfg.refresh)return;
    cfg.refresh=true;
    const stamp=cfg.stamp;
    try{
      const state=await rpc("estado");if(stamp!==cfg.stamp||container.hidden)return;
      cfg.state=state;
      if(state.ativo&&silencio&&silencio.checked!==!!state.pausada){silencio.checked=!!state.pausada;try{localStorage.setItem(keyMute(),silencio.checked?'1':'0');}catch{}}
      if(state.disponivel&&!cfg.reg){
        await navigator.serviceWorker.register("/mrg-comunidade-sw.js",{scope:"/comunidade.html"});
        const reg=await navigator.serviceWorker.ready;
        if(stamp!==cfg.stamp)return;cfg.reg=reg;
      }
      render();
    }catch{if(stamp===cfg.stamp&&!cfg.state)wrap.hidden=true;}
    finally{cfg.refresh=false;if(stamp!==cfg.stamp&&!container.hidden)queueMicrotask(carregar);}
  }
  function bytes(base){const raw=atob(base.replace(/-/g,"+").replace(/_/g,"/")+"=".repeat((4-base.length%4)%4));return Uint8Array.from(raw,c=>c.charCodeAt(0));}
  button.onclick=async()=>{
    if(cfg.loading||!cfg.reg||!cfg.state?.disponivel)return;
    const stamp=cfg.stamp, reg=cfg.reg;
    cfg.loading=true;button.disabled=true;
    try{
      if(cfg.state.ativo && Notification.permission==="granted"){
        await rpc("desativar");const sub=await reg.pushManager.getSubscription();if(sub)await sub.unsubscribe();
      }else{
        // Must be called directly from the user's tap on iPhone.
        const perm=await Notification.requestPermission();
        if(stamp!==cfg.stamp||container.hidden)return;
        if(perm!=="granted"){status("Permissão não concedida neste celular.");return;}
        const sub=await reg.pushManager.getSubscription()||await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:bytes(cfg.state.publicKey)});
        if(stamp!==cfg.stamp||container.hidden){await sub.unsubscribe();return;}
        const v=sub.toJSON();
        try{await rpc("ativar",{endpoint:v.endpoint,chave:v.keys?.p256dh,codigo:v.keys?.auth});}
        catch(e){await sub.unsubscribe();throw e;}
        if(silencio){silencio.checked=false;try{localStorage.setItem(keyMute(),'0');}catch{}}
      }
    }catch(e){if(stamp===cfg.stamp)status(e?.message||"Não foi possível configurar as notificações.");}
    finally{cfg.loading=false;if(stamp===cfg.stamp&&!container.hidden){button.disabled=false;carregar();}}
  };
  new MutationObserver(()=>{
    if(container.hidden){cfg.stamp++;cfg.state=null;wrap.hidden=true;badge(0);}
    else carregar();
  }).observe(container,{attributes:true,attributeFilter:["hidden"]});
  document.addEventListener("visibilitychange",carregar);
  silencio?.addEventListener("change",async()=>{
    if(!cfg.state?.ativo)return;
    try{await rpc("modo",{pausar:silencio.checked});carregar();}
    catch{status("Não consegui atualizar os avisos do modo operação. Tente novamente.");}
  });
  // Caller invokes this after marking a message read.
  let pendingRefresh;
  window.mrgPushAtualizar=()=>{clearTimeout(pendingRefresh);pendingRefresh=setTimeout(()=>{if(cfg.state?.ativo)carregar();},550);};
  carregar();
})();
