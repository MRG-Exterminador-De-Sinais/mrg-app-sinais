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
const desktop=()=>!(/Android|iPhone|iPad|iPod/i.test(navigator.userAgent)||navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1);
const active=()=>comunidade?ativo&&grupo&&!entradaSuporte:mrgLogado&&[3,4].includes(MRG_PAGINA_ATUAL)&&MRG_ACESSO?.carregado&&MRG_ACESSO['pagina_'+MRG_PAGINA_ATUAL]===true;
const rpc=async(name,args)=>{const {data,error}=await cliente.rpc(name,args);if(error)throw error;return data};
const live=(acao,dados={})=>rpc('mrg_live_v1',{acao,dados});
const liveLink=id=>'https://mrg-app-sinais.vercel.app/comunidade.html?live='+encodeURIComponent(id);
const pcApp=()=>typeof mrgPCInstalado!=='undefined'&&mrgPCInstalado;
const api=async(acao,codigo,alvo)=>{
 const {data}=await cliente.auth.getSession();
 if(!data.session||data.session.user.id!==user)throw Error();
 const r=await fetch('/api/mrg-live',{method:'POST',cache:'no-store',credentials:'omit',mode:'cors',redirect:'error',referrerPolicy:'strict-origin',signal:AbortSignal.timeout(12000),
 headers:{'X-MRG-Live':'1',Authorization:'Bearer '+data.session.access_token,'Content-Type':'application/json'},body:JSON.stringify({acao,codigo,alvo})});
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
function render(){
 const e=current;
 nav.replaceChildren();box.hidden=!!session||(!e.gestor&&!e.codigo);
 if(box.hidden)return;
 if(!comunidade){box.style.cssText='position:fixed;top:6px;right:8px;width:max-content;max-width:min(350px,92vw);z-index:2147482000';}
 if(e.codigo){
  const title=make('small',e.titulo+' · '+e.publico.toUpperCase()+' · '+dateFmt.format(new Date(e.inicio))+' Brasília');nav.append(title);
  const remaining=Date.parse(e.inicio)-Date.now()-clock;
  if(!e.aberta){
   const n=Math.max(0,Math.ceil(remaining/1000));
   nav.append(make('small','Live logo mais · '+(n?[Math.floor(n/3600),Math.floor(n/60)%60,n%60].map(x=>String(x).padStart(2,'0')).join(':'):'Aguardando o apresentador')));
   if(e.gestor&&desktop()&&remaining<=300000)btn('Iniciar pelo PC',async()=>{
    const s=await live('iniciar',{codigo:e.codigo});current=s;render();await join(s);
   },nav,'join');
   if(e.gestor)btn('Cancelar live',async()=>{if(confirm('Cancelar a live agendada?')){await live('encerrar',{codigo:e.codigo});refresh()}});
  }else{
   if(!session)btn('🔴 Live em andamento · Entrar',()=>join(e),nav,'join');
   if(e.apresentador)btn('Encerrar',async()=>{if(confirm('Encerrar para todos?')){await api('encerrar',e.codigo);closeLive();refresh()}},nav,'stop');
  }
  notify(e);
 }else if(e.gestor)btn('Marcar live',()=>dialog.showModal());
 if(status.textContent)nav.append(status);
}
form.querySelector('[type=button]').onclick=()=>dialog.close();
form.onsubmit=async ev=>{
 ev.preventDefault();const f=new FormData(form),send=form.querySelector('button');send.disabled=true;
 try{
  const inicio=new Date(f.get('quando')+':00-03:00').toISOString();
  await live('agendar',{titulo:String(f.get('titulo')).trim(),inicio,publico:f.get('publico')});
  form.reset();dialog.close();await refresh();
 }catch{form.querySelector('output').textContent='Confira data, título, permissão e agenda existente.'}
 finally{send.disabled=false}
};
function clear(){seq++;clearTimeout(timer);closeLive();current={};box.hidden=true;dialog.close();form.reset();status.textContent='';started=false;user='';attempted=false;}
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
  current=e;render();
  if(session){
   session.people();
   if(session.host)api('revisar',e.codigo).catch(()=>session?.ui.status('Revise a conexão.'));
  }
  if(comunidade&&e.aberta&&!attempted&&new URLSearchParams(location.search).get('live')===e.codigo){attempted=true;join(e).catch(()=>say('Toque em Entrar para conectar.'))}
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
 if(current.codigo===id&&current.aberta)await join(current);
});
const loadScript=src=>new Promise((resolve,reject)=>{const s=make('script');s.src=src;s.onload=resolve;s.onerror=reject;document.head.append(s)});
function closeLive(){const old=session;if(old){session=null;old.closed=true;clearInterval(old.poll);old.ui.destroy();old.room.disconnect(true).catch(()=>{});}}
function bounds(){
 const games=[...document.querySelectorAll('.game-area, #viewAviator')].map(e=>e.getBoundingClientRect()).filter(r=>r.height>60&&r.width>100&&r.bottom>0&&r.top<innerHeight);
 const top=Math.min(innerHeight,...games.map(g=>g.top)),bottom=Math.max(0,...games.map(g=>g.bottom));
 return {left:0,right:innerWidth,top:top>=innerHeight-bottom?0:bottom,bottom:top>=innerHeight-bottom?top:innerHeight};
}
async function join(e){
 if(session||!e.aberta||current.codigo!==e.codigo)return;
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
 }catch(err){closeLive();loading=null;render();if(err.publicMessage==='Origem indisponível'){
   say('Origem recusada. Abra a Comunidade no Safari ou Chrome e entre com sua conta.');
   const a=make('a','Abrir a live no endereço oficial');a.href=liveLink(e.codigo);a.style.color='#9ee8ff';nav.append(a);
  }else say(err.publicMessage||'Conexão indisponível. Toque para tentar novamente.')}
}
function setup(s,e,R,T){
 const {room,ui,host,codigo}=s,me=room.localParticipant;
 const style=make('style',`
 .tools,.more{display:flex;gap:4px;flex-wrap:wrap;padding:5px;background:#152f3d}
 .tools button,.more button{font-size:12px;min-height:32px}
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
 const draw=()=>{
  if(s.closed)return;
  const list=[me,...room.remoteParticipants.values()];
  people.replaceChildren();count.textContent='Online · '+list.length;
  for(const v of list){
   const row=make('div'),raised=current.autorizados?.some(x=>x.id===v.identity&&x.mao);
   row.append(make('span',(raised?'✋ ':'')+(v.name||'Associado')+(v===me?' · você':'')+(v.isSpeaking?' · falando':'')));
   if(host&&v!==me){
    if(raised)btn('Liberar',async()=>{await api('liberar',codigo,v.identity);refresh()},row);
    if(v.permissions?.canPublish)btn('Silenciar',()=>api('silenciar',codigo,v.identity),row);
   }
   people.append(row);
  }
  mic.hidden=cam.hidden=!host&&!me.permissions?.canPublish;
  if(hand)hand.hidden=!!me.permissions?.canPublish;
  mic.textContent=me.isMicrophoneEnabled?'Desligar microfone':'Ligar microfone';
  cam.textContent=me.isCameraEnabled?'Desligar câmera':'Ligar câmera';
  if(screen)screen.textContent=me.isScreenShareEnabled?'Parar tela':'Compartilhar tela';
 };
 const open=panel=>{const hide=!more.hidden&&!panel.hidden;more.hidden=hide;people.hidden=hide||panel!==people;comments.hidden=hide||panel!==comments;ui.resize()};
 const count=btn('Online',()=>{draw();open(people)},tools);
 const mic=btn('Ligar microfone',async()=>{
  const enable=!me.isMicrophoneEnabled;
  try{
   await me.setMicrophoneEnabled(enable);
   ui.status(me.isMicrophoneEnabled?'Microfone ligado.':enable?'Microfone sem publicação. Confira a entrada.':'Microfone desligado.');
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
 const cam=btn('Ligar câmera',async()=>{await me.setCameraEnabled(!me.isCameraEnabled);draw()},tools);
 let screen,hand;
 if(host){
  const help=make('div');help.hidden=true;help.style.cssText='flex-basis:100%;padding:4px';
  const link=make('input');link.type='text';link.readOnly=true;link.value=liveLink(codigo);
  link.setAttribute('aria-label','Endereço da live');link.onclick=()=>link.select();
  help.append(make('small','Cole no Chrome do PC. Use a mesma conta. Feche a janela flutuante antes de entrar pelo navegador, sem encerrar a live.'),link);
  btn('Copiar link da live',async()=>{
   try{await navigator.clipboard.writeText(link.value);ui.status('Link copiado. Cole no Chrome.')}
   catch{link.focus();link.select();ui.status('Use Ctrl+C para copiar o link.')}
  },help);
  const external=btn('Abrir live no navegador',()=>{
   help.hidden=false;ui.resize();
   if(!pcApp())window.open(link.value,'_blank','noopener,noreferrer');
   else{link.focus();link.select();ui.status('Copie o endereço para o Chrome.')}
  },tools);
  if(pcApp())external.textContent='Usar Chrome para transmitir';
  external.hidden=!pcApp();tools.append(help);
  screen=btn('Compartilhar tela',async()=>{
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
  btn('Silenciar todos',()=>api('silenciarTodos',codigo),tools);
  btn('Encerrar live',async()=>{if(confirm('Encerrar a live para todos?')){await api('encerrar',codigo);closeLive();refresh()}},tools);
 }else{
  let raised=false;
  hand=btn('✋ Pedir a palavra',async b=>{await live('mao',{codigo,pedir:!raised});raised=!raised;b.textContent=raised?'Cancelar pedido':'✋ Pedir a palavra'},tools);
  s.granted=()=>{raised=false;hand.textContent='✋ Pedir a palavra'};
 }
 const pending=new Set();
 function playbackState(){
  audioButton.hidden=room.canPlaybackAudio&&pending.size===0;
 }
 function playRemote(a){
  return a.play().then(()=>{pending.delete(a);playbackState()},()=>{
   if(!s.closed&&a.isConnected){pending.add(a);playbackState();ui.status('Toque em Ativar som.')}
  });
 }
 const audioButton=btn('Ativar som',async b=>{
  const resume=room.startAudio();
  const tracks=Array.from(audios.querySelectorAll('audio'));
  const results=await Promise.allSettled([resume,...tracks.map(playRemote)]);
  playbackState();
  if(results[0].status==='rejected'||!b.hidden){b.hidden=false;ui.status('Som bloqueado. Toque novamente e confira o navegador.')}
  else ui.status(tracks.length?'Reprodução liberada.':'Aguardando áudio do apresentador.');
 },tools);
 const visible=btn('Ocultar câmeras',b=>{thumbs.hidden=!thumbs.hidden;b.textContent=thumbs.hidden?'Mostrar câmeras':'Ocultar câmeras'},tools);
 const width=make('input');width.type='range';width.min='210';width.max=String(Math.max(210,innerWidth-20));width.value=String(Math.min(500,innerWidth-24));width.setAttribute('aria-label','Largura da live');width.style.width='85px';width.oninput=()=>{ui.host.style.width=width.value+'px';ui.panel.style.width='100%';ui.resize()};tools.append(width);
 const attached=new Map();
 function trackOn(t){
  if(!t||attached.has(t)||s.closed)return;
  if(t.source===T.Source.ScreenShare){
   ui.video.hidden=false;ui.sel('.empty').hidden=true;ui.sel('.pip').hidden=!document.pictureInPictureEnabled;
   t.attach(ui.video);ui.video.muted=true;attached.set(t,ui.video);
  }else if(t.kind===T.Kind.Video){
   const v=make('video');v.autoplay=true;v.playsInline=true;v.muted=true;t.attach(v);thumbs.append(v);attached.set(t,v);
  }else if(t.kind===T.Kind.Audio&&!t.isLocal){
   const a=t.attach();a.autoplay=true;a.muted=false;audios.append(a);attached.set(t,a);
   playRemote(a);
  }
  ui.resize();
 }
 function off(t){
  const v=attached.get(t);if(!v)return;
  pending.delete(v);t.detach(v);attached.delete(t);playbackState();
  if(v!==ui.video)v.remove();else{v.hidden=true;ui.sel('.empty').hidden=false;ui.sel('.pip').hidden=true}
 }
 room.on(R.TrackSubscribed,trackOn).on(R.TrackUnsubscribed,off)
 .on(R.LocalTrackPublished,p=>{if(p.track?.kind===T.Kind.Video)trackOn(p.track);draw()})
 .on(R.LocalTrackUnpublished,p=>{for(const t of attached.keys())if(t===p.track||t.sid===p.trackSid)off(t);draw()})
 .on(R.ParticipantPermissionsChanged,(_,p)=>{
  if(p===me&&!host){
   if(me.permissions?.canPublish){s.granted();ui.status('Palavra liberada. Escolha se quer ativar o microfone ou a câmera.')}
   else{me.setMicrophoneEnabled(false).catch(()=>{});me.setCameraEnabled(false).catch(()=>{});ui.status('Participação encerrada.')}
  }
  draw();
 }).on(R.AudioPlaybackStatusChanged,playbackState)
 .on(R.ParticipantConnected,draw).on(R.ParticipantDisconnected,draw).on(R.ActiveSpeakersChanged,draw)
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
 draw();
}
})();
