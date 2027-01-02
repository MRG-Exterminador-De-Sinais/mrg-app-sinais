/* Editor de mensagens expansível, comum a todos os tipos de conversa. */
(() => {
 'use strict';
 const $=id=>document.getElementById(id);
 const rows=[
  {key:'grupo',field:$('fala'),form:$('env'),box:$('compose'),stream:$('stream'),thread:$('fio')},
  {key:'direto',field:$('directFala'),form:$('directEnv'),box:$('directCompose'),stream:$('directStream'),thread:$('directFio')},
  {key:'sala',field:$('mrgSalaTexto'),form:$('mrgSalaEnviar'),box:$('mrgSalaTexto')?.parentElement,stream:$('mrgSalaMensagens'),thread:$('mrgSala')}
 ].filter(x=>x.field&&x.form&&x.box&&x.stream&&x.thread);
 const style=document.createElement('style');
 style.textContent=`
 :is(#fala,#directFala,#mrgSalaTexto){resize:none;min-height:42px;max-height:none;overflow-y:auto;line-height:1.35;white-space:pre-wrap;overflow-wrap:anywhere;box-sizing:border-box}
 #mrgSalaTexto{border-radius:20px;margin:0}
 :is(#compose,#directCompose)>textarea{min-width:0;flex:1 1 0;width:0}
 @media(max-width:750px){
  body[data-mrg-compose-fit]{overflow:hidden}
  body[data-mrg-compose-fit] main{position:fixed;inset-inline:0;top:var(--mrg-compose-top,0px);height:var(--mrg-compose-vh,100dvh);min-height:0;max-height:none;display:flex;flex-direction:column;overflow:hidden;padding:max(4px,env(safe-area-inset-top)) max(6px,env(safe-area-inset-right)) max(4px,env(safe-area-inset-bottom)) max(6px,env(safe-area-inset-left))}
  body[data-mrg-compose-fit] main>header,body[data-mrg-compose-fit] #piloto,body[data-mrg-compose-fit] #equipe{display:none}
  body[data-mrg-compose-fit] #com:not([hidden]){display:flex;flex-direction:column;flex:1;min-height:0;overflow:hidden}
  body[data-mrg-compose-fit] #comBarra{flex:none;padding:3px 2px 5px}
  body[data-mrg-compose-fit="grupo"] #fio:not([hidden]),body[data-mrg-compose-fit="direto"] #privDireto:not([hidden]),body[data-mrg-compose-fit="direto"] #directFio:not([hidden]),body[data-mrg-compose-fit="sala"] #mrgSala:not([hidden]){display:flex;flex-direction:column;flex:1 1 auto;min-height:0;overflow:hidden;margin:0;padding:4px 6px 2px}
  body[data-mrg-compose-fit="direto"] #privDireto>.mrg-cab-conversas,body[data-mrg-compose-fit="direto"] #comBarra{display:none}
  body[data-mrg-compose-fit="direto"][data-mrg-compose-typing]:has(#directCompose[data-mrg-compose-wide]) #directEncerrar{display:none!important}
  body[data-mrg-compose-fit="direto"] #directFio{padding:0}
  body[data-mrg-compose-fit] :is(#stream,#directStream,#mrgSalaMensagens){flex:1 1 0;min-height:0;max-height:none;overflow-y:auto;overflow-x:hidden;overscroll-behavior:contain}
  body[data-mrg-compose-fit] :is(#env,#directEnv,#mrgSalaEnviar){flex:0 0 auto;margin:3px 0 0;padding:3px 0}
  body[data-mrg-compose-fit] #directFio>button{flex:none}
  :is(#compose,#directCompose,#mrgSalaEnviar>div)[data-mrg-compose-wide]{display:flex;flex-wrap:wrap;align-items:flex-end;gap:5px}
  :is(#compose,#directCompose,#mrgSalaEnviar>div)[data-mrg-compose-wide]>textarea{order:-1;flex:1 0 100%;width:100%;max-width:100%;border-radius:16px}
  :is(#compose,#directCompose)[data-mrg-compose-wide]>button:last-child{margin-left:auto}
  body[data-mrg-compose-typing] :is(#env,#directEnv):has([data-mrg-compose-wide])>.emojiRapidos{display:none!important}
  body[data-mrg-compose-fit="direto"] #directEncerrar:not([hidden]){margin:2px 0 0}
 }
 `;
 document.head.append(style);
 const mobile=matchMedia('(max-width:750px)');
 let raf=0,lastActive=null;
 const visible=el=>el&&!el.hidden&&!!el.getClientRects().length;
 function refresh(){
  if(raf)return;
  raf=requestAnimationFrame(resize);
 }
 function resize(){
  raf=0;
  const active=rows.find(r=>visible(r.field)&&visible(r.form)&&visible(r.thread));
  const vv=window.visualViewport,scale=vv?.scale??1,fit=mobile.matches&&Math.abs(scale-1)<.025;
  const vh=fit?Math.round(vv?.height||innerHeight):innerHeight;
  const body=document.body,root=document.documentElement;
  root.style.setProperty('--mrg-compose-vh',vh+'px');
  root.style.setProperty('--mrg-compose-top',Math.max(0,Math.round(vv?.offsetTop||0))+'px');
  if(active&&fit)body.dataset.mrgComposeFit=active.key;else delete body.dataset.mrgComposeFit;
  const typing=active&&document.activeElement===active.field;
  body.toggleAttribute('data-mrg-compose-typing',!!typing);
  if(!active){
   if(lastActive){lastActive.box.removeAttribute('data-mrg-compose-wide');lastActive.field.style.removeProperty('height');lastActive.field.style.removeProperty('max-height');}
   lastActive=null;return;
  }
  if(lastActive&&lastActive!==active){lastActive.box.removeAttribute('data-mrg-compose-wide');lastActive.field.style.removeProperty('height');lastActive.field.style.removeProperty('max-height');}
  lastActive=active;
  const {field,box,stream}=active;
  const scroll=stream.scrollTop,atEnd=stream.scrollHeight-stream.clientHeight-scroll<80;
  const focus=field===document.activeElement,selectionEnd=field.selectionEnd,oldScroll=field.scrollTop;
  const wasWide=box.hasAttribute('data-mrg-compose-wide')&&mobile.matches;
  // Keep the large field stable while editing, but collapse immediately when cleared.
  field.style.height='auto';field.style.maxHeight='none';
  const text=field.value,lines=field.scrollHeight;
  const wide=mobile.matches&&!!text&&(text.includes('\n')||text.length>55||(!wasWide&&lines>72)||(wasWide&&text.length>25));
  box.toggleAttribute('data-mrg-compose-wide',wide);
  // A keyboard-safe limit uses space already belonging to the thread, not the full screen behind the keyboard.
  const styleNow=getComputedStyle(field),border=parseFloat(styleNow.borderTopWidth||0)+parseFloat(styleNow.borderBottomWidth||0);
  const available=fit?Math.max(42,stream.clientHeight+field.offsetHeight-48):Math.max(42,Math.floor(vh*.56));
  const cap=Math.max(42,Math.min(available,Math.floor(vh*(fit ? .80 : .56)),fit?540:390));
  field.style.maxHeight=cap+'px';
  const needed=Math.ceil(field.scrollHeight+border);
  field.style.height=Math.max(42,Math.min(needed,cap))+'px';
  field.style.overflowY=needed>cap?'auto':'hidden';
  // Preserve reading position when the editor grows; follow the bottom only if it was already there.
  if(atEnd)stream.scrollTop=stream.scrollHeight;else stream.scrollTop=scroll;
  if(focus&&needed>cap)field.scrollTop=selectionEnd===text.length?field.scrollHeight:oldScroll;
 }
 for(const r of rows){r.field.addEventListener('input',refresh);r.field.addEventListener('focus',refresh);r.field.addEventListener('blur',refresh);}
 const ob=new MutationObserver(refresh);
 // Observe only navigation/visibility flags, never the message list or changing style attributes.
 const nodes=new Set([$('com'),$('privDireto'),$('emGrupoPainel'),$('emDiretoPainel'),$('audioRascunho'),$('removerMidia'),$('mrgMencoesSugestoes'),...rows.flatMap(r=>[r.field,r.form,r.thread])].filter(Boolean));
 for(const n of nodes)ob.observe(n,{attributes:true,attributeFilter:['hidden']});
 window.addEventListener('resize',refresh,{passive:true});window.visualViewport?.addEventListener('resize',refresh,{passive:true});window.visualViewport?.addEventListener('scroll',refresh,{passive:true});
 mobile.addEventListener?.('change',refresh);
 window.mrgChatComposer={refresh};refresh();
})();
