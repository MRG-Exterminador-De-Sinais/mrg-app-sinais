'use strict';
window.mrgTools=(()=>{
 const dialog=markup('dialog'), quote=markup('div'), file=markup('input'), pending=markup('button'), urls=new Map();
 let replyId,stamp,selected;
 const button=(label,fn)=>{const b=markup('button',label);b.type='button';b.onclick=ev=>{ev.stopPropagation();Promise.resolve().then(fn).catch(e=>say(error(e)))};return b};
 dialog.className='mrgMenu7';document.body.append(dialog);
 function menu(title,...items){dialog.replaceChildren(markup('strong',title),...items,button('Fechar',()=>dialog.close()));if(!dialog.open)dialog.showModal()}
 function current(){const x=scopeData();return canal==='direto'&&directAtual?['direto',directAtual.id]:canal==='geral'?['geral',null]:x.sala_tipo==='sala'?['sala',x.sala]:[]}
 const key=()=>[who,version,directGeracao,...current()].join('/');
 function clear(){quote.remove();replyId=selected=undefined;file.value='';pending.hidden=true;$('directFala').required=true}
 function reset(){clear();if(dialog.open)dialog.close();dialog.replaceChildren();for(const u of urls.values())URL.revokeObjectURL(u);urls.clear()}
 file.type='file';file.hidden=true;file.accept='image/jpeg,image/png,image/webp,video/mp4,video/webm,audio/*';
 pending.type='button';pending.hidden=true;pending.onclick=()=>{selected=undefined;pending.hidden=true;file.value='';$('directFala').required=true};
 file.onchange=()=>{const f=file.files[0];if(!f)return;const limit=tamanho[f.type.split('/')[0]];
 if(!limit||!f.size||f.size>limit){pending.click();return say('Limites de áudio, foto e vídeo de 1, 2 e 12 MiB, respectivamente.')}
 selected=f;pending.textContent='× '+f.name;pending.hidden=false;$('directFala').required=false};
 $('directCompose').before(file,pending);const clip=button('📎',()=>file.click());clip.ariaLabel='Anexar arquivo';$('directCompose').prepend(clip);
 if(window.mrgCameraChat){
  const camera=markup('button','📷');camera.type='button';camera.className='camDirectBtn';camera.setAttribute('aria-label','Câmera, vídeo ou galeria');
  camera.onclick=()=>{const token=key();window.mrgCameraChat.open(async(f,pista)=>{
   if(token!==key()||!ativo||!directAtual||!podeEnviar)return;
   try{
    const mime=tipoMimeMidia(f,pista),tipo=mime.split('/')[0];
    if(tipo!==pista||!tamanho[tipo]||!f.size)throw Error('Escolha foto ou vídeo compatível.');
    let a=mime!==f.type?new File([f],f.name,{type:mime}):f;
    if(tipo==='image'&&(!fotos.includes(mime)||a.size>tamanho.image))a=await converterFoto(a);
    if(token!==key()||!ativo||!directAtual||!podeEnviar)return;
    if(a.size>tamanho[tipo]||(tipo==='video'&&!videos.includes(mime)))throw Error('Arquivo fora do limite da Comunidade.');
    selected=a;pending.textContent='× '+a.name;pending.hidden=false;$('directFala').required=false;
   }catch(e){if(token===key())say(error(e))}
  });};$('directCompose').prepend(camera);
 }
 async function upload(id,gen){const f=selected;if(!f)return;
 const r=await rpcDireto('reservar',{id,atalho:true,tipo:f.type.split('/')[0]});if(gen!==directGeracao)return;
 const up=await chat.storage.from(bucket).upload(r.chave,f,{contentType:f.type,upsert:false,cacheControl:'0'});if(up.error)throw Error('Falha ao enviar anexo.');return r.chave}
 function media(card,m,g){
 const token=key(),open=button(({audio:'Ouvir áudio',image:'Ver foto',video:'Ver vídeo'})[m.tipo],async()=>{
 open.disabled=true;
 try{const blob=await baixarMidia(m.arquivo);if(!card.isConnected||token!==key())return;
 const el=markup(m.tipo==='image'?'img':m.tipo);el.controls=true;el.playsInline=true;el.className='pvMedia';
 let pending=false,ok=false;
 const seen=async()=>{
  if(ok||pending||m.minha||m.recibo>=3||token!==key()||!el.isConnected||document.hidden)return;
  if(m.tipo!=='audio'){
   const r=el.getBoundingClientRect(),b=$('directStream').getBoundingClientRect();
   if(document.querySelector('dialog[open]')||!r.width||!r.height||r.bottom<=Math.max(0,b.top)||r.top>=Math.min(innerHeight,b.bottom))return;
  }
  if(m.tipo!=='image'){
   let duration=0;for(let i=0;i<el.played.length;i++)duration+=el.played.end(i)-el.played.start(i);
   if(duration<.2)return;
  }
  pending=true;
  try{
   if(!(m.recibo>=2))await rpcDireto('confirmar',{id:g,itens:[{id:m.id,estado:2}]});
   if(token===key()){await rpcDireto('confirmar',{id:g,itens:[{id:m.id,estado:3}]});ok=true}
  }catch{say('Não foi possível confirmar a leitura.')}finally{pending=false}
 };
 if(m.tipo==='image'){
  el.alt='Foto da conversa';
  el.onload=()=>{seen();if(window.IntersectionObserver){
   const ob=new IntersectionObserver(entries=>{if(entries.some(z=>z.isIntersecting))seen().then(()=>{if(ok||!el.isConnected)ob.disconnect()});else if(!el.isConnected)ob.disconnect()},{root:$('directStream')});ob.observe(el)
  }};
  window.mrgFotoMensagem?.bind(el,seen);
  el.addEventListener('load',()=>{if(token===key()&&el.isConnected)window.mrgFotoMensagem?.open(el)},{once:true});
 }else{
  el.onplaying=()=>document.querySelectorAll('audio,video').forEach(n=>{if(n!==el)n.pause()});
  el.ontimeupdate=seen;
 }
 const u=URL.createObjectURL(blob);urls.set(el,u);el.src=u;open.replaceWith(el)
 }finally{open.disabled=false}
 });card.append(open)}
 new MutationObserver(()=>{for(const [e,u] of urls)if(!e.isConnected){URL.revokeObjectURL(u);urls.delete(e)}}).observe($('directStream'),{childList:true});
 const prefs=()=>{try{return JSON.parse(localStorage.getItem('mrg.chat.7.'+who)||'{}')}catch{return {}}};
 function sort(rows,c){const p=prefs();rows.sort((a,b)=>Number(!!p[c+':'+b.id]?.pin)-Number(!!p[c+':'+a.id]?.pin))}
 function label(b,name){const x=prefs()[b.dataset.alerta];b.dataset.title=name;b.classList.toggle('mrgArchived',!!x?.archive);if(x?.pin){const s=markup('span','📌');s.className='pin7';b.prepend(s)}}
 function decorate(card,m,d){
 const [c,g]=current();if(!c||m.apagada)return;
 const token=key(),z=JSON.stringify(m.extras||{});if(card.dataset.extra===z)return;card.dataset.extra=z;
 card.querySelectorAll('.extras7').forEach(n=>n.remove());
 const box=markup('div');box.className='extras7';
 if(d&&m.arquivo&&!card.dataset.hasMedia){card.dataset.hasMedia='1';media(card,m,g)}
 if(m.extras?.resposta){const q=button('↪ '+m.extras.trecho,()=>{const target=$(d?'directStream':'stream').querySelector('['+(d?'data-dmsg':'data-id')+'="'+m.extras.resposta+'"]');if(target)target.scrollIntoView({block:'center'});else say('Carregue as mensagens anteriores.')});q.className='extras7 quoted7';card.prepend(q)}
 async function act(p){if(key()!==token)return;dialog.close();const r=await chat.rpc('mrg_comunidade_acao_v1',{p:{canal:c,grupo:g,mensagem:m.id,...p}});if(r.error)throw r.error;if(key()===token){if(p.acao==='encaminhar')say('Texto encaminhado.');d?diretoAtualizar():tick(true)}}
 async function verReacoes(){
  if(key()!==token||!m.minha)return;
  const {data,error:falha}=await chat.rpc('mrg_autor_reacoes_v1',{p:{canal:c,grupo:g,mensagem:m.id}});
  if(key()!==token||!card.isConnected)return;
  if(falha||!Array.isArray(data))throw Error('Não foi possível consultar as reações.');
  const lista=markup('div');lista.style.cssText='max-height:55vh;overflow:auto;overflow-wrap:anywhere;text-align:left';
  for(const r of data){const linha=markup('div',r.emoji+'  '+r.nome);linha.style.cssText='padding:12px;border-bottom:1px solid #415e72';lista.append(linha)}
  if(!data.length)lista.textContent='Nenhuma reação.';
  menu('Reações · '+data.length,lista);
 }
 for(const [emoji,n] of Object.entries(m.extras?.reacoes||{}))box.append(m.minha?button(emoji+' '+n,verReacoes):podeEnviar?button(emoji+' '+n,()=>act({acao:'reagir',emoji})):markup('span',emoji+' '+n));
 if(podeEnviar){
 function opcoes(target){
 const buttons=[button('Responder',()=>{dialog.close();stamp=token;replyId=m.id;quote.replaceChildren(markup('span','↪ '+m.texto.slice(0,80)),button('×',()=>{replyId=undefined;quote.remove()}));$(d?'directEnv':'env').prepend(quote);$(d?'directFala':'fala').focus()}),button('Copiar texto',async()=>{try{await (window.MRGCopy?window.MRGCopy.copyText(m.texto,'Texto copiado com sucesso'):navigator.clipboard.writeText(m.texto));dialog.close()}catch(_){}})];
 if(!m.texto)buttons.pop();
 if(!m.arquivo&&(c==='geral'||m.minha&&(d||!m.extras?.resposta)))buttons.push(button('Encaminhar texto',()=>{
 const choices=[];function add(para,destino,title){if(c===para&&destino===g)return;choices.push(button(title,()=>menu('Enviar para '+title+'?',button('Enviar',()=>act({acao:'encaminhar',para,destino})))))}
 if(grupo&&c!=='sala')add('geral',null,'Grupo Livre');
 for(const b of document.querySelectorAll('[data-alerta][data-title]')){const [t,id]=b.dataset.alerta.split(':');if(!d&&t!=='sala'||c==='sala'&&!window.mrgDestinoConvite?.(id))continue;add(t,id,(t==='direto'?'PV · ':'Grupo · ')+b.dataset.title)}
 menu(choices.length?'Escolha o destino · somente texto':'Nenhum destino compatível',...choices)}));
 const opts=[...['👍','❤️','😂','😮','😢','🙏'].map(emoji=>button(emoji,()=>act({acao:'reagir',emoji}))),...buttons];
 if(target){for(const opt of opts){
  const click=opt.onclick;opt.onclick=ev=>{if(key()!==token)return;fecharMenuMsg();click(ev);};
  target.append(opt);
 }}else menu('Mensagem',...opts);
 }
 if(!d)card.mrgOpcoes=opcoes;
 const actions=button('⋯',()=>!d&&card.mrgAbrir?card.mrgAbrir():opcoes());
 actions.ariaLabel='Ações da mensagem';box.append(actions)}
 card.append(box)}
 for(const id of ['directList','mrgSalasLista']){
 const list=$(id),bar=markup('div');bar.className='bar7';list.before(bar);
 const arch=button('Arquivadas',()=>{const on=list.classList.toggle('arch7');arch.textContent=on?'Voltar às conversas':'Arquivadas'});bar.append(arch);
 bar.append(button('Organizar',()=>{const rows=[...list.querySelectorAll('[data-title]')];menu('Neste aparelho',...rows.map(b=>button(b.dataset.title,()=>{const k=b.dataset.alerta,p=prefs(),x=p[k]||{};
 function set(field){x[field]=!x[field];p[k]=x;localStorage.setItem('mrg.chat.7.'+who,JSON.stringify(p));dialog.close();b.classList.toggle('mrgArchived',!!x.archive);if(field==='pin'){if(x.pin)list.prepend(b);else list.append(b);b.querySelector('.pin7')?.remove();if(x.pin){const s=markup('span','📌');s.className='pin7';b.prepend(s)}}}
 menu(b.dataset.title,button(x.pin?'Desafixar':'Fixar',()=>set('pin')),button(x.archive?'Desarquivar':'Arquivar',()=>set('archive')))})))}))}
 for(const id of ['stream','directStream']){
 const list=$(id),search=button('Buscar mensagens',()=>{const field=markup('input'),out=markup('div');field.type='search';field.placeholder='Buscar nesta conversa';field.ariaLabel=field.placeholder;
 const norm=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
 field.oninput=()=>{out.replaceChildren();if(!field.value.trim())return;for(const e of list.querySelectorAll('.message')){const t=e.querySelector('p')?.textContent||'';if(norm(t).includes(norm(field.value.trim())))out.append(button(t.slice(0,95),()=>{dialog.close();e.scrollIntoView({block:'center'})}))}if(!out.childElementCount)out.textContent='Nenhum resultado.'};menu('Mensagens carregadas',field,out);field.focus()});search.className='search7';list.before(search)}
 return {sort,label,reset,clear,decorate,upload,file:()=>selected,reply:()=>stamp===key()?replyId:undefined}
})();

