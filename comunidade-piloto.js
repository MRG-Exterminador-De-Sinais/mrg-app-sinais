
'use strict';
const $=id=>document.getElementById(id);
let inline=null;
try{if(window.parent!==window&&new URLSearchParams(location.search).get('origem')==='p1'&&window.parent.location.origin===location.origin)inline=window.parent.mrgComunidadeEntrar(window)}catch{}
const chat=inline||supabase.createClient(SUPABASE_URL,SUPABASE_KEY,{auth:{storageKey:'mrg-comunidade-auth-v1',persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
const bucket='mrg-comunidade-piloto';
const entradaSuporte=new URLSearchParams(location.search).get('canal')==='adm';
let adm=false,grupo=false,ativo=false,canal=entradaSuporte?'adm':'lista',pessoa='',version=0,busy=false,enviando=false,last=null,sig='',toastTimer,who='',scope=0;
const urls=new Set();
let midia=null,rec=null,tracks=null,relogio=null,invalido=false,prev=[],novas=[],mais=false;
const tamanho={audio:1048576,image:2097152,video:5242880};
const fotos=['image/jpeg','image/png','image/webp'];
const statusMidia=t=>$('midiaStatus').textContent=t||'';
function limparMidia(){invalido=true;if(rec?.state==='recording')rec.stop();tracks?.getTracks().forEach(t=>t.stop());midia=null;$('file').value='';$('cameraFoto').value='';$('cameraVideo').value='';statusMidia('');show('removerMidia',false);}
function selecionar(file){
 if(!file)return;const tipo=file.type.split('/')[0];
 if(!tamanho[tipo]||!file.size||file.size>tamanho[tipo]||(tipo==='image'&&!fotos.includes(file.type))){
  statusMidia('Escolha foto JPG, PNG ou WebP até 2 MiB, áudio até 1 MiB ou vídeo até 5 MiB.');return;
 }
 midia=file;statusMidia('Pronto para enviar: '+file.name);show('removerMidia',true);
}
function visiveis(rows){return canal==='geral'&&dias?rows.filter(x=>Date.parse(x.criado)>=Date.now()-dias*86400000):rows;}
function renderAtual(){render(visiveis(prev.concat(novas)));show('anteriores',mais);}

const say=(s)=>{$('info').textContent=s||''};
const show=(id,on)=>{$(id).hidden=!on};
const markup=(tag,t)=>{const x=document.createElement(tag);if(t!==undefined)x.textContent=t;return x};
const error=(e)=>String(e?.message||e||'Falha de conexão.');
const deny=(e)=>/Sem acesso ao piloto|Entre no MRG/i.test(error(e));
const revoke=()=>{for(const url of urls)URL.revokeObjectURL(url);urls.clear()};
const keyMute=()=> 'mrg-chat-mute-v1:'+who;
async function rpc(acao,p={}){const {data,error}=await chat.rpc('mrg_comunidade_piloto',{p_acao:acao,p});if(error)throw error;return data}
function scopeData(){return {canal,pessoa}}
function erase(){version++;last=null;sig='';prev=[];novas=[];mais=false;show('anteriores',false);revoke();$('stream').replaceChildren()}
function reset(){
 ativo=false;adm=false;grupo=false;canal=entradaSuporte?'adm':'lista';pessoa='';scope++;erase();
 $('fala').value='';limparMidia();$('pessoa').replaceChildren(new Option('Escolha uma conversa',''));show('com',false);show('toast',false);
}
const prazos={'0':'Manter','1':'24 horas','7':'7 dias','30':'30 dias'};
let dias=0;
function setPrazo(d){dias=Number(d)||0;$('prazo').value=String(dias);$('prazoAtual').textContent=prazos[dias];}
function nav(){
 const lista=canal==='lista', g=canal==='geral', pv=canal==='adm', fio=g||pv&&(!adm||!!pessoa);
 show('convLista',lista);show('voltarConversas',!lista);show('fio',fio);
 $('geral').disabled=!grupo;$('infoGrupo').textContent=grupo?'Conversa coletiva dos associados':'Piloto: o grupo ainda não está liberado para esta conta';
 $('privNome').textContent=adm?'Caixa de suporte':'Suporte ADM';
 show('inbox',adm&&pv&&!pessoa);show('env',fio&&podeEnviar);show('envBloqueado',fio&&!podeEnviar);show('prazoWrap',g);show('limparAdm',adm&&pv&&!!pessoa);
 const sel=$('pessoa');const nm=sel.options[sel.selectedIndex]?.label;
 $('titulo').textContent=g?'Grupo geral':adm&&pessoa?(nm||'Conversa privada'):'Falar com o ADM';
 $('voltarConversas').textContent=adm&&pv&&pessoa?'‹ Caixa de suporte':'‹ Conversas';
}
function notify(){
 if($('mute').checked||document.visibilityState!=='visible')return;
 $('toast').textContent='Nova mensagem na Comunidade';show('toast',true);clearTimeout(toastTimer);toastTimer=setTimeout(()=>show('toast',false),3200);
}
function render(rows){
 const stream=$('stream');const atEnd=stream.scrollHeight-stream.scrollTop-stream.clientHeight<85;
 const scroll=stream.scrollTop;const first=stream.childElementCount===0;revoke();
 if(!rows.length)stream.replaceChildren(markup('p','Nenhuma mensagem neste canal.'));
 else{const frag=document.createDocumentFragment();
 for(const x of rows){const card=markup('div');card.className='message'+(x.minha?' mine':'');
 const time=new Intl.DateTimeFormat('pt-BR',{dateStyle:'short',timeStyle:'short'}).format(new Date(x.criado));
 card.append(markup('small',x.nome+' · '+time));
 if(x.texto)card.append(markup('p',x.texto));
 if(x.arquivo){const line=markup('p'),b=markup('button',x.tipo==='audio'?'Abrir áudio':x.tipo==='image'?'Ver foto':'Abrir vídeo');b.type='button';line.append(b);card.append(line);
 b.onclick=async()=>{
  b.disabled=true;
  try{
   const {data,error}=await chat.storage.from(bucket).download(x.arquivo);if(error)throw error;
   if(!line.isConnected||!ativo)return;
   const url=URL.createObjectURL(data);urls.add(url);const v=markup(x.tipo==='image'?'img':x.tipo);if(x.tipo==='image'){v.className='midiaImagem';v.alt='Foto enviada no chat';}else{v.controls=true;v.preload='metadata';if(x.tipo==='video')v.playsInline=true;}v.src=url;line.replaceChildren(v);if(x.tipo!=='image')v.play().catch(()=>{});
  }catch(e){say(error(e));b.disabled=false;}
 };
 }
 if(adm){const b=markup('button','Ocultar');b.type='button';b.onclick=async()=>{if(!confirm('Ocultar esta mensagem de todos os participantes deste canal?'))return;try{await rpc('ocultar',{id:x.id});await tick(true)}catch(e){say(error(e))}};card.append(b)}
 frag.append(card);}
 stream.replaceChildren(frag);}
 stream.scrollTop=atEnd||first?stream.scrollHeight:scroll;
}
async function inbox(ver){
 if(!(adm&&canal==='adm'))return;
 const lista=await rpc('caixa');
 if(ver!==version)return;
 const sel=$('pessoa'), all=new Map([...sel.options].filter(x=>x.value===pessoa).map(x=>[x.value,x.label]));
 for(const item of lista)all.set(item.pessoa,item.nome);
 sel.replaceChildren(new Option('Escolha uma conversa',''),...[...all].map(([k,n])=>new Option(n,k)));sel.value=pessoa;
 if(!pessoa){caixaAtual=lista;renderCaixa();}
}
let caixaAtual=[];
function renderCaixa(){
 const area=$('caixaLista'), filtro=$('buscarCaixa').value.trim().toLocaleLowerCase('pt-BR');area.replaceChildren();
 const listas=caixaAtual.filter(x=>x.nome.toLocaleLowerCase('pt-BR').includes(filtro));
 if(!listas.length)area.append(markup('p',filtro?'Nenhuma conversa encontrada.':'Nenhuma conversa nesta caixa.'));
 for(const item of listas){
   const b=markup('button');b.type='button';b.className='conv-linha conv-caixaLinha';
   const img=markup('span',item.nome.trim().split(/\s+/).slice(0,2).map(x=>x[0]).join('').toUpperCase()||'•');img.className='conv-avatar';img.setAttribute('aria-hidden','true');
   const txt=markup('span');txt.className='conv-resumo';txt.append(markup('strong',item.nome),markup('small',item.previa||'Conversa privada'));
   const hora=markup('small',item.criado?new Intl.DateTimeFormat('pt-BR',{hour:'2-digit',minute:'2-digit'}).format(new Date(item.criado)):'');hora.className='conv-hora';
   b.append(img,txt,hora);b.onclick=()=>{pessoa=item.pessoa;$('pessoa').value=pessoa;erase();nav();tick(true)};area.append(b);
 }
}
async function tick(force=false){
 if(!ativo||busy||(!force&&document.visibilityState!=='visible'))return;
 busy=true;const ver=version;const you=scope;
 try{
 if(canal==='lista'){const x=await rpc('status');if(ver===version){grupo=!!x.grupo;setPrazo(x.dias);nav()}return;}
 if(adm&&canal==='adm'){await inbox(ver);if(ver!==version)return;if(!pessoa){$('stream').textContent='Selecione um associado ou abra uma conversa pelo e-mail.';return;}}
 const rows=await rpc('ler',{...scopeData(),assinatura:sig});
 if(ver!==version||you!==scope||!ativo||rows===null)return;
 const next=rows.map(x=>x.id).join(',');
 if(next!==sig||!$('stream').childElementCount){
  if(!force&&last!==null&&rows.some(x=>!x.minha&&x.id>last))notify();
  sig=next;if(novas.length===0&&prev.length===0)mais=rows.length===40;
  if(prev.length&&rows.length){const borda=rows[0].id;prev=prev.filter(i=>i.id<borda);}
  novas=rows;renderAtual();}
 if(rows.length)last=Math.max(last??0,rows.at(-1).id);
 }catch(e){if(you!==scope)return;if(deny(e)){reset();show('login',false);}say(error(e));}
 finally{busy=false;if(ativo&&ver!==version)tick(true)}
}
function switchTo(c){canal=c;pessoa='';$('fala').value='';limparMidia();erase();nav();tick(true)}
async function enter(){
 if(!mobile&&!inline)return;
 try{
  const {data,error}=await chat.auth.getSession();if(error)throw error;
  if(!data.session){reset();show('login',!inline);if(inline)say('Entre no MRG pela P1 para acessar a Comunidade.');return;}
  who=data.session.user.id;const r=await rpc('status');adm=!!r.adm;grupo=!!r.grupo;ativo=true;canal=entradaSuporte?'adm':'lista';setPrazo(r.dias);
  try{$('mute').checked=localStorage.getItem(keyMute())!=='0'}catch{}
  show('com',true);show('login',false);show('piloto',adm);show('equipe',!!r.dono);say('');nav();await tick(true);
 }catch(e){reset();show('login',!inline&&!deny(e));show('trocar',!inline&&deny(e));say(error(e));}
}
$('mute').onchange=()=>{try{localStorage.setItem(keyMute(),$('mute').checked?'1':'0')}catch{}if($('mute').checked)show('toast',false)};
$('geral').onclick=()=>switchTo('geral');$('priv').onclick=()=>switchTo('adm');
$('voltarConversas').onclick=()=>switchTo(adm&&canal==='adm'&&pessoa?'adm':'lista');
$('limparAdm').onclick=async()=>{if(!(adm&&pessoa))return;if(!confirm('Excluir da sua lista e limpar o histórico só para você? O associado conserva a conversa. Se ele mandar nova mensagem, ela volta à sua lista.'))return;try{await rpc('limpar_adm',{pessoa,confirmado:true});switchTo('adm');say('Conversa removida da sua lista.')}catch(e){say(error(e))}};
$('prazo').onchange=async()=>{const v=$('prazo').value;if(v!=='0'&&!confirm('Ocultar pra você, inclusive no histórico atual, as mensagens do grupo mais antigas que '+prazos[v]+'? Isso não altera a tela dos outros.')){setPrazo(dias);return;}try{const rt=await rpc('prazo_grupo',{dias:Number(v)});setPrazo(rt.dias);erase();tick(true);}catch(e){setPrazo(dias);say(error(e))}};
$('buscarCaixa').oninput=renderCaixa;
$('pessoa').onchange=()=>{pessoa=$('pessoa').value;erase();nav();tick(true)};
$('login').onsubmit=async e=>{e.preventDefault();const b=$('login').querySelector('button');b.disabled=true;try{const {error}=await chat.auth.signInWithPassword({email:$('email').value.trim(),password:$('senha').value});$('senha').value='';if(error)throw error;await enter()}catch(e){say(error(e));}finally{b.disabled=false}};
$('sair').onclick=$('trocar').onclick=async()=>{if(inline)return;await chat.auth.signOut({scope:'local'});reset();show('trocar',false);show('login',true);say('Sessão da Comunidade encerrada.')};
$('gerenciar').onsubmit=async e=>{e.preventDefault();try{await rpc('piloto',{email:$('gerEmail').value,ativo:$('gerAtivo').value==='1'});say('Acesso à Comunidade atualizado. Nenhum acesso do app de operação foi alterado.');$('gerEmail').value=''}catch(e){say(error(e))}};
$('equipeForm').onsubmit=async e=>{e.preventDefault();const ativo=$('equipeAtivo').value==='1';if(!confirm(ativo?'Esta conta terá acesso às conversas privadas de todos os associados com a equipe. Confirmar?':'Retirar desta conta o acesso à caixa de suporte?'))return;try{await rpc('equipe_adm',{email:$('equipeEmail').value,ativo,confirmado:true});$('equipeEmail').value='';say('Equipe da Comunidade atualizada.')}catch(e){say(error(e))}};
$('iniciar').onsubmit=async e=>{e.preventDefault();try{const x=await rpc('localizar',{email:$('dest').value});pessoa=x.pessoa;const sel=$('pessoa');if(![...sel.options].some(o=>o.value===pessoa))sel.append(new Option(x.nome,pessoa));sel.value=pessoa;erase();nav();tick(true);}catch(e){say(error(e))}};
$('env').onsubmit=async e=>{
 e.preventDefault();if(enviando||!ativo)return;
 if(!podeEnviar){say('Abra a Comunidade pelo ícone na tela inicial do celular para enviar.');return;}
 const ctx=scopeData(), ver=version, texto=$('fala').value.trim(), file=midia;
 if(rec?.state==='recording'){statusMidia('Pare a gravação antes de enviar.');return;}
 if(!texto&&!file)return;
 enviando=true;$('send').disabled=true;
 try{
 let arquivo;
 if(file){
  const tipo=file.type.split('/')[0];const max=tamanho[tipo];
  if(!max||!file.size||file.size>max)throw Error('O arquivo excede o limite do piloto.');
  const r=await rpc('reservar',{...ctx,tipo,atalho:podeEnviar});
  const up=await chat.storage.from(bucket).upload(r.chave,file,{contentType:file.type,upsert:false,cacheControl:'0'});
  if(up.error)throw up.error;arquivo=r.chave;
 }
 await rpc('enviar',{...ctx,texto,arquivo,atalho:podeEnviar});
 if(ver===version){$('fala').value='';limparMidia();await tick(true);}
 say('Mensagem enviada.');
 }catch(e){say(error(e));if(deny(e)){reset();show('login',false);}}
 finally{enviando=false;$('send').disabled=false;}
};
chat.auth.onAuthStateChange(event=>{if(event==='SIGNED_OUT'){reset();show('login',true)}});
document.addEventListener('visibilitychange',()=>{if(document.visibilityState==='visible'){if(ativo)tick(true);else enter()}});
setInterval(()=>tick(),5000);

const mobile=!!navigator.userAgentData?.mobile||/Android|iPhone|iPad|iPod/i.test(navigator.userAgent)||(navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1);
const standalone=matchMedia('(display-mode: standalone)').matches||navigator.standalone===true;
const podeEnviar=mobile&&standalone&&!inline;
let eventoInstalar=null;
window.addEventListener('beforeinstallprompt',e=>{e.preventDefault();eventoInstalar=e;});
window.addEventListener('appinstalled',()=>{$('passos').textContent='Agora feche esta aba e abra o ícone Comunidade MRG na tela inicial.';show('instalar',true);});
$('endereco').textContent=location.origin+'/comunidade.html';
$('copiar').onclick=async()=>{try{await navigator.clipboard.writeText($('endereco').href);say('Link copiado. Abra no celular.')}catch{say('Copie o endereço mostrado acima.')}};
$('android').onclick=async()=>{
 if(eventoInstalar&&mobile&&!inline){const e=eventoInstalar;eventoInstalar=null;try{await e.prompt();const x=await e.userChoice;if(x.outcome==='accepted'){$('passos').textContent='Abra agora Comunidade MRG pela tela inicial.';return;}}catch{}}
 $('passos').textContent='No Android, abra o link abaixo no Chrome. No menu ⋮, escolha Adicionar à tela inicial → Instalar. Depois abra a Comunidade pelo novo ícone.';
};
$('iphone').onclick=()=>{$('passos').textContent='No iPhone, abra esta página no Safari. Toque em Compartilhar e depois em Adicionar à Tela de Início.'};
const telaEstreita=matchMedia('(max-width: 700px)').matches||innerWidth<=700;
show('desktop',true);
show('instalarMobile',!podeEnviar);
$('instalarMobile').onclick=()=>{show('instalar',$('instalar').hidden);};
show('instalar',!podeEnviar);
const atalho=location.origin+'/comunidade.html'+(entradaSuporte?'?canal=adm':'');
$('endereco').href=atalho;$('endereco').textContent=atalho;
if(entradaSuporte){document.querySelector('h1').textContent='Suporte MRG';$('subtitulo').textContent='Conversa privada com o administrador, sem WhatsApp.';}if(inline){show('voltarP1',false);show('sair',false);}


if(mobile||inline)enter();
for(const id of ['file','cameraFoto','cameraVideo'])$(id).onchange=()=>selecionar($(id).files[0]);
$('foto').onclick=()=>$('cameraFoto').click();
$('video').onclick=()=>$('cameraVideo').click();
$('anexar').onclick=()=>$('file').click();
$('removerMidia').onclick=limparMidia;
$('emo').onclick=()=>show('emojiLista',$('emojiLista').hidden);
for(const e of ['😀','😂','👏','👍','❤️','🙏','🔥','🙌','👀','🤔','🎉','✅']){
 const b=markup('button',e);b.type='button';b.onclick=()=>{const f=$('fala'), start=f.selectionStart??f.value.length,end=f.selectionEnd??start;if(f.value.length+e.length-(end-start)<=1200){f.setRangeText(e,start,end,'end');f.focus();}show('emojiLista',false);};$('emojiLista').append(b);
}
$('audio').onclick=async()=>{
 if(rec?.state==='recording'){rec.stop();return;}
 if(!navigator.mediaDevices?.getUserMedia||!window.MediaRecorder){statusMidia('Este navegador não grava áudio aqui. Abra a Comunidade no Safari ou use Arquivo.');return;}
 const ver=version;$('audio').disabled=true;
 try{
   tracks=await navigator.mediaDevices.getUserMedia({audio:true});
   if(ver!==version||!ativo){tracks.getTracks().forEach(t=>t.stop());return;}
   invalido=false;
   const mime=['audio/mp4','audio/webm','audio/ogg'].find(t=>MediaRecorder.isTypeSupported(t));
   if(!mime)throw Error('Formato de gravação não disponível neste navegador.');
   const capturador=new MediaRecorder(tracks,{mimeType:mime,audioBitsPerSecond:32000});
   rec=capturador;
   const partes=[];
   capturador.ondataavailable=e=>{if(e.data.size)partes.push(e.data)};
   capturador.onstop=()=>{
      clearTimeout(relogio);tracks?.getTracks().forEach(t=>t.stop());tracks=null;rec=null;$('audio').textContent='🎙️ Gravar áudio';
      if(invalido||ver!==version)return;
      const finalMime=(capturador.mimeType||mime).split(';')[0],ext=finalMime==='audio/mp4'?'m4a':finalMime.split('/')[1];
      selecionar(new File(partes,'audio-mrg.'+ext,{type:finalMime}));
   };
   capturador.start();$('audio').textContent='⏹ Parar gravação';statusMidia('Gravando… até 25 segundos. Depois toque em Enviar.');
   relogio=setTimeout(()=>{if(capturador.state==='recording')capturador.stop()},25000);
 }catch(e){tracks?.getTracks().forEach(t=>t.stop());tracks=null;rec=null;statusMidia('Microfone não disponível aqui. Abra o atalho no Safari, permita o microfone ou envie um Arquivo.');}
 finally{$('audio').disabled=false;}
};
window.addEventListener('pagehide',()=>{invalido=true;tracks?.getTracks().forEach(t=>t.stop());});
$('anteriores').onclick=async()=>{
 const before=prev[0]?.id??novas[0]?.id,ver=version;if(!before)return;
 $('anteriores').disabled=true;
 try{const rows=await rpc('ler',{...scopeData(),antes:before});if(ver!==version)return;const v=$('stream'),dist=v.scrollHeight-v.scrollTop;prev=rows.concat(prev);mais=rows.length===40;renderAtual();v.scrollTop=Math.max(0,v.scrollHeight-dist);}
 catch(e){say(error(e));}finally{$('anteriores').disabled=false;}
};

