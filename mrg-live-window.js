/* MRG: janela independente. Não inicia transmissão nem conversa sozinha. */
(() => {
  'use strict';
  function fit(x,y,w,h,W,H,pad=8){
    const maxX=Math.max(pad,W-w-pad),maxY=Math.max(pad,H-h-pad);
    return [Math.min(maxX,Math.max(pad,x)),Math.min(maxY,Math.max(pad,y))];
  }
  function fitInside(x,y,w,h,b){
    return [Math.min(b.right-w,Math.max(b.left,x)),Math.min(b.bottom-h,Math.max(b.top,y))];
  }
  class MRGLiveWindow {
    static fit=fit;
    static fitInside=fitInside;
    constructor({doc=document,title='Live MRG',onClose=()=>{},onChat=null,getBounds=null,boundsElement=null,onBoundsUnavailable=()=>{},permitirMoverLivre=false,dedicated=false}={}){
      this.doc=doc;this.win=doc.defaultView;this.onClose=onClose;this.destroyed=false;this.getBounds=getBounds;this.proteger=!!getBounds;this.dedicated=!!dedicated;this.onBoundsUnavailable=onBoundsUnavailable;
      const host=this.host=doc.createElement('div');host.style.cssText='position:fixed;pointer-events:none;left:8px;top:8px;width:min(570px,calc(100vw - 16px));z-index:2147483000;color:#f4f7fd;max-height:calc(100dvh - 16px);';
      host.hidden=true;if(getBounds)host.setAttribute('data-protegido','');if(dedicated)host.setAttribute('data-dedicada','');
      const r=host.attachShadow({mode:'open'});this.root=r;
      r.innerHTML=`<style>
      :host([hidden]){display:none!important}*,*:before,*:after{box-sizing:border-box}[hidden]{display:none!important}
      .panel{pointer-events:auto;display:flex;flex-direction:column;max-height:calc(100dvh - 16px);resize:horizontal;overflow:auto;min-width:min(260px,calc(100vw - 28px));max-width:calc(100vw - 20px);width:100%;border:1px solid #326050;border-radius:15px;box-shadow:0 12px 38px #000a;background:#101d27;font:14px system-ui,sans-serif}
      header{position:sticky;top:0;z-index:5;display:flex;align-items:center;gap:5px;padding:5px;flex:none;background:#172a37}
      .handle{flex:1;min-width:64px;text-align:left;cursor:grab;touch-action:none;user-select:none;overflow-wrap:anywhere}.handle:active{cursor:grabbing}
      button{min-height:34px;border-radius:7px;border:1px solid #37576a;background:#213b4b;padding:4px 7px;color:#fff;font:inherit;cursor:pointer}button:focus-visible{outline:2px solid #a3ffcd}button:hover{background:#305061}button:disabled{opacity:.45;cursor:default}
      .screen{display:grid;place-items:center;min-height:0;position:relative;background:#080f16;overflow:hidden}
      .screen video{width:100%;max-height:calc(100dvh - 150px);min-height:0;aspect-ratio:16/9;object-fit:contain;display:block}
      .empty{margin:0;padding:22px 12px;text-align:center;color:#ccdae6}
      footer{display:flex;align-items:center;gap:6px;padding:6px;flex-wrap:wrap;background:#142632}
      .status{flex:1;min-width:95px;color:#c1d5e2;font-size:12px}
      .composer{display:flex;align-items:center;gap:5px;width:100%}.composer input[type=text]{flex:1;min-width:0;border:1px solid #446278;background:#0a1721;color:#fff;border-radius:7px;padding:7px}
      .panel:fullscreen{width:100vw!important;height:100dvh!important;max-height:none!important;max-width:none!important;resize:none;border:0;border-radius:0}
      .panel:fullscreen .screen{flex:1}.panel:fullscreen video{width:100%;height:100%;max-height:none;aspect-ratio:auto}
      :host([data-mini]) .screen video{max-height:105px}:host([data-mini]) .panel{min-width:0;resize:none}:host([data-mini]) footer{display:none}:host([data-mini]) .full,:host([data-mini]) .pip{display:none}
      :host([data-protegido]) .panel{min-width:0;max-width:100%;resize:none}
      :host([data-protegido]) .screen video{max-height:var(--mrg-media-limit,110px)}
      :host([data-protegido]) .full,:host([data-protegido]) .pip{display:none}
      :host([data-dedicada]) .panel{width:100%;height:100dvh;max-height:100dvh;max-width:100%;resize:none;border:0;border-radius:0}
      :host([data-dedicada]) .screen{flex:1}:host([data-dedicada]) video{width:100%;height:100%;aspect-ratio:auto;max-height:none}
      :host([data-dedicada]) .size{display:none}:host([data-dedicada]) .handle{cursor:default}
      @media(max-width:530px){.panel{resize:none}header{gap:3px}header button{padding:4px 5px}.pip{display:none}}
      </style><section class="panel" aria-label="Janela flutuante da live"><header>
      <button type="button" class="handle" aria-label="Mover live com as setas">⠿ <span></span></button>
      <button type="button" class="lock" hidden aria-label="Mover livre sobre o jogo">Mover livre</button><button type="button" class="size" aria-label="Minimizar live">▁</button>
      <button type="button" class="full" aria-label="Tela cheia">⛶</button>
      <button type="button" class="close" aria-label="Fechar live">×</button></header>
      <div class="screen"><p class="empty">Aguardando vídeo do apresentador.</p><video hidden autoplay playsinline muted></video></div>
      <footer><span class="status" role="status">Aguardando conexão</span><button type="button" class="sound" hidden>Ativar som</button><button type="button" class="pip" hidden>Vídeo flutuante</button><button type="button" class="chat" hidden aria-expanded="false">Chat</button>
      <form class="composer" hidden><input type="file" accept="image/*" class="file" aria-label="Anexar foto ou print" hidden><button type="button" class="anexar" aria-label="Anexar foto ou print">Anexar</button><input type="text" maxlength="600" placeholder="Mensagem no grupo…" aria-label="Mensagem"><button type="submit">Enviar</button><small class="anexo" aria-live="polite"></small></form></footer></section>`;
      this.sel=q=>r.querySelector(q);this.panel=this.sel('.panel');this.video=this.sel('video');this.video.muted=true;
      this.sel('.handle span').textContent=title;
      this.pos=[Math.round(Math.max(8,this.win.innerWidth-595)),70];this.mini=false;
      this.resize=()=>this.place(...this.pos);
      this.observer=this.win.ResizeObserver?new this.win.ResizeObserver(this.resize):null;
      this.observer?.observe(this.panel);if(boundsElement)this.observer?.observe(boundsElement);
      this.win.addEventListener('resize',this.resize);if(getBounds)this.win.addEventListener('scroll',this.resize,{passive:true,capture:true});
      this.savedFocus=null;
      this.sel('.close').onclick=()=>this.destroy();
      if(getBounds&&permitirMoverLivre){
        const b=this.sel('.lock');b.hidden=false;b.onclick=()=>{this.setProtection(!this.proteger);
          b.textContent=this.proteger?'Mover livre':'Proteger jogo';b.setAttribute('aria-label',this.proteger?'Mover livre, inclusive sobre o jogo':'Voltar ao painel sem cobrir o jogo');};
      }
      this.sel('.size').onclick=()=>this.setMini(!this.mini);
      this.sel('.full').onclick=async()=>{try{if((this.root.fullscreenElement===this.panel||this.doc.fullscreenElement===this.host))await this.doc.exitFullscreen();else if(this.panel.requestFullscreen)await this.panel.requestFullscreen();else if(this.video.webkitEnterFullscreen&&this.video.srcObject)this.video.webkitEnterFullscreen();else this.status('Tela cheia indisponível neste navegador.');}catch{this.status('Tela cheia indisponível neste navegador.');}};
      this.sel('.sound').onclick=async()=>{this.video.muted=!this.video.muted;this.audioLabel();try{await this.video.play();}catch{this.status('Toque novamente para permitir o áudio.');}};
      this.sel('.pip').onclick=async()=>{try{if(this.doc.pictureInPictureElement===this.video)await this.doc.exitPictureInPicture();else await this.video.requestPictureInPicture();}catch{this.status('Vídeo fora da página indisponível neste navegador.');}};
      let drag=null;const handle=this.sel('.handle');
      handle.addEventListener('pointerdown',e=>{if(e.button!==0||this.doc.fullscreenElement)return;drag={id:e.pointerId,x:e.clientX,y:e.clientY,at:[...this.pos]};try{handle.setPointerCapture(e.pointerId);}catch{}});
      handle.addEventListener('pointermove',e=>{if(drag?.id===e.pointerId)this.place(drag.at[0]+e.clientX-drag.x,drag.at[1]+e.clientY-drag.y);});
      for(const ev of ['pointerup','pointercancel','lostpointercapture'])handle.addEventListener(ev,()=>{drag=null;});
      handle.onkeydown=e=>{const d={ArrowLeft:[-16,0],ArrowRight:[16,0],ArrowUp:[0,-16],ArrowDown:[0,16]}[e.key];if(d&&!this.doc.fullscreenElement){e.preventDefault();this.place(this.pos[0]+d[0],this.pos[1]+d[1]);}};
      if(onChat){
        const chat=this.sel('.chat'),form=this.sel('.composer'),file=this.sel('.file'),input=this.sel('input[type=text]'),send=form.querySelector('[type=submit]'),anexo=this.sel('.anexo');
        chat.hidden=false;chat.onclick=()=>{form.hidden=!form.hidden;chat.setAttribute('aria-expanded',String(!form.hidden));if(!form.hidden)input.focus();this.resize();};
        this.sel('.anexar').onclick=()=>file.click();
        file.onchange=()=>{anexo.textContent=file.files[0]?.name||'';};
        form.onsubmit=async e=>{e.preventDefault();const text=input.value.trim(),attach=file.files[0]||null;if(send.disabled||(!text&&!attach))return;send.disabled=true;
          try{await onChat({text,file:attach});input.value='';file.value='';anexo.textContent='';this.status('Mensagem enviada.');}
          catch{this.status('Não enviou. Tente novamente.');}finally{send.disabled=false;}
        };
      }
      doc.body.append(host);
    }
    open(){this.savedFocus=this.doc.activeElement;this.host.hidden=false;this.resize();}
    status(s){this.sel('.status').textContent=s;}
    place(x,y){
      if(this.destroyed)return;
      const win=this.win;
      if(this.dedicated){this.host.style.width='100vw';this.host.style.left='0';this.host.style.top='0';return;}
      if(this.getBounds&&this.proteger){
        const a=this.getBounds();
        const r=a?{left:Math.max(8,a.left+4),top:Math.max(8,a.top+4),right:Math.min(win.innerWidth-8,a.right-4),bottom:Math.min(win.innerHeight-8,a.bottom-4)}:null;
        const w=r?r.right-r.left:0,h=r?r.bottom-r.top:0;
        const cabe=w>=210&&h>=132;
        this.host.style.visibility=cabe?'visible':'hidden';
        if(!cabe){if(!this.fallbackShown){this.fallbackShown=true;this.onBoundsUnavailable(true);}return;}
        if(this.fallbackShown){this.fallbackShown=false;this.onBoundsUnavailable(false);}
        this.host.style.width=Math.min(w,this.mini?222:375)+'px';
        this.panel.style.maxHeight=h+'px';
        this.host.style.setProperty('--mrg-media-limit',Math.max(34,h-105)+'px');
        const p=this.panel.getBoundingClientRect();
        this.pos=fitInside(x,y,Math.min(w,p.width),Math.min(h,p.height),r);
      }else{
        const b=this.panel.getBoundingClientRect();
        this.pos=fit(x,y,b.width,b.height,win.innerWidth,win.innerHeight);
      }
      this.host.style.left=this.pos[0]+'px';this.host.style.top=this.pos[1]+'px';
    }
    setProtection(on){
      if(!this.getBounds)return;
      this.proteger=!!on;this.host.toggleAttribute('data-protegido',this.proteger);
      if(!this.proteger){
        this.panel.style.maxHeight='';this.host.style.visibility='visible';this.host.style.width='min(350px,calc(100vw - 16px))';
        if(this.fallbackShown){this.fallbackShown=false;this.onBoundsUnavailable(false);}
      }
      this.resize();
    }
    setMini(on){
      if((this.root.fullscreenElement===this.panel||this.doc.fullscreenElement===this.host))this.doc.exitFullscreen?.().catch(()=>{});
      this.mini=!!on;this.host.toggleAttribute('data-mini',this.mini);
      this.host.style.width=this.mini?'min(222px,46vw)':'min(570px,calc(100vw - 16px))';
      this.panel.style.width='100%';this.sel('.size').textContent=this.mini?'▣':'▁';
      this.sel('.size').setAttribute('aria-label',this.mini?'Restaurar live':'Minimizar live');this.resize();
    }
    audioLabel(){this.sel('.sound').textContent=this.video.muted?'Ativar som':'Silenciar';}
    setStream(stream){
      this.video.srcObject=stream||null;const hasVideo=!!stream?.getVideoTracks?.().length;
      this.video.hidden=!hasVideo;this.sel('.empty').hidden=hasVideo;
      this.sel('.sound').hidden=!stream?.getAudioTracks?.().length;
      this.sel('.pip').hidden=!(hasVideo&&this.doc.pictureInPictureEnabled&&this.video.requestPictureInPicture);
      if(stream)this.video.play().catch(()=>this.status('Toque no som ou no vídeo para iniciar.'));
      this.audioLabel();this.resize();
    }
    destroy(){
      if(this.destroyed)return;this.destroyed=true;
      this.win.removeEventListener('resize',this.resize);this.win.removeEventListener('scroll',this.resize,true);this.observer?.disconnect();
      if(this.doc.pictureInPictureElement===this.video)this.doc.exitPictureInPicture?.().catch(()=>{});
      if((this.root.fullscreenElement===this.panel||this.doc.fullscreenElement===this.host))this.doc.exitFullscreen?.().catch(()=>{});
      this.video.pause();this.video.srcObject=null;
      this.host.remove();this.savedFocus?.focus?.();this.onClose();
    }
  }
  Object.defineProperty(window,'MRGLiveWindow',{value:MRGLiveWindow,configurable:true});
})();
