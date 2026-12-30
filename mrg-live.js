/* Piloto MRG: o servidor decide público e papel. Não inicia captação automaticamente. */
(()=>{
'use strict';
const comunidade=!!document.getElementById('convLista');
const cliente=comunidade?chat:db;
const make=(tag,txt='')=>{const e=document.createElement(tag);e.textContent=txt;return e};
const box=make('div'),root=box.attachShadow({mode:'open'});
box.hidden=true;
if(comunidade)document.getElementById('convLista').prepend(box);
else document.body.append(box);
root.innerHTML=`<style>
:host{display:block;font:14px system-ui;color:#eff8ff;max-width:100%;pointer-events:auto}
:host([hidden]),[hidden]{display:none!important}
nav{display:flex;flex-wrap:wrap;align-items:center;gap:5px;background:#122838;border:1px solid #28556a;padding:7px;border-radius:14px;margin:5px 0}
button,input,select{font:inherit;color:#fff;background:#1e4259;padding:9px;border:1px solid #43728d;border-radius:10px;max-width:100%;box-sizing:border-box}
button{cursor:pointer;font-weight:650}
button.join{background:#137553}button.stop{background:#832e40}
small{flex-basis:100%;overflow-wrap:anywhere}
dialog{width:min(85vw,370px);background:#122838;color:#eff8ff;border:1px solid #467584;border-radius:16px}
dialog::backdrop{background:#020a13aa}form,label{display:grid;gap:9px}
</style><nav></nav><dialog><form><strong>Marcar live</strong>
<label>Título<input name="titulo" required minlength="2" maxlength="72"></label>
<label>Data e hora de Brasília<input name="quando" type="datetime-local" required></label>
<label>Público<select name="publico"><option value="livre">FREE · Grupo Livre</option><option value="pro">PRO e ELITE</option><option value="elite">ELITE</option></select></label>
<small>Somente perfis liberados para o piloto. Até 60 minutos. Comentários ficam no grupo selecionado.</small>
<output></output><button>Agendar</button><button type="button">Cancelar</button></form></dialog>`;
const nav=root.querySelector('nav'),dialog=root.querySelector('dialog'),form=root.querySelector('form');
const status=make('small');status.setAttribute('role','status');
const say=t=>{status.textContent=t;if(!status.isConnected)nav.append(status)};
const btn=(label,fn,target=nav,css='')=>{
 const b=make('button',label);b.type='button';b.className=css;target.append(b);
 b.onclick=async()=>{b.disabled=true;try{await fn(b)}catch(e){(session?.ui?x=>session.ui.status(x):say)(e.publicMessage||'Ação indisponível. Confira a conexão e as permissões.')}finally{b.disabled=false}};
 return b;
};
let current={},session,clock=0,started=false,loading,seq=0,user='',timer,alerted='',attempted=false;
function preparar(e){
 if(!comunidade||window.top!==window||!desktop()||!e.gestor||e.aberta||session||root.querySelector('#preparo'))return;
 const d=make('dialog'),video=make('video'),info=make('p','Prévia apenas neste PC. Ao abrir a live, ligue novamente os dispositivos que deseja compartilhar.'),meter=make('meter');
 d.id='preparo';root.append(d);
 video.muted=true;video.playsInline=true;video.style.cssText='width:100%;max-height:40vh';video.hidden=meter.hidden=true;
 d.append(make('strong','Preparação privada'),info,video,meter);
 let stream,ctx,frame,rev=0;
 function stop(){
  rev++;cancelAnimationFrame(frame);stream?.getTracks().forEach(t=>t.stop());stream=null;
  ctx?.close().catch(()=>{});ctx=null;video.srcObject=null;video.hidden=meter.hidden=true;
 }
 function close(){stop();window.removeEventListener('pagehide',close);d.remove()}
 async function test(mode){
  stop();const id=rev;
  try{
   const m=navigator.mediaDevices;
   const s=await (mode==='tela'?m.getDisplayMedia({video:true,audio:false}):m.getUserMedia({video:mode==='câmera',audio:mode==='microfone'}));
   if(id!==rev||!d.open){s.getTracks().forEach(t=>t.stop());return}
   stream=s;info.textContent='Teste local de '+mode;
   s.getTracks().forEach(t=>t.onended=()=>{if(id===rev)stop()});
   if(mode==='microfone'){
    ctx=new AudioContext();const a=ctx.createAnalyser();ctx.createMediaStreamSource(s).connect(a);
    meter.hidden=false;const arr=new Uint8Array(a.frequencyBinCount);
    function level(){if(id!==rev)return;a.getByteFrequencyData(arr);meter.value=Math.max(...arr)/255;frame=requestAnimationFrame(level)}
    level();
   }else{video.hidden=false;video.srcObject=s;await video.play()}
  }catch{if(id===rev){stop();info.textContent='Teste cancelado ou dispositivo indisponível.'}}
 }
 for(const mode of ['câmera','microfone','tela'])btn('Testar '+mode,()=>test(mode),d);
 btn('Parar teste',stop,d);btn('Voltar',close,d);
 btn('Abrir para o público',async()=>{
  close();
  if(!current.gestor||current.codigo!==e.codigo||current.aberta||session)return;
  const s=await live('iniciar',{codigo:e.codigo});current=s;render();await join(s);
 },d,'join');
 d.onclose=close;d.oncancel=close;window.addEventListener('pagehide',close);d.showModal();
}
const desktop=()=>!(/Android|iPhone|iPad|iPod/i.test(navigator.userAgent)||navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1);
const active=()=>comunidade?ativo&&grupo&&!entradaSuporte:mrgLogado&&[3,4].includes(MRG_PAGINA_ATUAL)&&MRG_ACESSO?.carregado&&MRG_ACESSO['pagina_'+MRG_PAGINA_ATUAL]===true;
const rpc=async(name,args)=>{const {data,error}=await cliente.rpc(name,args);if(error)throw error;return data};
const live=(acao,dados={})=>rpc('mrg_live_v1',{acao,dados});
const liveLink=id=>location.origin+'/comunidade.html?live='+encodeURIComponent(id);
const liveLinkFallback=id=>'https://mrg-app-sinais.vercel.app/comunidade.html?live='+encodeURIComponent(id);
const pcApp=()=>typeof mrgPCInstalado!=='undefined'&&mrgPCInstalado;
const api=async(acao,codigo,alvo,extra={})=>{
 const {data}=await cliente.auth.getSession();
 if(!data.session||data.session.user.id!==user)throw Error();
 const r=await fetch('/api/mrg-live',{method:'POST',cache:'no-store',credentials:'omit',mode:'cors',redirect:'error',referrerPolicy:'strict-origin',signal:AbortSignal.timeout(12000),
 headers:{'X-MRG-Live':'1',Authorization:'Bearer '+data.session.access_token,'Content-Type':'application/json'},body:JSON.stringify({acao,codigo,alvo,...extra})});
 const j=await r.json();if(!r.ok)throw {publicMessage:j.error};return j;
};
const dateFmt=new Intl.DateTimeFormat('pt-BR',{day:'2-digit',month:'2-digit',year:'numeric',hour:'2-digit',minute:'2-digit',timeZone:'America/Sao_Paulo'});
function notify(e){
 if(!comunidade||!e.codigo||!window.mrgAvisoLivePermitido?.()||window.Notification?.permission!=='granted')return;
 const k=e.codigo+(e.aberta?'-agora':'-agenda');
 if(alerted===k)return;alerted=k;
 try{if(localStorage.getItem('mrg.live.aviso')===k)return;localStorage.setItem('mrg.live.aviso',k)}catch{}
 navigator.serviceWorker?.getRegistration('/comunidade.html').then(r=>{
  if(!r||current.codigo!==e.codigo||!window.mrgAvisoLivePermitido?.())return;
  return r.showNotification('Comunidade MRG',{body:e.aberta?'🔴 Live em andamento':'Live logo mais · '+dateFmt.format(new Date(e.inicio))+' Brasília',tag:'mrg-live-'+e.codigo,data:{live:e.codigo},icon:'/comunidade-chat-192.png'});
 }).catch(()=>{});
}
let okAtual='';
if(!comunidade){
 box.id='mrgFaixaLive';
 const css=make('style',`
 #mrgFaixaLive{position:relative;z-index:2147482000;width:max-content;max-width:100%;margin:0 0 0 max(2px,env(safe-area-inset-left));flex:none}
 html.mrg-a5-p3 #mrgFaixaLive{position:fixed;top:1px;left:0}
 html.mrg-a5-p3:has(#mrgFaixaLive:not([hidden])) #mrgA5Panel{padding-top:max(17px,env(safe-area-inset-top,0px))!important}
 `);
 document.head.append(css);
 root.append(make('style',`
 nav{display:block;margin:0;padding:0;border:0;border-radius:5px;background:#102d39;font:600 10px/15px system-ui;font-variant-numeric:tabular-nums;white-space:nowrap}
 nav>small:first-child{display:none}
 nav>small,nav>button.join{display:block;font:inherit;line-height:15px;padding:0 4px;border:0;white-space:nowrap}
 nav>small[role=status]:empty{display:none}
 nav>small[role=status]{position:fixed;top:40%;left:8%;width:84%;white-space:normal;background:#122838;font-size:14px;padding:8px}
 .aviso{position:fixed;left:50%;top:max(22px,env(safe-area-inset-top,0px));transform:translateX(-50%);max-height:min(155px,65vh);overflow:auto;width:min(310px,85vw);padding:14px;background:#122838;color:white;border:1px solid #5796a9;border-radius:14px;box-shadow:0 5px 26px #0009;text-align:center;overflow-wrap:anywhere;white-space:normal;font:14px/1.4 system-ui}
 .aviso button{margin-top:10px;width:100%;background:#137553;font-weight:bold}
 `));
}
function faixa(e,title){
 const app=document.getElementById('mrgApp');
 const host=document.documentElement.classList.contains('mrg-a5-p3')?document.body:app||document.body;
 if(box.parentNode!==host||host.firstElementChild!==box)host.prepend(box);
 if(e.aberta)return;
 const key='mrg.live.ok.1:'+user+':'+e.codigo+':'+e.inicio;
 if(okAtual===key)return;
 try{if(localStorage.getItem(key)==='1')return}catch{}
 const aviso=make('section');aviso.className='aviso';aviso.setAttribute('role','dialog');aviso.setAttribute('aria-label','Live logo mais');
 aviso.append(make('strong','Live logo mais'),make('div',title.textContent));
 btn('OK',()=>{okAtual=key;try{localStorage.setItem(key,'1')}catch{}aviso.remove()},aviso);
 nav.append(aviso);
}
function render(){
 const e=current;
 const agendar=e.gestor&&comunidade&&window.top===window;
 nav.replaceChildren();box.hidden=!!session||(!agendar&&!e.codigo);
 if(box.hidden)return;
 if(e.codigo){
  const title=make('small',e.titulo+' · '+e.publico.toUpperCase()+' · '+dateFmt.format(new Date(e.inicio))+' Brasília');nav.append(title);if(!comunidade)faixa(e,title);
  const remaining=Date.parse(e.inicio)-Date.now()-clock;
  if(!e.aberta){
   const n=Math.max(0,Math.ceil(remaining/1000));
   nav.append(make('small','Live logo mais · '+(n?[Math.floor(n/3600),Math.floor(n/60)%60,n%60].map(x=>String(x).padStart(2,'0')).join(':'):'Aguardando o apresentador')));
   if(agendar&&desktop()&&remaining<=300000)btn('Preparar live no PC',()=>preparar(e),nav,'join');
   if(agendar)btn('Cancelar live',async()=>{if(confirm('Cancelar a live agendada?')){await live('encerrar',{codigo:e.codigo});refresh()}});
  }else{
   if(!session)btn('🔴 Live em andamento · Entrar',()=>requestJoin(e),nav,'join');
   if(agendar&&e.apresentador)btn('Encerrar',async()=>{if(confirm('Encerrar para todos?')){await api('encerrar',e.codigo);closeLive();refresh()}},nav,'stop');
  }
  notify(e);
 }else if(agendar)btn('Marcar live',()=>dialog.showModal());
 if(status.textContent)nav.append(status);
}
form.querySelector('[type=button]').onclick=()=>dialog.close();
form.onsubmit=async ev=>{
 ev.preventDefault();if(!comunidade||window.top!==window)return;const f=new FormData(form),send=form.querySelector('button');send.disabled=true;
 try{
  const inicio=new Date(f.get('quando')+':00-03:00').toISOString();
  await live('agendar',{titulo:String(f.get('titulo')).trim(),inicio,publico:f.get('publico')});
  form.reset();dialog.close();await refresh();
 }catch{form.querySelector('output').textContent='Confira data, título, permissão e agenda existente.'}
 finally{send.disabled=false}
};
function clear(){root.querySelector('#entrarMidia')?.close();root.querySelector('#preparo')?.close();seq++;clearTimeout(timer);closeLive();current={};box.hidden=true;dialog.close();form.reset();status.textContent='';started=false;user='';attempted=false;}
async function refresh(){
 const gen=++seq;clearTimeout(timer);
 if(!active()){clear();return}
 started=true;
 try{
  const {data}=await cliente.auth.getSession();
  if(gen!==seq)return;
  if(!data.session){clear();return}
  if(user&&user!==data.session.user.id){clear();return}
  user=data.session.user.id;
  const e=await live('ler');
  if(gen!==seq||!active())return;
  if(e.agora)clock=Date.parse(e.agora)-Date.now();
  if(session&&(!e.aberta||session.codigo!==e.codigo||session.id!==e.id||session.host!==e.apresentador))closeLive();
  if(!e.gestor||current.codigo!==e.codigo||e.aberta)root.querySelector('#preparo')?.close();
  if(!e.aberta||current.codigo!==e.codigo)root.querySelector('#entrarMidia')?.close();
  current=e;render();
  if(session){
   session.people();
   if(session.host&&!session.modBusy&&!session.review){
    const s=session;s.review=api('revisar',e.codigo).catch(()=>s.ui.status('Revise a conexão.')).finally(()=>{s.review=null});
   }
  }
  if(comunidade&&e.aberta&&!attempted&&new URLSearchParams(location.search).get('live')===e.codigo){attempted=true;requestJoin(e).catch(()=>say('Toque em Entrar para conectar.'))}
 }catch(err){
  if(gen!==seq)return;
  closeLive();current={};box.hidden=true;
  if(err.code==='42501')return;
 }
 if(gen===seq)timer=setTimeout(refresh,session?12000:30000);
}
setInterval(()=>{
 try{
  if(!active()){if(started)clear();return}
  if(!started&&!document.hidden){refresh();return}
  if(current.aberta&&Date.parse(current.fim)<=Date.now()+clock){clear();return}
  if(!document.hidden&&current.codigo&&!current.aberta){
   const line=nav.querySelectorAll('small')[1];
   if(line){const n=Math.max(0,Math.ceil((Date.parse(current.inicio)-Date.now()-clock)/1000));
    line.textContent='Live logo mais · '+(n?[Math.floor(n/3600),Math.floor(n/60)%60,n%60].map(x=>String(x).padStart(2,'0')).join(':'):'Aguardando o apresentador');}
  }
 }catch{clear()}
},1000);
cliente.auth.onAuthStateChange((event,s)=>{if(event==='SIGNED_OUT'||user&&s?.user?.id!==user)clear()});
window.addEventListener('pagehide',clear);
document.addEventListener('visibilitychange',()=>{if(!document.hidden&&active())refresh()});
if(comunidade)navigator.serviceWorker?.addEventListener('message',async ev=>{
 const id=ev.data?.mrgLive;
 if(!id||!active())return;
 await refresh();
 if(current.codigo===id&&current.aberta)await requestJoin(current);
});
const loadScript=src=>new Promise((resolve,reject)=>{const s=make('script');s.src=src;s.onload=resolve;s.onerror=reject;document.head.append(s)});
function closeLive(){const old=session;if(old){session=null;old.closed=true;clearInterval(old.poll);old.dispose?.();old.ui.destroy();old.room.disconnect(true).catch(()=>{});}}
function bounds(){
 const games=[...document.querySelectorAll('.game-area, #viewAviator')].map(e=>e.getBoundingClientRect()).filter(r=>r.height>60&&r.width>100&&r.bottom>0&&r.top<innerHeight);
 const top=Math.min(innerHeight,...games.map(g=>g.top)),bottom=Math.max(0,...games.map(g=>g.bottom));
 return {left:0,right:innerWidth,top:top>=innerHeight-bottom?0:bottom,bottom:top>=innerHeight-bottom?top:innerHeight};
}
const MIC_SOURCE=2,CAM_SOURCE=1;
const permits=(p,source)=>!!p.permissions?.canPublish&&p.permissions.canPublishSources?.includes(source);
async function requestJoin(e){
 if(e.apresentador)return join(e);
 if(session||!e.aberta||current.codigo!==e.codigo||root.querySelector('#entrarMidia'))return;
 const d=make('dialog'),form=make('form'),mic=make('input'),cam=make('input');
 d.id='entrarMidia';root.append(d);d.append(form);
 form.append(make('strong','Entrar na live'),make('p','Escolha como deseja entrar. Sua câmera e seu microfone serão compartilhados somente se você autorizar.'));
 function option(input,label){
  input.type='checkbox';input.checked=true;
  const l=make('label');l.style.cssText='display:flex;align-items:center;gap:8px';l.append(input,make('span',label));form.append(l);
 }
 option(mic,'Ligar meu microfone');option(cam,'Ligar minha câmera');
 const close=()=>{if(d.isConnected)d.remove()};
 d.onclose=close;d.oncancel=close;
 form.onsubmit=async ev=>{ev.preventDefault();const media={mic:mic.checked,cam:cam.checked};d.close();close();await join(e,media)};
 form.append(make('button','Entrar na live'));
 btn('Entrar somente para assistir',async()=>{d.close();close();await join(e)},form);
 btn('Cancelar',()=>{d.close();close()},form);
 d.showModal();
}
async function join(e,media={}){
 if(session||!e.aberta||current.codigo!==e.codigo)return;
 if(e.apresentador&&(!comunidade||window.top!==window)){say('Abra a Comunidade independente no PC para apresentar.');return}
 if(e.apresentador&&!desktop()){say('Abra no PC para apresentar.');return}
 status.textContent='Conectando…';
 try{
  loading??=Promise.all([window.MRGLiveWindow||loadScript('/mrg-live-window.js'),window.LivekitClient||loadScript('/livekit-client.umd.js')]);
  await loading;
  const {url,token}=await api('entrar',e.codigo);
  if(!active()||session||current.codigo!==e.codigo)return;
  const {Room,RoomEvent:R,Track:T}=window.LivekitClient;
  const room=new Room({adaptiveStream:true,dynacast:true,stopLocalTrackOnUnpublish:true});
  const ui=new MRGLiveWindow({title:e.titulo,getBounds:comunidade?null:bounds,permitirMoverLivre:!comunidade,
   onBoundsUnavailable:flag=>{if(flag){say('Sem espaço livre. Abra a Comunidade para assistir.');queueMicrotask(()=>{if(session?.ui===ui){closeLive();render()}})}},
   onClose:()=>{if(session?.ui===ui){closeLive();render()}}});
  const s=session={ui,room,id:e.id,codigo:e.codigo,host:e.apresentador,people:()=>{}};
  setup(s,e,R,T);ui.open();
  if(s.closed)return;
  await room.connect(url,token,{autoSubscribe:true});
  if(s.closed){await room.disconnect(true);return}
  ui.status('Ao vivo');status.textContent='';s.people();render();refresh();
  if(!s.host&&(media.mic||media.cam))await s.startMedia(media);
 }catch(err){closeLive();loading=null;render();if(err.publicMessage==='Origem indisponível'){
   say('Origem recusada. Abra a Comunidade no Safari ou Chrome e entre com sua conta.');
   const a=make('a','Abrir a live no endereço oficial');a.href=liveLinkFallback(e.codigo);a.style.color='#9ee8ff';nav.append(a);
  }else say(err.publicMessage||'Conexão indisponível. Toque para tentar novamente.')}
}
function setup(s,e,R,T){
 const {room,ui,host,codigo}=s,me=room.localParticipant;
 const style=make('style',`
 .tools,.more{display:flex;gap:4px;flex-wrap:wrap;padding:5px;background:#152f3d}
 .tools button,.more button{font-size:12px;min-height:32px}
 .tools .mrg-mic-viewer{background:#137553;font-weight:750}
 .tools .mrg-mic-viewer[aria-pressed=true]{background:#832e40}
 .more{max-height:33dvh;overflow:auto;display:block;flex:none}
 .more form{display:flex;gap:4px}.more input{min-width:0;flex:1;color:white;background:#0c1927;border:1px solid #628396;border-radius:7px;padding:6px}
 .people>div,.lines p{overflow-wrap:anywhere;margin:5px 0}
 .lines{max-height:17dvh;overflow:auto}.people>div{display:flex;align-items:center;gap:4px;flex-wrap:wrap}
 .thumbs{display:flex;gap:4px;overflow:auto;flex:none}
 .thumbs video,.panel:fullscreen .thumbs video{width:78px;height:56px;object-fit:cover;border-radius:7px}
 :host([data-mini]) .tools,:host([data-mini]) .more,:host([data-mini]) .thumbs{display:none}
 .screen{flex:none}
 @media(max-width:530px){.screen video{max-height:min(26dvh,130px)}.tools button{min-height:30px}.more{max-height:28dvh}.panel header{flex:none}}
 :host([data-protegido]) .screen video{max-height:min(130px,var(--mrg-media-limit,110px))}
 .tools{flex:none}
 .panel:fullscreen .screen{flex:1}.panel:fullscreen .screen video{max-height:100%}
 `);ui.root.append(style);
 const tools=make('div'),more=make('div'),thumbs=make('div'),people=make('div'),comments=make('div'),lines=make('div'),audios=make('div');
 tools.className='tools';more.className='more';thumbs.className='thumbs';people.className='people';lines.className='lines';
 more.hidden=comments.hidden=people.hidden=true;more.append(people,comments);
 ui.panel.append(thumbs,tools,more,audios);
 let raised=false,screen;
 const micAllowed=()=>host||permits(me,MIC_SOURCE),camAllowed=()=>host||permits(me,CAM_SOURCE);
 async function moderate(id,midia,permitir){
  if(s.modBusy)return;
  s.modBusy=true;
  try{
   if(s.review)await s.review;
   await api('midia',codigo,id,{midia,permitir});
   ui.status((midia==='mic'?'Microfone':'Câmera')+(id==='todos'?' dos associados':' do associado')+(permitir?' liberado(a). Cada associado pode ligar.':' bloqueado(a).'));
   refresh();
  }finally{s.modBusy=false;draw()}
 }
 const draw=()=>{
  if(s.closed)return;
  const list=[me,...room.remoteParticipants.values()];
  people.replaceChildren();count.textContent='Online · '+list.length;
  for(const v of list){
   const row=make('div'),requesting=current.autorizados?.some(x=>x.id===v.identity&&x.mao);
   row.append(make('span',(requesting?'✋ ':'')+(v.name||'Associado')+(v===me?' · você':'')+(speaker===v?' · falando':'')+(host&&v!==me?(permits(v,MIC_SOURCE)?(v.isMicrophoneEnabled?' · microfone ligado':' · microfone liberado'):' · microfone bloqueado')+(permits(v,CAM_SOURCE)?(v.isCameraEnabled?' · câmera ligada':' · câmera liberada'):' · câmera bloqueada'):'')));
   if(host&&v!==me){
    const mic=permits(v,MIC_SOURCE),cam=permits(v,CAM_SOURCE);
    btn(mic?'Bloquear microfone':'Liberar microfone',()=>moderate(v.identity,'mic',!mic),row).disabled=!!s.modBusy;
    btn(cam?'Bloquear câmera':'Liberar câmera',()=>moderate(v.identity,'cam',!cam),row).disabled=!!s.modBusy;
   }
   people.append(row);
  }
  const allowed=micAllowed();
  mic.hidden=false;cam.hidden=false;cam.disabled=!camAllowed();
  mic.textContent=allowed?(me.isMicrophoneEnabled?'🎙 Desligar microfone':'🎙 Ligar microfone'):(raised?'✋ Aguardando liberação · cancelar':'🎙 Pedir para falar');
  mic.setAttribute('aria-pressed',String(allowed&&me.isMicrophoneEnabled));
  mic.title=allowed?'Liga ou desliga seu microfone':raised?'Cancelar pedido de fala':'Solicitar ao apresentador permissão para falar';
  cam.textContent=!camAllowed()?'Câmera bloqueada':me.isCameraEnabled?'Desligar câmera':'Ligar câmera';
  if(screen)screen.textContent=me.isScreenShareEnabled?'Parar tela':'Compartilhar tela';
 };
 const open=panel=>{const hide=!more.hidden&&!panel.hidden;more.hidden=hide;people.hidden=hide||panel!==people;comments.hidden=hide||panel!==comments;ui.resize()};
 const count=btn('Online',()=>{draw();open(people)},tools);
 const mic=btn('🎙 Ligar microfone',async()=>{
  if(!micAllowed()){
   const pedir=!raised;
   await live('mao',{codigo,pedir});
   // Solicitar a palavra não ativa o microfone nem altera a reprodução.
   raised=pedir&&!micAllowed();
   ui.status(micAllowed()?'Palavra liberada. Toque em Ligar microfone.':raised?'Pedido enviado. Aguarde a liberação do apresentador.':'Pedido de fala cancelado.');
   draw();return;
  }
  const enable=!me.isMicrophoneEnabled;
  try{
   await me.setMicrophoneEnabled(enable);
   if(!micAllowed())await me.setMicrophoneEnabled(false);
   ui.status(me.isMicrophoneEnabled?'Microfone ligado. Você pode falar.':enable?'Microfone sem publicação. Confira a entrada.':'Microfone desligado.');
  }catch(err){
   const reason={
    NotAllowedError:'Permita o microfone no navegador e no sistema.',
    NotFoundError:'Sem microfone. Na VPS, confira o redirecionamento de áudio.',
    NotReadableError:'Entrada ocupada ou indisponível. Confira o dispositivo.',
    OverconstrainedError:'Escolha outra entrada de áudio.',
    SecurityError:'A política do navegador bloqueou o microfone.'
   }[err?.name];
   ui.status(!enable?'Falha ao desligar. Confira o microfone.':reason||'Falha no microfone. Verifique entrada e permissão para falar.');
  }finally{draw()}
 },tools);
 if(!host)mic.classList.add('mrg-mic-viewer');
 const cam=btn('Ligar câmera',async()=>{
  if(!camAllowed())return;
  try{await me.setCameraEnabled(!me.isCameraEnabled);if(!camAllowed())await me.setCameraEnabled(false)}
  catch{ui.status('Não foi possível ligar a câmera. Confira a permissão e o dispositivo.')}finally{draw()}
 },tools);
 s.startMedia=async media=>{
  const failures=[];
  if(s.closed)return;
  if(media.mic&&micAllowed()){
   try{await me.setMicrophoneEnabled(true);if(s.closed||!micAllowed())await me.setMicrophoneEnabled(false)}catch{failures.push('microfone')}
  }
  if(!s.closed&&media.cam&&camAllowed()){
   try{await me.setCameraEnabled(true);if(s.closed||!camAllowed())await me.setCameraEnabled(false)}catch{failures.push('câmera')}
  }
  if(!s.closed){draw();ui.status(failures.length?'Não foi possível ligar: '+failures.join(' e ')+'. Confira as permissões.':media.mic&&!micAllowed()||media.cam&&!camAllowed()?'O apresentador limitou câmera ou microfone.':'Ao vivo')}
 };
 if(host){
  const help=make('div');help.hidden=true;help.style.cssText='flex-basis:100%;padding:4px';
  const link=make('input');link.type='text';link.readOnly=true;link.value=liveLink(codigo);
  link.setAttribute('aria-label','Endereço da live');link.onclick=()=>link.select();
  help.append(make('small','Cole no Chrome do PC. Use a mesma conta. Feche a janela flutuante antes de entrar pelo navegador, sem encerrar a live.'),link);
  btn('Copiar link da live',async()=>{
   try{await (window.MRGCopy?window.MRGCopy.writeText(link.value,"Link da live copiado com sucesso"):navigator.clipboard.writeText(link.value));ui.status('Link copiado. Cole no Chrome.')}
   catch{link.focus();link.select();ui.status('Use Ctrl+C para copiar o link.')}
  },help);
  const external=btn('Abrir live no navegador',()=>{
   external.hidden=true;help.hidden=false;ui.resize();
   if(!pcApp())window.open(link.value,'_blank','noopener,noreferrer');
   else{link.focus();link.select();ui.status('Copie o endereço para o Chrome.')}
  },tools);
  if(pcApp())external.textContent='Usar Chrome para transmitir';
  external.hidden=true;tools.append(help);
  btn('Voltar',()=>{help.hidden=true;external.hidden=false;screen.focus();ui.status('Ao vivo');ui.resize()},help);
  screen=btn('Compartilhar tela',async()=>{
   help.hidden=true;external.hidden=true;ui.resize();
   const enable=!me.isScreenShareEnabled;
   try{
    if(enable){
     const policy=document.permissionsPolicy||document.featurePolicy;
     if(!navigator.mediaDevices?.getDisplayMedia||policy?.allowsFeature?.('display-capture')===false){
      external.hidden=false;ui.status('Captura indisponível neste app. Use o Chrome do PC.');return;
     }
    }
    await me.setScreenShareEnabled(enable,{audio:true,resolution:{width:1280,height:720,frameRate:15}},{screenShareEncoding:{maxBitrate:1500000,maxFramerate:15}});
    if(enable&&me.isScreenShareEnabled){
     const pub=me.getTrackPublication(T.Source.ScreenShareAudio);
     ui.status(pub?.track&&!pub.isMuted?'Faixa de áudio da tela publicada.':'Tela sem áudio. Pare e escolha uma aba com “Compartilhar áudio”.');
    }else ui.status(enable?'Compartilhamento indisponível.':'Tela desligada.');
   }catch(err){
    external.hidden=false;
    const message={NotAllowedError:'Seleção cancelada ou captura bloqueada.',NotReadableError:'O sistema bloqueou a leitura da tela.',InvalidStateError:'Volte à janela e clique de novo.',NotSupportedError:'Este app não oferece captura de tela.'}[err?.name];
    ui.status(me.isScreenShareEnabled?'Confira as faixas da tela ou pare e compartilhe novamente.':(message||'Não foi possível iniciar a captura.')+' Tente no Chrome do PC.');
   }finally{draw()}
  },tools);
  btn('Liberar todos os microfones',()=>moderate('todos','mic',true),tools);
  btn('Silenciar todos',()=>moderate('todos','mic',false),tools);
  btn('Liberar todas as câmeras',()=>moderate('todos','cam',true),tools);
  btn('Bloquear todas as câmeras',()=>moderate('todos','cam',false),tools);
  btn('Encerrar live',async()=>{if(confirm('Encerrar a live para todos?')){await api('encerrar',codigo);closeLive();refresh()}},tools);
 }
 const pending=new Set();
 function playbackState(){
  audioButton.hidden=room.canPlaybackAudio&&pending.size===0;
 }
 function playRemote(a){
  return a.play().then(()=>{pending.delete(a);playbackState()},()=>{
   if(!s.closed&&a.isConnected){pending.add(a);playbackState();ui.status(host?'Toque em Ouvir participantes para liberar o áudio.':'Toque em Ouvir live para liberar o áudio. Para falar, use o microfone.')}
  });
 }
 const audioButton=btn(host?'🔊 Ouvir participantes':'🔊 Ouvir live',async b=>{
  const resume=room.startAudio();
  const tracks=Array.from(audios.querySelectorAll('audio'));
  const results=await Promise.allSettled([resume,...tracks.map(playRemote)]);
  playbackState();
  if(results[0].status==='rejected'||!b.hidden){b.hidden=false;ui.status('Som bloqueado. Toque novamente e confira o navegador.')}
  else ui.status(tracks.length?'Reprodução liberada.':host?'Aguardando áudio dos associados.':'Aguardando áudio do apresentador.');
 },tools);
 const visible=btn('Ocultar câmeras',b=>{thumbs.hidden=!thumbs.hidden;b.textContent=thumbs.hidden?'Mostrar câmeras':'Ocultar câmeras'},tools);
 const width=make('input');width.type='range';width.min='210';width.max=String(Math.max(210,innerWidth-20));width.value=String(Math.min(500,innerWidth-24));width.setAttribute('aria-label','Largura da live');width.style.width='85px';width.oninput=()=>{ui.host.style.width=width.value+'px';ui.panel.style.width='100%';ui.resize()};tools.append(width);
 const attached=new Map(), cameras=new Map(), meters=new Map(), stage=ui.sel('.screen');
 stage.style.position='relative';
 const main=ui.sel('.empty'), badge=make('div');
 badge.style.cssText='position:absolute;bottom:4px;right:4px;background:#122439;color:white;max-width:38%;overflow:hidden;border-radius:8px;text-align:center;font-size:12px;pointer-events:none';
 stage.append(badge);
 let speaker=null, deadline=0, context, lastMain, lastBadge;
 const retratos=new Map();
 function fotoDe(p){
  const id=p?.identity;
  if(!id||!(/^[a-f0-9-]{36}$/i).test(id))return '';
  if(!retratos.has(id)){
   retratos.set(id,'');
   live('foto',{codigo,alvo:id}).then(res=>{
    if(s.closed)return;
    const f=typeof res?.foto==='string'&&res.foto.startsWith('/9j/')&&res.foto.length<=120000?res.foto:'';
    if(retratos.get(id)!==f){retratos.set(id,f);paint()}
   }).catch(()=>{});
  }
  return retratos.get(id)||'';
 }
 const presenter=()=>host?me:[...room.remoteParticipants.values()].find(p=>p.permissions?.canPublishSources?.includes(3));
 const trackLive=t=>t&&!t.isMuted&&t.mediaStreamTrack?.readyState!=='ended';
 function portrait(el,p,small){
  const t=cameras.get(p), video=trackLive(t)&&!thumbs.hidden?attached.get(t):null;
  const name=p?.name||(p===me&&host?'Apresentador':'Associado');
  const foto=video?'':fotoDe(p);
  const key=[p,video,name,foto], prev=small?lastBadge:lastMain;
  if(prev&&key.every((x,i)=>prev[i]===x))return;
  if(small)lastBadge=key;else lastMain=key;
  el.replaceChildren();
  if(video){
   video.style.cssText=small?'display:block;width:96px;height:60px;object-fit:cover':'display:block;width:100%;object-fit:contain';
   el.append(video);video.play().catch(()=>{});
  }else if(foto){
   const img=make('img');img.alt='Foto de '+name;img.style.cssText=small?'display:block;width:64px;height:64px;border-radius:50%;object-fit:cover;margin:auto':'display:block;width:min(140px,80%);aspect-ratio:1;border-radius:50%;object-fit:cover;margin:auto';
   img.src='data:image/jpeg;base64,'+foto;
   img.onerror=()=>{if(img.isConnected)img.replaceWith(make('strong',Array.from(name.trim())[0]?.toUpperCase()||'●'))};
   el.append(img);
  }else el.append(make('strong',p?Array.from(name.trim())[0]?.toUpperCase()||'●':'●'));
  el.append(make('div',p?name:'Apresentador'));
 }
 function paint(){
  const h=presenter(), show=speaker&&(!ui.video.hidden||speaker!==h);
  if(ui.video.hidden)portrait(main,h,false);
  else if(lastMain){main.replaceChildren();lastMain=null}
  badge.hidden=!show;
  if(show)portrait(badge,speaker,true);
  else if(lastBadge){badge.replaceChildren();lastBadge=null}
  for(const [p,t] of cameras){
   const v=attached.get(t);
   if(v&&p!==h&&p!==speaker&&v.parentNode!==thumbs){v.style.cssText='';thumbs.append(v)}
  }
 }
 function meter(t,p){
  if(!p||meters.has(t)||t?.source!==T.Source.Microphone||!t.mediaStreamTrack)return;
  try{
   context??=new AudioContext();context.resume().catch(()=>{});
   const src=context.createMediaStreamSource(new MediaStream([t.mediaStreamTrack])), a=context.createAnalyser();
   a.fftSize=1024;src.connect(a);meters.set(t,{p,src,a,data:new Float32Array(a.fftSize)});
  }catch{}
 }
 const wake=()=>context?.resume().catch(()=>{});
 ui.panel.addEventListener('click',wake);
 const timer=setInterval(()=>{
  if(s.closed)return;
  let best=.022,next=null,active=false;
  for(const [t,{p,a,data}] of meters){
   if(!trackLive(t)||t.mediaStreamTrack.muted||!p.permissions?.canPublish)continue;
   if(p===speaker)active=true;
   a.getFloatTimeDomainData(data);
   let sum=0;for(const x of data)sum+=x*x;
   const level=Math.sqrt(sum/data.length);
   if(level>best){best=level;next=p}
  }
  // Quando o analisador local está suspenso/indisponível, usar o evento do SDK
  // somente para microfones publicados e não silenciados, sem capturar áudio de terceiros.
  if(!next&&(!context||context.state!=='running'||!meters.size)){
   const talking=(room.activeSpeakers||[]).find(p=>{
    const pub=p.getTrackPublication?.(T.Source.Microphone);
    return p.permissions?.canPublish&&pub&&!pub.isMuted;
   });
   if(talking)next=talking;
  }
  if(next)deadline=Date.now()+3200;
  const old=speaker;
  speaker=next||(speaker&&Date.now()<deadline&&(active||(!context||context.state!=='running'||!meters.size))?speaker:null);
  if(old!==speaker)draw();
  paint();
 },120);
 function permission(){
  if(s.closed||host)return;
  if(micAllowed())raised=false;
  else me.setMicrophoneEnabled(false).catch(()=>{});
  if(!camAllowed())me.setCameraEnabled(false).catch(()=>{});
  ui.status(micAllowed()?'Microfone liberado. Você pode ligar ou desligar.':'Microfone bloqueado pelo apresentador. Você pode pedir para falar.');
  draw();playbackState();
 }
 const event=window.LivekitClient.ParticipantEvent.ParticipantPermissionsChanged;
 me.on(event,permission);
 s.dispose=()=>{clearInterval(timer);me.off(event,permission);ui.panel.removeEventListener('click',wake);context?.close().catch(()=>{});meters.clear()};
 paint();
 function trackOn(t,pub,p){
  meter(t,p);
  if(!t||attached.has(t)||s.closed)return;
  if(t.source===T.Source.ScreenShare){
   ui.video.hidden=false;ui.sel('.empty').hidden=true;ui.sel('.pip').hidden=!document.pictureInPictureEnabled;
   t.attach(ui.video);ui.video.muted=true;attached.set(t,ui.video);
  }else if(t.kind===T.Kind.Video){
   const v=make('video');v.autoplay=true;v.playsInline=true;v.muted=true;t.attach(v);thumbs.append(v);attached.set(t,v);if(p)cameras.set(p,t);
  }else if(t.kind===T.Kind.Audio&&!t.isLocal){
   const a=t.attach();a.autoplay=true;a.muted=false;audios.append(a);attached.set(t,a);
   playRemote(a);
  }
  ui.resize();
 }
 function off(t){
  meters.get(t)?.src.disconnect();meters.delete(t);
  for(const [p,x] of cameras)if(x===t)cameras.delete(p);
  const v=attached.get(t);if(!v)return;
  pending.delete(v);t.detach(v);attached.delete(t);playbackState();
  if(v!==ui.video)v.remove();else{v.hidden=true;ui.sel('.empty').hidden=false;ui.sel('.pip').hidden=true}
 }
 room.on(R.TrackSubscribed,trackOn).on(R.TrackUnsubscribed,off)
 .on(R.LocalTrackPublished,p=>{if(p.track)trackOn(p.track,p,me);draw()})
 .on(R.LocalTrackUnpublished,p=>{for(const t of [...attached.keys(),...meters.keys()])if(t===p.track||(p.trackSid&&t.sid===p.trackSid))off(t);draw()})
 .on(R.ParticipantPermissionsChanged,draw).on(R.TrackMuted,draw).on(R.TrackUnmuted,draw)
 .on(R.TrackSubscriptionFailed,()=>ui.status('Falha ao receber mídia. Confira a conexão.'))
 .on(R.AudioPlaybackStatusChanged,playbackState)
 .on(R.ParticipantConnected,draw).on(R.ParticipantDisconnected,p=>{for(const [t,m] of meters)if(m.p===p)off(t);if(cameras.has(p))off(cameras.get(p));draw()}).on(R.ActiveSpeakersChanged,draw)
 .on(R.Reconnecting,()=>ui.status('Reconectando…')).on(R.Reconnected,()=>{ui.status('Ao vivo');refresh()})
 .on(R.Disconnected,()=>{if(session===s){closeLive();say('Conexão encerrada.');refresh()}});
 s.people=draw;
 if(e.chat){
  const ctx=e.sala?{tipo:'sala',sala:e.sala}:{canal:'geral'};
  const group=(acao,p={})=>rpc(e.sala?'mrg_comunidade_conversa_v2':'mrg_comunidade_piloto',{p_acao:acao,p:{...ctx,...p}});
  const form=make('form'),input=make('input'),send=make('button','Enviar');
  input.placeholder='Mensagem no grupo';input.maxLength=600;input.required=true;form.append(input,send);
  comments.append(make('small','Grupo '+e.publico.toUpperCase()+' · visível também para quem não está na live'),lines,form);
  let reading=false;
  const read=async()=>{
   if(reading||comments.hidden||document.hidden||session!==s)return;
   reading=true;
   try{
    const result=await group('ler');if(session!==s)return;
    const rows=Array.isArray(result)?result:result?.linhas||[];
    const end=lines.scrollHeight-lines.scrollTop-lines.clientHeight<35;
    lines.replaceChildren(...rows.map(x=>make('p',(x.nome||'Associado')+' · '+(x.apagada?'Mensagem apagada':x.texto||'Anexo disponível no grupo'))));
    if(end)lines.scrollTop=lines.scrollHeight;
   }catch{lines.textContent='Comentários indisponíveis.'}finally{reading=false}
  };
  form.onsubmit=async ev=>{ev.preventDefault();const texto=input.value.trim();if(!texto||send.disabled||session!==s)return;
   send.disabled=true;
   try{await live('comentar',{codigo,texto});input.value='';await read()}
   catch{ui.status('Envio não autorizado ou indisponível.')}finally{send.disabled=false}
  };
  btn('Comentários',()=>{open(comments);read()},tools);s.poll=setInterval(read,5000);
 }else tools.append(make('small','Comentários reservados aos integrantes do grupo.'));
 draw();playbackState();
}
})();
