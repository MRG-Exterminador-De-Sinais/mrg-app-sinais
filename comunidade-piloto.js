
'use strict';
const $=id=>document.getElementById(id);
let inline=null;
try{if(window.parent!==window&&new URLSearchParams(location.search).get('origem')==='p1'&&window.parent.location.origin===location.origin)inline=window.parent.mrgComunidadeEntrar(window)}catch{}
const chat=inline||supabase.createClient(SUPABASE_URL,SUPABASE_KEY,{auth:{storageKey:'mrg-comunidade-auth-v1',persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
const bucket='mrg-comunidade-piloto';
const entradaSuporte=new URLSearchParams(location.search).get('canal')==='adm';
let modLivre=false,adm=false,grupo=false,ativo=false,canal=entradaSuporte?'adm':'lista',pessoa='',version=0,busy=false,enviando=false,last=null,sig='',toastTimer,who='',scope=0;
const urls=new Set(), cards=new Map(), filaRec=new Map();
let mrgJumpPrev=null;
let vozAtiva=null,sequenciaVoz=0;
function assumirVoz(player){
 if(vozAtiva&&vozAtiva!==player)vozAtiva.pause();
 vozAtiva=player;
}
function limparVozDoChat(){sequenciaVoz++;if(vozAtiva){vozAtiva.pause();vozAtiva=null;}}
let confirmaOcupado=false, confirmaTimer;
const rowKey=x=>x.id+':'+(x.recibo||0)+':'+(x.meu_recibo||0)+':'+(x.nome_rev||'0')+':'+(x.revisao||'0')+(x.rev_extra||'');
function confirmar(x,estado){
 if(x.minha||!ativo||document.visibilityState!=='visible'||(x.meu_recibo||0)>=estado)return;
 const atual=filaRec.get(x.id);
 if(atual&&atual.estado>=estado)return;
 if(estado===3&&(x.meu_recibo||0)<2){
   if(atual){atual.ler=true;return}
   filaRec.set(x.id,{id:x.id,estado:2,ler:true});
 }else filaRec.set(x.id,{id:x.id,estado});
 clearTimeout(confirmaTimer);
 confirmaTimer=setTimeout(enviarRecibos,250);
}
async function enviarRecibos(){
 if(!ativo||confirmaOcupado||!filaRec.size||document.visibilityState!=='visible')return;
 const itens=[...filaRec.values()].slice(0,60), ver=version;let retry=5000;
 confirmaOcupado=true;
 try{
   await rpc('confirmar',{...scopeData(),itens,eventos:1});retry=100;window.mrgPushAtualizar?.();
   if(ver===version)for(const item of itens){
     if(filaRec.get(item.id)===item){
       if(item.ler)filaRec.set(item.id,{id:item.id,estado:3});
       else filaRec.delete(item.id);
     }
     const entry=cards.get(item.id);if(entry)entry.row.meu_recibo=Math.max(entry.row.meu_recibo||0,item.estado);
   }
 }catch{}finally{confirmaOcupado=false;if(filaRec.size){clearTimeout(confirmaTimer);confirmaTimer=setTimeout(enviarRecibos,retry)}}
}
const visto=typeof IntersectionObserver==='function'?new IntersectionObserver(itens=>{
 for(const item of itens)if(item.isIntersecting){const e=cards.get(Number(item.target.dataset.id));if(e)observarConteudo(e);}
},{threshold:0.15}):null;
function noQuadro(el){
 if(!el?.isConnected||document.visibilityState!=='visible')return false;
 const rect=el.getBoundingClientRect(),caixa=$('stream').getBoundingClientRect();
 return rect.width>0&&rect.height>0&&rect.bottom>Math.max(0,caixa.top)&&rect.top<Math.min(innerHeight,caixa.bottom);
}
function observarConteudo(e){
 if(!noQuadro(e.card)||grupoDeInfo()&&document.querySelector('dialog[open]'))return;
 if(!e.row.arquivo){if(!grupoDeInfo()||noQuadro(e.card.querySelector('p')))confirmar(e.row,3);}
 else if(e.autoFoto||e.fotoCarregada){
   if(e.fotoCarregada&&noQuadro(e.fotoCarregada))confirmar(e.row,3);
   else if(e.fotoEstado==='pendente')e.carregarFoto?.();
 }
}
document.addEventListener('close',()=>{if(ativo&&grupoDeInfo())requestAnimationFrame(revisarVisiveis);},true);
function revisarVisiveis(){for(const e of cards.values())observarConteudo(e);}
async function baixarMidia(chave){
 const {data,error}=await chat.auth.getSession();if(error)throw error;
 if(!data.session)throw Error('Entre de novo na Comunidade para abrir o arquivo.');
 const caminho=chave.split('/').map(encodeURIComponent).join('/');
 const resposta=await fetch(SUPABASE_URL+'/storage/v1/object/authenticated/'+bucket+'/'+caminho,{
  headers:{apikey:SUPABASE_KEY,Authorization:'Bearer '+data.session.access_token},cache:'no-store',redirect:'error'
 });
 if(!resposta.ok)throw Error(resposta.status===401?'Entre de novo para abrir o anexo.':'Não foi possível buscar o anexo ('+resposta.status+').');
 return resposta.blob();
}
let midia=null,rec=null,tracks=null,relogio=null,invalido=false,prev=[],novas=[],mais=false;
const tamanho={audio:1048576,image:2097152,video:12*1048576};
const fotos=['image/jpeg','image/png','image/webp'];
const videos=['video/mp4','video/webm','video/quicktime'];
let geracaoAnexo=0,preparandoAnexo=false;
const duracaoDaGravacao=new WeakMap();
const statusMidia=t=>$('midiaStatus').textContent=t||'';
function limparMidia(){geracaoAnexo++;preparandoAnexo=false;menuCamera(false);limparAudioPreview();if(typeof atualizarCompositor==='function')queueMicrotask(atualizarCompositor);pararECancelar();tracks?.getTracks().forEach(t=>t.stop());midia=null;$('file').value='';$('cameraFoto').value='';$('cameraVideo').value='';statusMidia('');show('removerMidia',false);}
function selecionar(file){
 if(!file)return;const tipo=file.type.split('/')[0];
 if(!tamanho[tipo]||!file.size||file.size>tamanho[tipo]||(tipo==='image'&&!fotos.includes(file.type))){
  statusMidia('Arquivo fora do limite da Comunidade.');return;
 }
 midia=file;limparAudioPreview();if(tipo==='audio'){
   audioPreview=URL.createObjectURL(file);$('ouvirRascunho').src=audioPreview;show('audioRascunho',true);
 }
 atualizarCompositor();statusMidia(tipo==='audio'?'Ouça antes ou toque na seta para enviar.':'Pronto para enviar: '+file.name);show('removerMidia',true);
}
function menuCamera(on){show('botoesMidia',on);$('maisMidia').setAttribute('aria-expanded',String(on));}
function tipoMimeMidia(file,pista=''){
 const t=(file.type||'').toLowerCase().split(';')[0];
 if(t==='image/jpg')return 'image/jpeg';
 if(t==='video/x-m4v')return 'video/mp4';
 if(t==='video/x-quicktime')return 'video/quicktime';
 if(t&&t!=='application/octet-stream')return t;
 const ext=(file.name||'').split('.').pop().toLowerCase();
 return ({jpg:'image/jpeg',jpeg:'image/jpeg',png:'image/png',webp:'image/webp',heic:'image/heic',heif:'image/heif',mp4:'video/mp4',m4v:'video/mp4',mov:'video/quicktime',webm:pista==='audio'?'audio/webm':'video/webm',m4a:'audio/mp4',mp3:'audio/mpeg',ogg:'audio/ogg',wav:'audio/wav',aac:'audio/aac'})[ext]||t;
}
async function decodificarFoto(file){
 if(typeof createImageBitmap==='function'){try{return await createImageBitmap(file,{imageOrientation:'from-image'})}catch{}}
 const url=URL.createObjectURL(file);
 try{return await new Promise((resolve,reject)=>{const img=new Image();img.onload=()=>resolve(img);img.onerror=()=>reject(Error('Este aparelho não abriu a foto. Tente JPG ou capture em modo Mais Compatível.'));img.src=url;});}
 finally{URL.revokeObjectURL(url);}
}
async function converterFoto(file){
 if(file.size>24*1048576)throw Error('A foto é muito grande para preparar no celular. Escolha uma versão menor.');
 const img=await decodificarFoto(file);
 const cv=document.createElement('canvas');
 try{
  const w=img.width,h=img.height;if(!w||!h||w*h>64e6)throw Error('Escolha uma foto com menor resolução.');
  const ctx=cv.getContext('2d');if(!ctx)throw Error('Não foi possível preparar a foto neste aparelho.');
  for(const p of [[1600,.83],[1280,.73],[960,.66]]){
   const scale=Math.min(1,p[0]/Math.max(w,h));cv.width=Math.max(1,Math.round(w*scale));cv.height=Math.max(1,Math.round(h*scale));
   ctx.fillStyle='#fff';ctx.fillRect(0,0,cv.width,cv.height);ctx.drawImage(img,0,0,cv.width,cv.height);
   const b=await new Promise((resolve,reject)=>{try{cv.toBlob(resolve,'image/jpeg',p[1]);}catch(e){reject(e);}});
   if(b&&b.type==='image/jpeg'&&b.size>0&&b.size<=tamanho.image)return new File([b],'foto-mrg.jpg',{type:'image/jpeg'});
  }
  throw Error('Não foi possível reduzir a foto para até 2 MB.');
 }finally{img.close?.();cv.width=1;cv.height=1;}
}
async function prepararAnexo(file,pista){
 if(!file||!file.size)return;
 const g=++geracaoAnexo,v=version,atual=()=>g===geracaoAnexo&&v===version;
 const mime=tipoMimeMidia(file,pista),tipo=mime.split('/')[0];
 preparandoAnexo=true;midia=null;limparAudioPreview();show('removerMidia',false);atualizarCompositor();
 try{
  if((pista&&tipo!==pista)||!tamanho[tipo])throw Error('Escolha foto, vídeo ou áudio compatível.');
  let anexo=mime!==file.type?new File([file],file.name,{type:mime}):file;
  if(tipo==='image'&&(!fotos.includes(mime)||file.size>tamanho.image)){
   const conversiveis=['image/heic','image/heif','image/avif','image/gif','image/bmp','image/tiff'];
   if(!fotos.includes(mime)&&!conversiveis.includes(mime))throw Error('Formato de foto não aceito. Escolha JPG, PNG ou WebP.');
   statusMidia('Preparando foto…');anexo=await converterFoto(anexo);
  }
  if(tipo==='video'&&!videos.includes(mime))throw Error('Vídeo não compatível. Escolha MP4, MOV ou WebM.');
  if(tipo==='video'&&file.size>tamanho.video)throw Error('Vídeo acima de '+Math.round(tamanho.video/1048576)+' MB. Grave um clipe mais curto ou em menor resolução.');
  if(tipo==='audio'&&file.size>tamanho.audio)throw Error('Áudio acima de 1 MB. Escolha um arquivo menor.');
  if(atual())selecionar(anexo);
 }catch(e){if(atual())statusMidia(e instanceof Error?e.message:'Não foi possível preparar o anexo.');}
 finally{if(atual()){preparandoAnexo=false;atualizarCompositor();}}
}
function visiveis(rows){return canal==='geral'&&dias?rows.filter(x=>Date.parse(x.criado)>=Date.now()-dias*86400000):rows;}
function renderAtual(){atualizarPin();render(visiveis(prev.concat(novas)));show('anteriores',mais);window.mrgAlertasVisto?.(scopeData(),novas.at(-1)?.id);}

let infoTimer;
const say=(s,autoCloseMs=0)=>{
 clearTimeout(infoTimer);
 const el=$('info');el.textContent=s||'';
 if(autoCloseMs>0&&s)infoTimer=setTimeout(()=>{if(el.textContent===s)el.textContent='';},autoCloseMs);
};
const show=(id,on)=>{$(id).hidden=!on};
const mrgPreviews=new Map()
async function mrgPreview(p){
 const link=p.querySelector('a')
 if(!link||link.href.length>2048)return
 const url=new URL(link.href);url.hash=''
 try{
 const {data}=await chat.auth.getSession()
 if(!data?.session?.access_token||!p.isConnected)return
 const key=data.session.user.id+' '+url.href
 if(!(mrgPreviews.get(key)?.until>Date.now())){
 if(mrgPreviews.size>=16)mrgPreviews.delete(mrgPreviews.keys().next().value)
 const result=fetch('/api/mrg-preview',{method:'POST',redirect:'error',cache:'no-store',headers:{'Content-Type':'application/json',Authorization:'Bearer '+data.session.access_token},body:JSON.stringify({url:url.href})}).then(r=>r.status===200?r.json():null).catch(()=>null)
 mrgPreviews.set(key,{until:Date.now()+900000,result})
 }
 const info=await mrgPreviews.get(key).result
 if(!info||!p.isConnected||!p.contains(link)||!(info.image||info.title||info.description))return
 const box=markup('a');box.href=link.href;box.target='_blank';box.rel='noopener noreferrer'
 box.style.cssText='display:block;overflow:hidden;max-width:100%;margin:6px 0;background:#08182566;border-radius:12px;color:inherit;text-decoration:none;overflow-wrap:anywhere'
 if(/^data:image\/(png|webp|jpeg);base64,/.test(info.image)){
 const img=markup('img');img.alt='';img.style.cssText='display:block;width:100%;aspect-ratio:1.91;object-fit:cover';img.onerror=()=>img.remove();img.src=info.image;box.append(img)
 }
 for(const [txt,lines,bold] of [[info.title,2,true],[info.description,3,false],['🔗 '+url.hostname,2,false]]){
 if(!txt)continue
 const row=markup('span',txt);row.style.cssText='display:-webkit-box;-webkit-box-orient:vertical;overflow:hidden;margin:7px 10px;-webkit-line-clamp:'+lines+';font-weight:'+(bold?700:400)+';font-size:'+(bold?'1em':'.88em')
 box.append(row)
 }
 p.before(box)
 }catch{}
}
function mrgLinksChat(corpo){
 for(const node of Array.from(corpo.childNodes)){
   if(node.nodeType!==3)continue;
   const txt=node.data,parts=[];
   let last=0;
   for(const hit of txt.matchAll(/https?:\/\/[^\s<>"\x60\\]+/gi)){
     if(hit.index && /[\w@]/.test(txt[hit.index-1]))continue;
     let raw=hit[0].replace(/[.,;:!?'…“”‘’]+$/u,'');
     while(/[)\]}]$/.test(raw)){
       const end=raw.slice(-1),open={')':'(',']':'[','}':'{'}[end];
       if(raw.split(end).length<=raw.split(open).length)break;
       raw=raw.slice(0,-1);
     }
     let url;
     try{url=new URL(raw)}catch{continue}
     if(!['https:','http:'].includes(url.protocol)||url.username||url.password||/[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/.test(raw))continue;
     const a=markup('a',raw);
   a.href=url.href;a.target='_blank';a.rel='noopener noreferrer';
   a.style.cssText='color:#99eaff;text-decoration:underline;text-underline-offset:3px;overflow-wrap:anywhere';
   let start=null,skip=false;
   a.addEventListener('pointerdown',e=>{start=[e.clientX,e.clientY];skip=false});
   a.addEventListener('pointermove',e=>{if(start&&Math.hypot(e.clientX-start[0],e.clientY-start[1])>10)skip=true});
   a.addEventListener('pointercancel',()=>{skip=true;start=null});
   a.addEventListener('pointerup',()=>{start=null});
   a.addEventListener('contextmenu',()=>{skip=true});
   a.addEventListener('click',e=>{if(skip&&e.detail)e.preventDefault();e.stopPropagation()});

     parts.push(txt.slice(last,hit.index),a);last=hit.index+raw.length;
   }
   if(parts.length){node.replaceWith(...parts,txt.slice(last));queueMicrotask(()=>{if(corpo.isConnected)mrgPreview(corpo)})}
 }
}
const markup=(tag,t)=>{const x=document.createElement(tag);if(t!==undefined)x.textContent=t;return x};
const error=(e)=>String(e?.message||e||'Falha de conexão.').replace('Comunidade ativa em outro celular','Comunidade ativa em outro aparelho').replace('Sessão móvel inválida','Sessão da Comunidade inválida');
const deny=(e)=>/Sem acesso ao piloto|Entre no MRG/i.test(error(e));
const revoke=()=>{for(const url of urls)URL.revokeObjectURL(url);urls.clear()};
const keyMute=()=> 'mrg-chat-mute-v1:'+who;
const trocaMobile=(e)=>/Comunidade ativa em outro aparelho|Sessão da Comunidade inválida/i.test(error(e));
let expulsando=false;
function voltarParaLoginMobile(e){
 if(!podeEnviar||expulsando||!trocaMobile(e))return false;
 expulsando=true;reset();show('login',true);show('trocar',false);say(error(e));
 chat.auth.signOut({scope:'local'}).catch(()=>{}).finally(()=>{expulsando=false;});
 return true;
}
async function rpc(acao,p={}){
 const sala=p.canal==='privado-grupo'&&p.sala_tipo&&['ler','confirmar','enviar','reservar','editar_minha','apagar_uma'].includes(acao);
 const payload=sala?{...p,tipo_midia:p.tipo,tipo:p.sala_tipo,app_movel:podeEnviar}:{...p,app_movel:podeEnviar};
 const mention=acao==='enviar'?window.mrgMencoesPayload?.(payload):null;
 const {data,error}=await chat.rpc(mention?'mrg_comunidade_alertas_v3':sala?'mrg_comunidade_conversa_v2':'mrg_comunidade_piloto',{p_acao:acao,p:mention?{...payload,...mention}:payload});
 if(error){voltarParaLoginMobile(error);throw error;}return data;
}
async function ativarNesteCelular(nova){
 if(!podeEnviar)return;
 const {error}=await chat.rpc('mrg_comunidade_mobile',{p_novo:!!nova});
 if(error){voltarParaLoginMobile(error);throw error;}
}
function scopeData(){return {canal,pessoa,...(canal==='privado-grupo'?window.mrgSalasContext?.()||{}:{})}}
function erase(){window.mrgCameraChat?.close();window.mrgFotoMensagem?.close();window.mrgEventosLimpar?.();disciplina.limpar();limparPin();fecharMenuMsg();fecharInfo();window.mrgTools?.reset();window.mrgMencoesReset?.();mrgJumpPrev=null;version++;limparVozDoChat();visto?.disconnect();cards.clear();filaRec.clear();clearTimeout(confirmaTimer);last=null;sig='';prev=[];novas=[];mais=false;show('anteriores',false);revoke();$('stream').replaceChildren()}
function reset(){mrgLimparUsoAdmin();disciplina.sair();
 $('perfilInicial').close();$('formInicial').reset();$('avisoInicial').textContent='';
 window.mrgAlertasLogout?.();window.mrgSalasReset?.();
 fecharCartaoEGrupo();fotoGrupoAtual=null;fotosGrupo.clear();pintarFotoGrupo();document.body.classList.remove('mrg-fio');$('menuFio').open=false;$('menuLista').open=false;$('menuDiretas').open=false;if($('dialogFotoPerfil').open)$('dialogFotoPerfil').close();retornoSuporte='';marcaGrupo=null;fecharZerarGrupo();fecharContatoGrupo();fecharTecladosEmoji();diretoLimpar();directFotos.clear();directFotosDono='';fecharMenuMsg();ativo=false;adm=false;grupo=false;canal=entradaSuporte?'adm':'lista';pessoa='';scope++;erase();
 $('fala').value='';limparMidia();$('pessoa').replaceChildren(new Option('Escolha uma conversa',''));show('com',false);show('toast',false);
}
const prazos={'0':'Manter','1':'24 horas','7':'7 dias','30':'30 dias'};
let dias=0;
function setPrazo(d){dias=Number(d)||0;$('prazo').value=String(dias);$('prazoAtual').textContent=prazos[dias];}
function ajustarTopoGrupo(){
 const ativoGrupo=grupoDeInfo()&&!$('fio').hidden;
 const salaGrupo=ativoGrupo&&canal==='privado-grupo';
 document.body.classList.toggle('grupoCompacto',ativoGrupo);
 const menu=$('menuFioItens'),roster=$('mrgSalaRIntegrantes'),gestao=$('mrgSalaMembros');
 for(const el of [roster,gestao]){
   if(salaGrupo&&el.parentNode!==menu){
    el._retorno=document.createComment('grupo');el.before(el._retorno);menu.prepend(el)
   }else if(!salaGrupo&&el._retorno){
    el.open=false;el._retorno.replaceWith(el);el._retorno=null
   }
 }
 if(!ativoGrupo)return;
 show('fotoGrupoBarra',false);show('verLivre',false);show('titulo',true);show('menuFio',true);
 $('titulo').textContent=salaGrupo?$('mrgSalaNome').textContent:'Grupo Livre';
 $('voltarConversas').textContent='‹';
 if(!$('buscarGrupoMenu')){
  const b=markup('button','Buscar mensagens');b.type='button';b.id='buscarGrupoMenu';
  b.onclick=()=>{$('menuFio').open=false;$('fio').querySelector('.search7')?.click()};
  menu.prepend(b)
 }
}
function nav(){
 const lista=canal==='lista', g=canal==='geral', pv=canal==='adm', dir=canal==='direto', sala=canal==='privado-grupo'&&!!window.mrgSalasUsaFio?.(), fio=g||pv&&(!adm||!!pessoa)||sala;
 show('privDireto',dir);show('ajustesChat',lista);$('direto').disabled=!grupo;
 show('convLista',lista);show('voltarConversas',!lista);show('fio',fio);if(!lista)$('menuLista').open=false;if(!dir)$('menuDiretas').open=false;
 show('titulo',fio&&!sala&&!(g&&grupo));show('menuFio',fio&&!sala);
 const finSomente=sala&&scopeData().sala==='df902bbc-2fdf-4938-b598-c8785f51c5bc';
 document.body.classList.toggle('mrg-fio',fio&&podeEnviar&&!finSomente);
 if(!fio)$('menuFio').open=false;
 show('fotoGrupoBarra',g&&grupo);show('grupoNoMenu',g&&grupo);show('verLivre',g&&grupo);
 $('fotoGrupoLista').disabled=!grupo;
 $('geral').disabled=!grupo;$('infoGrupo').textContent=grupo?'Todos os associados ativos · Histórico completo':'Piloto: o grupo ainda não está liberado para esta conta';
 $('privNome').textContent=adm?'Caixa de suporte':'Suporte ADM';
 show('inbox',adm&&pv&&!pessoa);show('env',fio&&podeEnviar&&!finSomente);show('envBloqueado',fio&&!podeEnviar&&!finSomente);show('prazoWrap',g);show('zerarGrupo',false);show('limparAdm',adm&&pv&&!!pessoa);
 const sel=$('pessoa');const nm=sel.options[sel.selectedIndex]?.label;
 $('titulo').textContent=g?'Grupo Livre':adm&&pessoa?(nm||'Conversa privada'):'Falar com o ADM';
 const volta=adm&&pv&&pessoa?(retornoSuporte==='geral'?'‹ Grupo Livre':'‹ Caixa de suporte'):'‹ Conversas';
 $('voltarConversas').textContent=document.body.classList.contains('mrg-fio')?'‹':volta;
 $('voltarConversas').setAttribute('aria-label',volta.replace(/^‹\s*/,''));
 window.mrgSalasNav?.();ajustarTopoGrupo();window.mrgEventosNav?.();window.mrgAlertasPintar?.();
}
function notify(){
 if($('mute').checked||document.visibilityState!=='visible')return;
 $('toast').textContent='Nova mensagem na Comunidade';show('toast',true);clearTimeout(toastTimer);toastTimer=setTimeout(()=>show('toast',false),3200);
}
// A mensagem permanece no servidor; a ocultação é pessoal, neste aparelho. A mesma chave mantém exclusões locais anteriores.
function chaveAvisosApagados(direta){
 if(!who)return null;
 const ctx=direta?['direto',directAtual?.id]:[canal,pessoa,scopeData().sala??null,scopeData().sala_tipo??null,scopeData().associado??null];
 return 'mrg-chat-avisos-apagados-v1:'+JSON.stringify([who,...ctx]);
}
function avisosApagados(direta){
 const chave=chaveAvisosApagados(direta);if(!chave)return new Set();
 try{const ids=JSON.parse(localStorage.getItem(chave)||'[]');return new Set(Array.isArray(ids)?ids.map(String):[]);}catch{return new Set();}
}
function filtrarAvisosApagados(rows,direta){
 const ocultos=avisosApagados(direta);
 return rows.filter(x=>!ocultos.has(String(x.id)));
}
function ocultarAvisoApagado(m){
 if(!m?.x||!ativo||m.ver!==version||m.direta&&directAtual?.id!==m.idDireto)return;
 const chave=chaveAvisosApagados(m.direta);if(!chave)return;
 try{
  const ids=avisosApagados(m.direta);ids.add(String(m.x.id));
  localStorage.setItem(chave,JSON.stringify([...ids]));
 }catch{$('menuLegenda').textContent='Não foi possível salvar a exclusão neste aparelho.';return;}
 fecharMenuMsg();
 if(m.direta)pintarDireto(directRecentes);else {if(pinEstado?.id===m.x.id){$('pinGrupo').hidden=true;$('pinGrupo').textContent='';}renderAtual();}
}
function render(rows){
 rows=filtrarAvisosApagados(rows,false);
 const stream=$('stream'),atEnd=stream.scrollHeight-stream.scrollTop-stream.clientHeight<85,scroll=stream.scrollTop,first=cards.size===0;
 const validos=new Set(rows.map(x=>x.id));
 for(const [id,e] of cards)if(!validos.has(id)){visto?.unobserve(e.card);e.card.remove();if(e.url){URL.revokeObjectURL(e.url);urls.delete(e.url);}cards.delete(id);}
 if(!rows.length){stream.replaceChildren(markup('p','Nenhuma mensagem neste canal.'));return;}
 if(first)stream.replaceChildren();
 let pos=stream.firstElementChild;
 for(const x of rows){
   let e=cards.get(x.id);
   if(e&&((e.row.revisao||'0')!==(x.revisao||'0')||!!e.row.apagada!==!!x.apagada)){
      if(e.card===pos)pos=pos.nextElementSibling;
      visto?.unobserve(e.card);e.card.remove();if(e.url){URL.revokeObjectURL(e.url);urls.delete(e.url);}cards.delete(x.id);e=null;
   }
   if(!e){e=criarMensagem(x);cards.set(x.id,e);if(!x.minha&&!x.arquivo||e.autoFoto)visto?.observe(e.card);}
   else {x.meu_recibo=Math.max(x.meu_recibo||0,e.row.meu_recibo||0);e.row=x;rotulo(e,x);}
   window.mrgTools?.decorate(e.card,x,false);
   if(e.card===pos)pos=pos.nextElementSibling;else stream.insertBefore(e.card,pos);
   if(x.minha){
     const n=x.recibo||1,foi=x.tipo==='audio'?'Reproduzida':x.arquivo?'Visualizada':'Lida';
     const label=n===3?foi:n===2?'Entregue':'Enviada';
     e.check.textContent=n===1?'✓':'✓✓';e.check.dataset.estado=n;
     e.check.title=label+((canal==='geral'||canal==='privado-grupo')&&n>1?(x.coletivo?' por todos':' por pelo menos uma pessoa'):'');e.check.setAttribute('aria-label',e.check.title);
   }else confirmar(x,2);
 }
 const minhaFotoNova=last!==null&&rows.some(x=>x.id>last&&x.minha&&x.tipo==='image'&&canal==='geral');
 if(rows.some(x=>x.id>last)||first)stream.scrollTop=atEnd||first||minhaFotoNova?stream.scrollHeight:scroll;
 requestAnimationFrame(revisarVisiveis);
}
const fotosGrupo=new Map();
function desenharAvatar(el,dados,nome){
 const letras=String(nome||'MRG').trim().split(/\s+/).slice(0,2).map(s=>s.charAt(0)).join('').toUpperCase()||'•';
 const foto=typeof dados==='string'&&dados.startsWith('/9j/')?dados:'';
 const key=foto||letras;if(el._avatar===key)return;el._avatar=key;
 if(!foto){el.textContent=letras;return;}
 const img=markup('img');img.alt='';img.decoding='async';img.src='data:image/jpeg;base64,'+foto;
 img.onerror=()=>{if(el._avatar===key){el._avatar=letras;el.textContent=letras;}};
 el.replaceChildren(img);
}
function guardarFotos(fotos){
 for(const [id,dados] of Object.entries(fotos||{}))fotosGrupo.set(id,dados);
 while(fotosGrupo.size>200)fotosGrupo.delete(fotosGrupo.keys().next().value);
}
function redimensionarConversa(){
 const vv=window.visualViewport;
 if(vv&&vv.scale===1)document.documentElement.style.setProperty('--mrg-chat-altura',Math.round(vv.height)+'px');
 else document.documentElement.style.removeProperty('--mrg-chat-altura');
}
window.visualViewport?.addEventListener('resize',redimensionarConversa);redimensionarConversa();
document.addEventListener('click',e=>{for(const id of ['menuFio','menuLista','menuDiretas']){const menu=$(id);if(menu.open&&!menu.contains(e.target))menu.open=false;}});
document.addEventListener('keydown',e=>{if(e.key==='Escape')for(const id of ['menuFio','menuLista','menuDiretas']){const menu=$(id);if(menu.open){menu.open=false;menu.querySelector('summary').focus();}}});
let retornoSuporte='',alvoGrupo=null,marcaGrupo=null,zerandoGrupo=false;
const podeChamarDoGrupo=x=>!!(ativo&&adm&&podeEnviar&&canal==='geral'&&!x.minha&&!x.selo_adm&&x.email_adm);
function fecharContatoGrupo(){
 alvoGrupo=null;
 if($('contatoGrupo').open)$('contatoGrupo').close();
}
function abrirSuportePessoa(x,voltar=''){
 $('menuFio').open=false;say('');
 fecharTecladosEmoji();diretoLimpar();fecharMenuMsg();
 canal='adm';retornoSuporte=voltar;pessoa=x.pessoa;
 $('fala').value='';limparMidia();
 const sel=$('pessoa');
 if(![...sel.options].some(o=>o.value===pessoa))sel.append(new Option(x.nome,pessoa));
 sel.value=pessoa;
 erase();nav();tick(true);
}
$('contatoGrupo').addEventListener('close',()=>{if(!$('contatoGrupo').open)alvoGrupo=null;});
$('conversarGrupo').onclick=async()=>{
 const a=alvoGrupo,b=$('conversarGrupo');
 if(!a||!podeChamarDoGrupo(a.row))return;
 b.disabled=true;
 try{
   const x=await rpc('localizar',{email:a.row.email_adm});
   if(alvoGrupo!==a||a.ver!==version||!podeChamarDoGrupo(a.row))return;
   fecharContatoGrupo();abrirSuportePessoa({...x,nome:a.row.nome||x.nome},'geral');
 }catch(e){if(alvoGrupo===a){fecharContatoGrupo();say(error(e));}}
 finally{b.disabled=false;}
};
function rotulo(e,x){
 e.nome.textContent=(x.nome||'Associado')+(x.selo_adm?' · ADM':'');
 if(e.avatar){desenharAvatar(e.avatar,fotosGrupo.get(x.foto_id),x.nome);if(e.avatar.tagName==='BUTTON')e.avatar.setAttribute('aria-label','Ver perfil de '+(x.nome||'associado'));}
 if(e.email)e.email.textContent=x.email_adm||'';
}
function formatarTempo(sec){return Number.isFinite(sec)?Math.floor(sec/60)+':'+String(Math.floor(sec%60)).padStart(2,'0'):'–:––';}
function criarMensagem(x){
 const card=markup('div');card.className='message'+(x.minha?' mine':'');card.dataset.id=x.id;
 const time=new Intl.DateTimeFormat('pt-BR',{dateStyle:'short',timeStyle:'short'}).format(new Date(x.criado));
 const contato=podeChamarDoGrupo(x);
 const nome=markup(contato?'button':'small'),email=adm?markup('small'):null,header=markup('small',time);
 if(contato){
   nome.type='button';nome.setAttribute('aria-haspopup','dialog');
   nome.onclick=()=>{
     const row=cards.get(x.id)?.row||x;
     if(!podeChamarDoGrupo(row))return;
     fecharMenuMsg();alvoGrupo={row,ver:version};
     $('conversarGrupo').textContent='Conversar com '+(row.nome||'o associado');
     if(!$('contatoGrupo').open)$('contatoGrupo').showModal();
   };
 }
 nome.className='nomeMsg';header.className='metaMsg';if(email)email.className='emailAdm';
 const check=markup('span');check.className='recibo';if(x.minha)header.append(check);
 const autor=markup('div'),avatar=canal==='geral'?markup(x.apagada?'span':'button'):null;
 autor.className='autor-linha';
 if(avatar){
   avatar.className='avatar-foto';
   if(x.apagada)avatar.setAttribute('aria-hidden','true');
   else {avatar.type='button';avatar.classList.add('avatar-abrir');avatar.setAttribute('aria-haspopup','dialog');avatar.onclick=()=>abrirCartaoPerfil(cards.get(x.id)?.row||x);}
   autor.append(avatar);
 }
 autor.append(nome);card.append(autor);if(email)card.append(email);
 const e={card,check,nome,email,avatar,hora:time,row:x,url:null,autoFoto:(canal==='geral'||canal==='privado-grupo')&&x.tipo==='image'&&!!x.arquivo};rotulo(e,x);
 if(x.texto){
   const corpo=markup('p',x.texto);card.append(corpo);
   const marca='🔴 ACOMPANHAMENTO AO VIVO';
   if(!x.apagada && (canal==='geral'||canal==='privado-grupo') &&
      /^MRG \| Análise e Integrações\n(?:Lista Pancada · )?(?:1WIN|Aposta Boom)\n🔴 ACOMPANHAMENTO AO VIVO\n/.test(x.texto)
      && corpo.animate && !window.matchMedia('(prefers-reduced-motion: reduce)').matches){
     const pos=x.texto.indexOf(marca),ponto=markup('span','🔴');
     corpo.replaceChildren(x.texto.slice(0,pos),ponto,x.texto.slice(pos+'🔴'.length));
     ponto.animate([{opacity:1},{opacity:0.42},{opacity:1}],{duration:2200,iterations:Infinity});
   }
   if(!x.apagada)mrgLinksChat(corpo);
 }if(x.apagada){const aviso=markup('p',x.por_adm?'Mensagem apagada pelo administrador':'Mensagem apagada');aviso.className='muted';card.append(aviso);}else if(x.editada)header.prepend('Editada · ');
 if(x.arquivo){
   const line=markup('p'),b=markup('button',x.tipo==='audio'?'Abrir áudio':x.tipo==='image'?'Ver foto':'Abrir vídeo');
   b.type='button';if(x.tipo==='audio'){b.textContent='▶ Ouvir áudio';b.className='vozAbrir';}
   if(e.autoFoto){line.className='fotoNoBalao';line.textContent='Carregando foto…';e.fotoEstado='pendente';}
   else line.append(b);
   card.append(line);
   function tentarNovamente(){
     e.fotoEstado='falhou';e.fotoCarregada=null;b.disabled=false;
     if(e.autoFoto)b.textContent='Recarregar foto';
     line.replaceChildren(b);
   }
   const carregar=async()=>{
     if(b.disabled)return;b.disabled=true;if(!e.autoFoto)say('');
     if(e.autoFoto){e.fotoEstado='carregando';line.textContent='Carregando foto…';}
     const tentativa=x.tipo==='audio'?++sequenciaVoz:0;
     if(tentativa&&vozAtiva)vozAtiva.pause();
     try{
       const data=await baixarMidia(x.arquivo);
       if(!line.isConnected||!ativo)return;
       const url=URL.createObjectURL(data);urls.add(url);e.url=url;
       const v=markup(x.tipo==='image'?'img':x.tipo);
       const falhou=()=>{if(!line.isConnected)return;if(!e.autoFoto)say(x.tipo==='audio'?'O áudio chegou, mas este aparelho não conseguiu reproduzir o formato.':'O arquivo chegou, mas não pôde ser aberto.');URL.revokeObjectURL(url);urls.delete(url);e.url=null;tentarNovamente();};
       v.addEventListener('error',falhou,{once:true});
       if(x.tipo==='image'){
         v.className='midiaImagem';v.alt='Foto enviada no chat';window.mrgFotoMensagem?.bind(v);
         const stream=$('stream'),posicao=stream.scrollTop,fundo=stream.scrollHeight-posicao-stream.clientHeight<85;
         v.addEventListener('load',()=>{
          if(!v.isConnected)return;
          if(e.autoFoto){
           e.fotoEstado='pronta';e.fotoCarregada=v;
           if(fundo&&Math.abs(stream.scrollTop-posicao)<85)stream.scrollTop=stream.scrollHeight;
           if(noQuadro(v)&&!document.querySelector('dialog[open]'))confirmar(e.row,3);
          }else if(grupoDeInfo()){
           e.fotoCarregada=v;if(noQuadro(v)&&!document.querySelector('dialog[open]'))confirmar(e.row,3);
          }else confirmar(e.row,3);
          if(!e.autoFoto)window.mrgFotoMensagem?.open(v);
         },{once:true});
       }else{
         v.controls=true;v.preload='metadata';if(x.tipo==='video')v.playsInline=true;
         v.addEventListener('timeupdate',()=>{if(!v.isConnected)return;
          if(!grupoDeInfo()){if(v.currentTime>0.2)confirmar(e.row,3);return;}
          if(x.tipo==='video'&&(!noQuadro(v)||document.querySelector('dialog[open]')))return;
          let played=0;for(let i=0;i<v.played.length;i++)played+=v.played.end(i)-v.played.start(i);
          if(played>0.2)confirmar(e.row,3);});
       }
       if(x.tipo==='audio'){
         v.controls=false;v.hidden=true;
         const player=markup('span'),play=markup('button','▶'),seek=markup('input'),dur=markup('small','–:––');
         player.className='voz';play.type='button';play.setAttribute('aria-label','Reproduzir áudio');
         seek.type='range';seek.min='0';seek.max='1';seek.step='0.01';seek.value='0';seek.disabled=true;seek.setAttribute('aria-label','Posição no áudio');
         const salvo=Number(x.voz_ms)>0&&Number(x.voz_ms)<=26000?Number(x.voz_ms)/1000:0;
         let amostras=0, origem=0, modoRelogio=false, total=0, tocado=0, desde=null, finalizado=false;
         if(!salvo&&/mp4|m4a|aac/.test(data.type)&&typeof data.arrayBuffer==='function')
           data.arrayBuffer().then(b=>{amostras=duracaoAmostrasMp4(b);pintar();}).catch(()=>{});
         function congelar(){if(desde!==null){tocado+=(performance.now()-desde)/1000;desde=null;}}
         const pintar=()=>{
           const bruta=Number.isFinite(v.duration)&&v.duration>0?v.duration:0;
           const inicio=v.seekable.length>0?v.seekable.start(0):0;
           const normal=bruta>inicio?bruta-inicio:bruta;
           total=amostras&&(!normal||Math.abs(normal-amostras)>1.5)?amostras:(salvo&&(!normal||Math.abs(normal-salvo)>1.5)?salvo:normal||amostras||salvo);
           origem=inicio>0&&bruta>inicio&&Math.abs(bruta-inicio-total)<=1.5?inicio:0;
           modoRelogio=total>0&&Math.abs((bruta-origem)-total)>1.5;
           const corrido=tocado+(desde===null?0:(performance.now()-desde)/1000);
           const agora=finalizado?total:Math.min(total||Infinity,modoRelogio?corrido:Math.max(0,v.currentTime-origem));
           seek.disabled=!total||modoRelogio;
           if(total){seek.max=String(total);seek.value=String(agora);}
           dur.textContent=formatarTempo(agora)+(total?' / '+formatarTempo(total):'');
           play.textContent=v.paused?'▶':'❚❚';play.setAttribute('aria-label',v.paused?'Reproduzir áudio':'Pausar áudio');
         };
         play.onclick=()=>{if(v.paused){sequenciaVoz++;assumirVoz(v);if(finalizado){tocado=0;finalizado=false;try{v.currentTime=origem}catch{}}v.play().catch(()=>say('Toque em reproduzir para ouvir.'));}else v.pause();};
         seek.oninput=()=>{tocado=Number(seek.value);finalizado=false;if(desde!==null)desde=performance.now();v.currentTime=origem+tocado;};
         v.addEventListener('play',()=>assumirVoz(v));
         v.addEventListener('playing',()=>{if(desde===null)desde=performance.now();pintar();});
         v.addEventListener('ended',()=>{
           if(vozAtiva===v)vozAtiva=null;
           URL.revokeObjectURL(url);urls.delete(url);e.url=null;
           if(line.isConnected){b.disabled=false;line.replaceChildren(b);}
         },{once:true});
         for(const evt of ['pause','waiting','ended'])v.addEventListener(evt,()=>{congelar();if(evt==='ended')finalizado=true;pintar();});
         for(const evt of ['loadedmetadata','durationchange','play','timeupdate'])v.addEventListener(evt,pintar);
         player.append(play,seek,dur,v);line.replaceChildren(player);
       }else line.replaceChildren(v);
       v.src=url;
       if(x.tipo==='audio'&&tentativa===sequenciaVoz){assumirVoz(v);v.play().catch(()=>{});}
       else if(x.tipo==='video')v.play().catch(()=>{});
     }catch(err){if(line.isConnected){if(!e.autoFoto)say(error(err));tentarNovamente();}}
   };
   b.onclick=carregar;
   if(e.autoFoto)e.carregarFoto=carregar;
 }
 card.append(header);
 ativarMenuMensagem(card,()=>cards.get(x.id)?.row||x,false);
 if(x.apagada)botaoAvisoApagado(card);
 return e;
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
window.mrgSalasRender=(rows)=>{
 if(!ativo||canal!=='privado-grupo'||!window.mrgSalasUsaFio?.())return;
 const next=rows.map(x=>rowKey(x)+JSON.stringify(x.extras)+':'+(x.arquivo||'')).join(',');
 if(next!==sig||!$('stream').childElementCount){
  if(last!==null&&rows.some(x=>!x.minha&&x.id>last))notify();
  sig=next;if(novas.length===0&&prev.length===0)mais=rows.length===40;
  if(prev.length&&rows.length)prev=prev.filter(i=>i.id<rows[0].id);
  if(!rows.length&&prev.length){prev=[];mais=false;}
  novas=rows;renderAtual();
 }
 if(rows.length)last=Math.max(last??0,rows.at(-1).id);
};
window.mrgSalasClear=()=>erase();
window.mrgIrMencao=async id=>{
 const ver=version;const card=()=>$('stream').querySelector('[data-id="'+Number(id)+'"]');
 if(!card()){
  const geral=canal==='geral';
  const r=await rpc('ler',{...scopeData(),antes:Number(id)+1,com_marca:geral,com_fotos:geral});
  if(ver!==version)return false;
  const rows=Array.isArray(r)?r:r?.linhas||[];
  if(!rows.some(x=>Number(x.id)===Number(id)))return false;
  if(geral)guardarFotos(r?.fotos);
  if(mrgJumpPrev===null)mrgJumpPrev=prev.slice();
  const current=new Set(novas.map(x=>x.id));
  prev=[...new Map(prev.concat(rows).filter(x=>!current.has(x.id)).map(x=>[x.id,x])).values()].sort((a,b)=>a.id-b.id);
  renderAtual();
 }
 const el=card();if(!el)return false;
 el.scrollIntoView({block:'center',behavior:'smooth'});el.classList.add('mrg-destaque-mencao');
 setTimeout(()=>el.classList.remove('mrg-destaque-mencao'),2100);return true;
};
window.mrgUltimasMencao=()=>{if(mrgJumpPrev!==null){prev=mrgJumpPrev;mrgJumpPrev=null;renderAtual();}$('stream').scrollTop=$('stream').scrollHeight;};
window.addEventListener('scroll',revisarVisiveis,{passive:true});
$('stream').addEventListener('scroll',revisarVisiveis,{passive:true});
function renderCaixa(){
 const area=$('caixaLista'), filtro=$('buscarCaixa').value.trim().toLocaleLowerCase('pt-BR');area.replaceChildren();
 const listas=caixaAtual.filter(x=>x.nome.toLocaleLowerCase('pt-BR').includes(filtro));
 if(!listas.length)area.append(markup('p',filtro?'Nenhuma conversa encontrada.':'Nenhuma conversa nesta caixa.'));
 for(const item of listas){
   const b=markup('button');b.type='button';b.className='conv-linha conv-caixaLinha';
   const img=markup('span',item.nome.trim().split(/\s+/).slice(0,2).map(x=>x[0]).join('').toUpperCase()||'•');img.className='conv-avatar';img.setAttribute('aria-hidden','true');
   const txt=markup('span');txt.className='conv-resumo';txt.append(markup('strong',item.nome),markup('small',item.previa||'Conversa privada'));if(item.email_adm){const em=markup('small',item.email_adm);em.className='emailAdm';txt.append(em);}
   b.dataset.alerta='adm:'+item.pessoa;
   const hora=markup('small',item.criado?new Intl.DateTimeFormat('pt-BR',{hour:'2-digit',minute:'2-digit'}).format(new Date(item.criado)):'');hora.className='conv-hora';
   b.append(img,txt,hora);b.onclick=()=>{pessoa=item.pessoa;$('pessoa').value=pessoa;erase();nav();tick(true)};area.append(b);
 }
 window.mrgAlertasPintar?.();
}
// Avisos privados e moderação. O servidor determina identidade, papel, grupo e duração.
const disciplina=(()=>{
 const lote=new Set(),area=markup('div'),priv=markup('div'),dlg=markup('dialog'),miolo=markup('div');
 let estado={},geracao=0,ultima=0,seq=0,consulta=0;
 const ops=markup('div');ops.id='acoesGrupoCompactas';$('menuFioItens').append(ops);
 ops.addEventListener('click',()=>{$('menuFio').open=false});
 area.hidden=priv.hidden=true;
 area.style.cssText=priv.style.cssText='max-height:22vh;overflow:auto;flex:none;background:#152c40;color:white;padding:5px;border-radius:8px';
 $('anteriores').before(area);$('comBarra').after(priv);
 dlg.style.cssText='max-width:min(430px,93vw);max-height:78vh;overflow:auto;color:#f2f6fa;background:#102235;border-radius:12px';
 document.body.append(dlg);
 const botao=(t,fn)=>{
  const b=markup('button',t);b.type='button';
  b.onclick=async()=>{b.disabled=true;try{await fn()}catch(e){if(dlg.open)miolo.prepend(markup('p',error(e)));else say(error(e))}finally{b.disabled=false}};
  return b;
 };
 dlg.append(botao('Fechar',()=>dlg.close()),miolo);
 async function chamar(acao,p={}){
  const {data,error:err}=await chat.rpc('mrg_disciplina_v5',{p:{acao,...p}});
  if(err)throw err;
  return data;
 }
 function limpar(){
  fecharZerarGrupo();geracao++;estado={};lote.clear();ops.replaceChildren();area.replaceChildren();area.hidden=true;
  if(dlg.open)dlg.close();miolo.replaceChildren();
  $('stream').style.removeProperty('display');
  $('env').inert=false;
 }
 function sair(){limpar();ultima=0;seq++;priv.replaceChildren();priv.hidden=true}
 async function avisos(){
  const n=++seq,lista=await chamar('avisos');
  if(!ativo||seq!==n||!Array.isArray(lista))return;
  priv.replaceChildren();priv.hidden=!lista.length;
  for(const a of lista)priv.append(markup('p',a.corpo),botao('Ciente',async()=>{await chamar('ciente',{id:a.id});await avisos()}));
 }
 const grupo=()=>scopeData().sala||null;
 async function historico(registrar=false){
  const g=geracao,sala=grupo(),lista=await chamar('historico',{sala});
  if(g!==geracao||!ativo)return;
  miolo.replaceChildren(markup('h3',registrar?'Registrar ocorrência':'Histórico de moderação'));
  const motivo=markup('textarea');motivo.placeholder='Motivo obrigatório';motivo.maxLength=300;
  const escolha=markup('select');
  if(registrar){
   const novo=markup('option','Nova ocorrência');novo.value=crypto.randomUUID();escolha.append(novo);
   for(const i of lista.filter(x=>!x.corrigido_em)){
    const o=markup('option','Vincular · '+i.nome+' · '+new Date(i.hora).toLocaleString('pt-BR')+' · '+i.motivo);
    o.value=i.id;escolha.append(o);
   }
   const ids=[...lote];
   miolo.append(markup('p',ids.length+' mensagem(ns) do mesmo autor. A cada três ocorrências distintas o servidor aplica a penalidade do grupo.'),escolha,motivo,
    botao('Confirmar ocorrência',async()=>{
     if(!motivo.value.trim()){motivo.focus();return}
     if(g!==geracao||!confirm('Registrar esta ocorrência neste grupo?'))return;
     const ret=await chamar('registrar',{ids,sala,caso:escolha.value,motivo:motivo.value});
     if(g!==geracao)return;
     lote.clear();dlg.close();say('Ocorrência registrada · '+ret.numero);pintar();ultima=0;
    }));
  }else{
   if(!lista.length)miolo.append(markup('p','Sem ocorrências.'));
   if(estado.titular)miolo.append(motivo);
   for(const i of lista){
    miolo.append(markup('p',i.nome+' · '+i.numero+' · '+new Date(i.hora).toLocaleString('pt-BR')+' · '+i.moderador+' · '+i.motivo+' · '+i.quantidade+' mensagem(ns)'+(i.fim?' · até '+new Date(i.fim).toLocaleString('pt-BR'):'')+(i.corrigido_em?' · anulada · '+i.correcao:'')));
    if(estado.titular&&!i.corrigido_em)miolo.append(botao('Anular ocorrência',async()=>{
     if(!motivo.value.trim()){motivo.focus();return}
     if(g!==geracao||!confirm('Anular esta ocorrência?'))return;
     await chamar('corrigir',{sala,caso:i.id,motivo:motivo.value});
     if(g===geracao)await historico();
    }));
   }
  }
  if(!dlg.open)dlg.showModal();
 }
 function pintar(){
  ops.replaceChildren();area.replaceChildren();
  const f=estado.fase||0;
  if(f)area.append(markup('p',(f===3?'Sem acesso':'Envio suspenso')+' até '+new Date(estado.fim).toLocaleString('pt-BR')));
  for(const a of estado.publicos||[])area.append(markup('p','Sistema · '+a.corpo));
  if(estado.zerar&&podeEnviar)ops.append(botao('Zerar grupo',()=>{
   if(!grupoDeInfo()||!ativo||zerandoGrupo)return;
   alvoLimpeza={g:grupo(),ver:version,marca:estado.limpeza};
   $('tituloZerarGrupo').textContent='Zerar '+estado.nomeGrupo+' para todos?';
   $('confirmacaoGrupo').value='';$('erroZerarGrupo').textContent='';
   $('confirmarZerarGrupo').disabled=true;$('dialogZerarGrupo').showModal();
  }));
  if(estado.gestor)ops.append(botao('Moderação',()=>historico()));
  if(lote.size)area.append(botao('Registrar lote ('+lote.size+')',()=>historico(true)),botao('Limpar seleção',()=>{lote.clear();pintar()}));
  area.hidden=!area.childElementCount;
  $('env').inert=f>0;
  if(f===3)$('stream').style.setProperty('display','none','important');
  else $('stream').style.removeProperty('display');
 }
 function opcoes(menu,x){
  if(!estado.gestor||x.minha||x.selo_adm)return;
  menu.append(botaoGrupo(lote.has(x.id)?'Retirar do lote':'Selecionar para ocorrência',()=>{
   if(lote.has(x.id))lote.delete(x.id);else if(lote.size<40)lote.add(x.id);
   pintar();
  }));
 }
 async function verificar(){
  if(Date.now()-ultima>15000){ultima=Date.now();avisos().catch(()=>{ultima=0})}
  if(!grupoDeInfo())return true;
  const g=geracao,sala=grupo(),pedido=++consulta;
  try{
   const novo=await chamar('estado',{sala});
   if(g!==geracao||!ativo||pedido!==consulta)return false;
   if(!novo||typeof novo.fase!=='number')return true;
   if((estado.limpeza!=null&&estado.limpeza!==novo.limpeza)||(novo.fase===3&&estado.fase!==3)){erase();fecharCartaoEGrupo();limparMidia()}
   estado=novo;pintar();return novo.fase!==3;
  }catch{return g===geracao&&estado.fase!==3}
 }
 return {opcoes,limpar,sair,verificar,total31:()=>!!estado.zerar&&podeEnviar};
})();

let mrgUsoUltimo=0,mrgUsoIdentidade='',mrgUsoEmCurso=false,mrgEntradaUltimo=0,mrgEntradaIds=[],mrgEntradaEmCurso=false;
function mrgLimparUsoAdmin(){
 mrgUsoUltimo=0;mrgUsoIdentidade='';mrgEntradaUltimo=0;mrgEntradaIds=[];
 $('mrgEntradaAdmin').hidden=true;$('mrgEntradaLista').replaceChildren();
}
async function mrgRegistrarUsoChat(force=false){
 if(!ativo||!who||document.visibilityState!=='visible'||mrgUsoEmCurso)return;
 const plataforma=ios?'IOS':(/Android/i.test(navigator.userAgent)?'ANDROID':(!mobile?'PC':'OUTRO'));
 const forma=standalone&&!inline&&!veioDaP1?'ICONE':'NAVEGADOR';
 const ident=who+':'+plataforma+':'+forma;
 if(!force&&ident===mrgUsoIdentidade&&Date.now()-mrgUsoUltimo<5*60*1000)return;
 mrgUsoIdentidade=ident;mrgUsoUltimo=Date.now();mrgUsoEmCurso=true;
 try{await chat.rpc('mrg_comunidade_registrar_uso_v1',{p_plataforma:plataforma,p_forma:forma});}catch{}finally{mrgUsoEmCurso=false;}
}
async function mrgAvisosEntradaAdmin(force=false,lidos=[]){
 if(!ativo||!adm||canal!=='lista'||document.visibilityState!=='visible'||mrgEntradaEmCurso)return;
 if(!force&&Date.now()-mrgEntradaUltimo<60000)return;
 mrgEntradaUltimo=Date.now();mrgEntradaEmCurso=true;
 const identidade=who;
 try{
  const {data,error}=await chat.rpc('mrg_comunidade_avisos_entrada_v1',{p_lidos:lidos});
  if(error||!data||!ativo||who!==identidade||!adm)return;
  mrgEntradaIds=(data.avisos||[]).map(a=>a.id);
  const lista=$('mrgEntradaLista');lista.replaceChildren();
  $('mrgEntradaTitulo').textContent='🔔 '+data.naolidos+' novo(s) aviso(s) de acesso';
  for(const a of data.avisos||[]){const li=document.createElement('li');li.textContent=(a.nome||'Associado')+(a.tipo==='RETORNO'?' voltou à Comunidade após 30 dias sem acesso.':' entrou na Comunidade pela primeira vez.'); const small=document.createElement('small');small.style.display='block';small.textContent=new Date(a.hora).toLocaleString('pt-BR');li.append(small);lista.append(li);}
  $('mrgEntradaAdmin').hidden=!data.naolidos;
 }catch{}finally{mrgEntradaEmCurso=false;}
}
$('mrgEntradaLidos').onclick=()=>mrgAvisosEntradaAdmin(true,mrgEntradaIds.slice());

async function tick(force=false){
 if(!ativo||(!force&&document.visibilityState!=='visible'))return;
 if(!await disciplina.verificar())return;
 void mrgRegistrarUsoChat();if(canal==='lista')void mrgAvisosEntradaAdmin();
 if(canal==='privado-grupo'){await window.mrgSalasTick?.(force);return;}
 if(canal==='lista')void window.mrgSalasTick?.(force);
 if(canal==='direto'){await diretoAtualizar();return;}
 if(busy)return;
 busy=true;const ver=version;const you=scope;
 try{
 if(canal==='lista'){const x=await rpc('status');if(ver===version){grupo=!!x.grupo;modLivre=!!x.mod_livre;setPrazo(x.dias);nav();sincronizarFotoGrupo(x.grupo_foto_id)}return;}
 if(adm&&canal==='adm'){await inbox(ver);if(ver!==version)return;if(!pessoa){$('stream').textContent='Selecione um associado ou abra uma conversa pelo e-mail.';return;}}
 const geral=canal==='geral';
 const resposta=await rpc('ler',{...scopeData(),assinatura:sig,com_marca:geral,com_fotos:geral,com_grupo_foto:geral});
 if(ver!==version||you!==scope||!ativo)return;
 if(geral&&resposta&&!Array.isArray(resposta)){
   sincronizarFotoGrupo(resposta.grupo_foto_id);
   const mudou=marcaGrupo!==null&&resposta.marca!==marcaGrupo;
   marcaGrupo=resposta.marca;
   if(mudou){fecharCartaoEGrupo();fecharContatoGrupo();fecharMenuMsg();erase();return;}
 }
 const rows=Array.isArray(resposta)||resposta===null?resposta:resposta.linhas;
 if(rows===null)return;
 if(geral&&rows.length===0&&prev.length){prev=[];mais=false;}
 if(geral)guardarFotos(resposta?.fotos);
 const next=rows.map(x=>rowKey(x)+(geral?':'+(x.foto_id||''):'')).join(',');
 if(next!==sig||!$('stream').childElementCount){
  if(!force&&last!==null&&rows.some(x=>!x.minha&&x.id>last))notify();
  sig=next;if(novas.length===0&&prev.length===0)mais=rows.length===40;
  if(prev.length&&rows.length){const borda=rows[0].id;prev=prev.filter(i=>i.id<borda);}
  novas=rows;renderAtual();}
 if(rows.length)last=Math.max(last??0,rows.at(-1).id);
 }catch(e){if(you!==scope)return;if(deny(e)){reset();show('login',false);}say(error(e));}
 finally{busy=false;if(ativo&&ver!==version&&canal!=='direto')tick(true)}
}
function switchTo(c,carregar=true){fecharCartaoEGrupo();$('menuFio').open=false;say('');retornoSuporte='';fecharZerarGrupo();fecharContatoGrupo();fecharTecladosEmoji();diretoLimpar();fecharMenuMsg();canal=c;pessoa='';$('fala').value='';limparMidia();erase();nav();if(carregar)tick(true)}
async function enter(nova=false){
 if((!mobile&&!inline&&!desktopDireto)||expulsando)return;
 try{
  const {data,error}=await chat.auth.getSession();if(error)throw error;
  if(!data.session){reset();show('cadastroPorta',!inline);show('login',!inline);if(inline)say('Entre no MRG pela P1 para acessar a Comunidade.');return;}
  await ativarNesteCelular(nova);who=data.session.user.id;const r=await rpc('status');adm=!!r.adm;grupo=!!r.grupo;modLivre=!!r.mod_livre;ativo=true;$('apelidoChat').value=r.apelido||'';const rotuloEquipe=r.rotulo_equipe||'';$('rotuloNomeEquipe').textContent=rotuloEquipe?'Identificação fixa: '+rotuloEquipe:'';show('rotuloNomeEquipe',!!rotuloEquipe);canal=entradaSuporte?'adm':'lista';setPrazo(r.dias);
  try{$('mute').checked=localStorage.getItem(keyMute())!=='0'}catch{}
  show('com',true);show('login',false);show('cadastroPorta',false);show('piloto',adm);show('equipe',!!r.dono);say('');nav();sincronizarFotoGrupo(r.grupo_foto_id);
  if(grupo&&!r.apelido&&!r.rotulo_equipe&&!entradaSuporte&&!$('perfilInicial').open)$('perfilInicial').showModal();
  void mrgRegistrarUsoChat(true);void mrgAvisosEntradaAdmin(true);await tick(true);
 }catch(e){reset();show('login',!inline&&!deny(e));show('trocar',!inline&&deny(e));say(error(e));}
}
$('verLivre').onclick=()=>{abrirInfoGrupo();if($('dialogInfoGrupo').open)$('mrgGeralRIntegrantes').open=true;};
$('fotoInicial').onclick=()=>mostrarFotoPerfil();
$('depoisInicial').onclick=()=>$('perfilInicial').close();
$('formInicial').onsubmit=async e=>{
 e.preventDefault();const v=scope,u=who,n=$('nickInicial').value.trim();
 if(!ativo||!grupo||!n)return;
 const b=$('formInicial').querySelector('button:not([type])');b.disabled=true;
 try{
  const result=await rpc('nome_chat',{nome:n});
  if(v!==scope||u!==who)return;
  $('apelidoChat').value=result.apelido||'';$('perfilInicial').close();await tick(true);
 }catch(err){if(v===scope&&u===who)$('avisoInicial').textContent=error(err);}
 finally{b.disabled=false;}
};
$('nomeChat').onsubmit=async ev=>{
 ev.preventDefault();if(!ativo)return;
 const b=$('nomeChat').querySelector('button'),v=scope,u=who;b.disabled=true;
 try{const x=await rpc('nome_chat',{nome:$('apelidoChat').value});if(!ativo||v!==scope||u!==who)return;$('apelidoChat').value=x.apelido||'';
 say(x.apelido?'Nome de exibição atualizado.':!$('rotuloNomeEquipe').hidden?'Nome oficial restaurado.':'Você aparece como Associado nos grupos.');await tick(true);
 }catch(e){if(v===scope&&u===who)say(error(e));}finally{b.disabled=false;}
};
let geracaoFotoPerfil=0,perfilOcupado=false;
async function mostrarFotoPerfil(){
 if(!ativo)return;
 for(const id of ['menuFio','menuLista','menuDiretas'])$(id).open=false;
 const gen=++geracaoFotoPerfil;
 const dlg=$('dialogFotoPerfil');
 desenharAvatar($('avatarPreview'),'',$('apelidoChat').value||'MRG');
 $('fotoPerfilStatus').textContent='Carregando…';$('escolherFotoPerfil').disabled=true;show('removerFotoPerfil',false);
 if(!dlg.open)dlg.showModal();
 try{
   const data=await rpc('foto_perfil');
   if(gen!==geracaoFotoPerfil||!dlg.open)return;
   desenharAvatar($('avatarPreview'),data.foto,$('apelidoChat').value||'MRG');
   show('removerFotoPerfil',podeEnviar&&!!data.foto);
   $('escolherFotoPerfil').disabled=!podeEnviar;
   $('fotoPerfilStatus').textContent=podeEnviar?'':'Para trocar a foto, abra a Comunidade pelo ícone do celular.';
 }catch(e){if(gen===geracaoFotoPerfil&&dlg.open)$('fotoPerfilStatus').textContent=error(e);}
}
function fotoPerfilMinima(file,gerarAmpliada=false){
 return new Promise((resolve,reject)=>{
   if(file.size>16*1024*1024){reject(new Error('Escolha uma imagem de até 16 MB.'));return;}
   const uri=URL.createObjectURL(file),img=new Image();
   img.onerror=()=>{URL.revokeObjectURL(uri);reject(new Error('Não consegui abrir a imagem. Tente JPG ou PNG.'));};
   img.onload=()=>{
     URL.revokeObjectURL(uri);
     try{
       const size=Math.min(img.naturalWidth,img.naturalHeight);
       if(!size)throw new Error('Imagem inválida.');
       const canvas=markup('canvas');
       for(const [lado,qualidade] of [[176,0.68],[144,0.65],[112,0.64],[96,0.6]]){
         canvas.width=canvas.height=lado;
         const ctx=canvas.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,lado,lado);
         ctx.drawImage(img,(img.naturalWidth-size)/2,(img.naturalHeight-size)/2,size,size,0,0,lado,lado);
         const result=canvas.toDataURL('image/jpeg',qualidade).split(',')[1]||'';
         if(!result.startsWith('/9j/')||result.length>12288)continue;
         if(!gerarAmpliada){resolve(result);return;}
         for(const [limite,qual] of [[1120,0.9],[960,0.87],[840,0.84],[720,0.8],[600,0.76],[480,0.72]]){
           const escala=Math.min(1,limite/Math.max(img.naturalWidth,img.naturalHeight));
           canvas.width=Math.max(1,Math.round(img.naturalWidth*escala));
           canvas.height=Math.max(1,Math.round(img.naturalHeight*escala));
           ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);
           ctx.drawImage(img,0,0,canvas.width,canvas.height);
           const ampliada=canvas.toDataURL('image/jpeg',qual).split(',')[1]||'';
           if(ampliada.startsWith('/9j/')&&ampliada.length<=368640){resolve({foto:result,ampliada});return;}
         }
         throw new Error('Não consegui preparar a versão ampliada. Tente outra imagem.');
       }
       throw new Error('Não consegui preparar essa foto.');
     }catch(e){reject(e);}
   };img.src=uri;
 });
}
async function salvarFotoPerfil(file){
 const dlg=$('dialogFotoPerfil');if(!podeEnviar||!ativo||!dlg.open||perfilOcupado)return;
 const gen=++geracaoFotoPerfil;
 perfilOcupado=true;$('escolherFotoPerfil').disabled=true;$('removerFotoPerfil').disabled=true;
 $('fotoPerfilStatus').textContent='Salvando…';
 try{
   const {foto,ampliada}=file?await fotoPerfilMinima(file,true):{foto:'',ampliada:''};
   if(!dlg.open||gen!==geracaoFotoPerfil)return;
   const data=await rpc('salvar_foto_perfil',{foto,foto_ampliada:ampliada,atalho:podeEnviar});
   if(!dlg.open||gen!==geracaoFotoPerfil)return;
   desenharAvatar($('avatarPreview'),data.foto,$('apelidoChat').value||'MRG');
   show('removerFotoPerfil',!!data.foto);$('fotoPerfilStatus').textContent=foto?'Foto de perfil atualizada.':'Foto de perfil removida.';
   if(canal==='geral'){erase();tick(true);}
 }catch(e){if(gen===geracaoFotoPerfil&&dlg.open)$('fotoPerfilStatus').textContent=error(e);}
 finally{perfilOcupado=false;if(dlg.open&&gen===geracaoFotoPerfil){$('escolherFotoPerfil').disabled=false;$('removerFotoPerfil').disabled=false;}}
}
$('fotoNoMenu').onclick=$('fotoNosAjustes').onclick=$('fotoMenuLista').onclick=$('fotoMenuDiretas').onclick=mostrarFotoPerfil;
$('ajustesMenuLista').onclick=()=>{$('menuLista').open=false;const a=$('ajustesChat');a.open=true;a.scrollIntoView({block:'nearest'});};
$('editarNomeMenuLista').onclick=()=>{$('menuLista').open=false;$('ajustesChat').open=true;const a=$('editarNomeChat');a.open=true;a.scrollIntoView({block:'nearest'});$('apelidoChat').focus();};
$('escolherFotoPerfil').onclick=()=>$('arquivoFotoPerfil').click();
$('arquivoFotoPerfil').onchange=()=>{const f=$('arquivoFotoPerfil').files[0];$('arquivoFotoPerfil').value='';if(f)salvarFotoPerfil(f);};
$('removerFotoPerfil').onclick=()=>salvarFotoPerfil(null);
let fotoGrupoAtual=null,fotoGrupoPendente=null,geracaoFotoGrupo=0,cartaoVersao=0,cartaoDest=null,fotoInteiraPerfil='';
function desenharFotoGrupo(el){
 if(grupo&&fotoGrupoAtual?.foto){desenharAvatar(el,fotoGrupoAtual.foto,'MG');return;}
 const key='soldado-grupo';
 if(el._avatar===key)return;
 const img=markup('img');img.alt='';img.src='/comunidade-soldado-180.png';
 img.onerror=()=>{if(el._avatar===key)desenharAvatar(el,'','M R');};
 el._avatar=key;el.replaceChildren(img);
}
function pintarFotoGrupo(){
 for(const id of ['fotoGrupoLista','fotoGrupoBarra','fotoGrupoDetalhe'])desenharFotoGrupo($(id));
 if($('dialogInfoGrupo').open){
   show('trocarFotoGrupo',adm&&grupo&&podeEnviar);
   show('removerFotoGrupo',adm&&grupo&&podeEnviar&&!!fotoGrupoAtual?.foto);
 }
}
async function sincronizarFotoGrupo(marca,forcar=false){
 if(!ativo||!grupo)return;
 if(!forcar&&(typeof marca!=='string'||fotoGrupoAtual?.foto_id===marca))return;
 if(fotoGrupoPendente===scope)return;
 const you=scope,versao=geracaoFotoGrupo;fotoGrupoPendente=you;
 try{
   const x=await rpc('foto_grupo');
   if(you!==scope||versao!==geracaoFotoGrupo||!grupo)return;
   fotoGrupoAtual=x;pintarFotoGrupo();
 }catch(e){if(forcar&&you===scope&&$('dialogInfoGrupo').open)$('fotoGrupoStatus').textContent=error(e);}
 finally{if(fotoGrupoPendente===you)fotoGrupoPendente=null;}
}
function abrirInfoGrupo(){
 if(!ativo||!grupo)return;
 $('menuFio').open=false;$('fotoGrupoStatus').textContent='';
 if(!$('dialogInfoGrupo').open)$('dialogInfoGrupo').showModal();
 pintarFotoGrupo();
 if(!fotoGrupoAtual)sincronizarFotoGrupo(null,true);
}
let salvandoGrupoFoto=false;
async function salvarFotoGrupo(file){
 const dlg=$('dialogInfoGrupo');
 if(salvandoGrupoFoto||!(ativo&&adm&&grupo&&podeEnviar&&dlg.open))return;
 const you=scope;
 salvandoGrupoFoto=true;$('trocarFotoGrupo').disabled=true;$('removerFotoGrupo').disabled=true;
 $('fotoGrupoStatus').textContent='Salvando…';
 try{
   const foto=file?await fotoPerfilMinima(file):'';
   if(you!==scope||!dlg.open)return;
   geracaoFotoGrupo++;
   const x=await rpc('salvar_foto_grupo',{foto,atalho:true});
   if(you!==scope)return;
   geracaoFotoGrupo++;fotoGrupoAtual=x;pintarFotoGrupo();
   if(dlg.open)$('fotoGrupoStatus').textContent=foto?'Foto do grupo atualizada.':'Foto padrão restaurada.';
 }catch(e){if(you===scope&&dlg.open)$('fotoGrupoStatus').textContent=error(e);}
 finally{salvandoGrupoFoto=false;$('trocarFotoGrupo').disabled=false;$('removerFotoGrupo').disabled=false;}
}
function fecharCartaoEGrupo(){
 cartaoVersao++;cartaoDest=null;fotoInteiraPerfil='';
 for(const id of ['dialogFotoInteira','dialogCartaoPerfil','dialogInfoGrupo'])if($(id).open)$(id).close();
}
async function abrirCartaoPerfil(row){
 if(!(ativo&&grupo&&canal==='geral'&&!row.apagada))return;
 const dlg=$('dialogCartaoPerfil'),gen=++cartaoVersao;
 cartaoDest=null;fotoInteiraPerfil='';show('abrirFotoInteira',false);fecharMenuMsg();
 $('cartaoNome').textContent=row.nome||'Associado';
 $('cartaoNomeReal').textContent='';$('cartaoEmail').textContent='';
 show('cartaoPrivado',false);show('cartaoConversar',false);
 $('cartaoStatus').textContent='Carregando…';
 desenharAvatar($('cartaoFoto'),fotosGrupo.get(row.foto_id),row.nome);
 if(!dlg.open)dlg.showModal();
 try{
   const x=await rpc('perfil_do_grupo',{id:row.id,com_foto_ampliada:true});
   if(gen!==cartaoVersao||!dlg.open||canal!=='geral')return;
   $('cartaoNome').textContent=x.nome;$('cartaoStatus').textContent='';
   fotoInteiraPerfil=typeof x.foto_ampliada==='string'&&x.foto_ampliada.startsWith('/9j/')?x.foto_ampliada:'';
   desenharAvatar($('cartaoFoto'),fotoInteiraPerfil||x.foto,x.nome);
   show('abrirFotoInteira',!!fotoInteiraPerfil);
   $('cartaoNomeReal').textContent=adm?x.nome_cadastro||'':'';
   $('cartaoEmail').textContent=adm?x.email_adm||'':'';
   show('cartaoPrivado',adm&&(!!x.nome_cadastro||!!x.email_adm));
   for(const id of ['cartaoNomeReal','cartaoRotuloNome'])show(id,adm&&!!x.nome_cadastro);
   for(const id of ['cartaoEmail','cartaoRotuloEmail'])show(id,adm&&!!x.email_adm);
   const abrir=podeEnviar&&!x.proprio&&(adm&&x.email_adm||x.suporte||x.conversa||x.pedir_perfil);
   if(abrir){
     cartaoDest={x,gen};$('cartaoConversar').disabled=false;
     $('cartaoConversar').textContent=x.suporte?'Falar com o suporte':x.pedir_perfil?'Pedir para conversar':x.estado_conversa==='pedido'?'Ver pedido':'Conversar';
     show('cartaoConversar',true);
   }
 }catch(e){if(gen===cartaoVersao&&dlg.open)$('cartaoStatus').textContent=error(e);}
}
$('cartaoConversar').onclick=async()=>{
 const d=cartaoDest,dlg=$('dialogCartaoPerfil'),b=$('cartaoConversar');
 if(!d||d.gen!==cartaoVersao||!dlg.open||!podeEnviar||!ativo)return;
 const x=d.x;b.disabled=true;
 try{
   if(adm&&x.email_adm){
     const alvo=await rpc('localizar',{email:x.email_adm});
     if(cartaoDest!==d||!dlg.open)return;
     fecharCartaoEGrupo();abrirSuportePessoa({...alvo,nome:x.nome},'geral');return;
   }
   if(x.suporte){switchTo('adm');return;}
   if(x.pedir_perfil){
     if(!confirm('Pedir para conversar com '+x.nome+'?'))return;
     await rpcDireto('pedir',{perfil:x.pedir_perfil,atalho:true});
     if(cartaoDest!==d||!dlg.open)return;
     switchTo('direto');say('Pedido enviado. Aguarde o aceite.');return;
   }
   if(x.conversa){switchTo('direto',x.estado_conversa!=='aceito');if(x.estado_conversa==='aceito')abrirDireta({id:x.conversa,nome:x.nome});}
 }catch(e){if(cartaoDest===d&&dlg.open)$('cartaoStatus').textContent=error(e);}
 finally{b.disabled=false;}
};
$('dialogCartaoPerfil').addEventListener('close',()=>{if(!$('dialogCartaoPerfil').open){cartaoVersao++;cartaoDest=null;fotoInteiraPerfil='';if($('dialogFotoInteira').open)$('dialogFotoInteira').close();}});
$('abrirFotoInteira').onclick=()=>{
 if(!fotoInteiraPerfil||!$('dialogCartaoPerfil').open)return;
 $('tituloFotoInteira').textContent=$('cartaoNome').textContent;
 $('imagemFotoInteira').src='data:image/jpeg;base64,'+fotoInteiraPerfil;
 if(!$('dialogFotoInteira').open)$('dialogFotoInteira').showModal();
};
$('dialogFotoInteira').addEventListener('close',()=>{if(!$('dialogFotoInteira').open)$('imagemFotoInteira').removeAttribute('src');});
$('fotoGrupoLista').onclick=$('fotoGrupoBarra').onclick=$('grupoNoMenu').onclick=abrirInfoGrupo;
$('trocarFotoGrupo').onclick=()=>$('arquivoFotoGrupo').click();
$('arquivoFotoGrupo').onchange=()=>{const f=$('arquivoFotoGrupo').files[0];$('arquivoFotoGrupo').value='';if(f)salvarFotoGrupo(f);};
$('removerFotoGrupo').onclick=()=>salvarFotoGrupo(null);
pintarFotoGrupo();
$('mute').onchange=()=>{try{localStorage.setItem(keyMute(),$('mute').checked?'1':'0')}catch{}if($('mute').checked)show('toast',false)};
$('geral').onclick=()=>switchTo('geral');$('direto').onclick=()=>switchTo('direto');$('priv').onclick=()=>switchTo('adm');
$('voltarConversas').onclick=()=>switchTo(adm&&canal==='adm'&&pessoa?(retornoSuporte||'adm'):'lista');
function fecharZerarGrupo(){
 if($('dialogZerarGrupo').open)$('dialogZerarGrupo').close();
}
let alvoLimpeza=null;
$('dialogZerarGrupo').addEventListener('close',()=>{alvoLimpeza=null});
$('confirmacaoGrupo').oninput=()=>{
 $('confirmarZerarGrupo').disabled=zerandoGrupo||$('confirmacaoGrupo').value.trim()!=='ZERAR GRUPO';
};
$('confirmarZerarGrupo').onclick=async()=>{
 const confirmacao=$('confirmacaoGrupo').value.trim();
 const alvo=alvoLimpeza;
 if(!alvo||zerandoGrupo||!ativo||!podeEnviar||!grupoDeInfo()||version!==alvo.ver||alvo.g!==(scopeData().sala||null)||confirmacao!=='ZERAR GRUPO')return;
 zerandoGrupo=true;$('confirmarZerarGrupo').disabled=true;
 try{
   const {data,error:err}=await chat.rpc('mrg_disciplina_v5',{p:{acao:'zerar',grupo:alvo.g||'livre',sala:alvo.g,versao:alvo.marca,confirmacao,todos:true}});
   if(err)throw err;
   if(version===alvo.ver){fecharZerarGrupo();fecharContatoGrupo();erase();tick(true);say('Histórico zerado para todos · '+data.apagadas+' mensagens.')}
 }catch(e){if(alvo===alvoLimpeza)$('erroZerarGrupo').textContent=error(e);}
 finally{zerandoGrupo=false;$('confirmacaoGrupo').oninput();}
};
$('limparAdm').onclick=async()=>{if(!(adm&&pessoa))return;if(!confirm('Excluir da sua lista e limpar o histórico só para você? O associado conserva a conversa. Se ele mandar nova mensagem, ela volta à sua lista.'))return;try{await rpc('limpar_adm',{pessoa,confirmado:true});switchTo('adm');say('Conversa removida da sua lista.')}catch(e){say(error(e))}};
$('prazo').onchange=async()=>{const v=$('prazo').value;if(v!=='0'&&!confirm('Ocultar pra você, inclusive no histórico atual, as mensagens do grupo mais antigas que '+prazos[v]+'? Isso não altera a tela dos outros.')){setPrazo(dias);return;}try{const rt=await rpc('prazo_grupo',{dias:Number(v)});setPrazo(rt.dias);erase();tick(true);}catch(e){setPrazo(dias);say(error(e))}};
$('buscarCaixa').oninput=renderCaixa;
$('pessoa').onchange=()=>{pessoa=$('pessoa').value;erase();nav();tick(true)};
$('login').onsubmit=async e=>{e.preventDefault();const b=$('login').querySelector('button');b.disabled=true;try{const {error}=await chat.auth.signInWithPassword({email:$('email').value.trim(),password:$('senha').value});$('senha').value='';if(error)throw error;await enter(true)}catch(e){say(error(e));}finally{b.disabled=false}};
async function sairDaComunidade(){
 if(inline)return;
 if(!confirm('Trocar de conta? Você vai precisar entrar novamente neste aparelho.'))return;
 try{const {error}=await chat.auth.signOut({scope:'local'});if(error)throw error;
 reset();show('trocar',false);show('login',true);say('Sessão da Comunidade encerrada.');
 }catch(e){say(error(e));}
}
$('sair').onclick=$('trocar').onclick=sairDaComunidade;
$('gerenciar').onsubmit=async e=>{e.preventDefault();try{await rpc('piloto',{email:$('gerEmail').value,ativo:$('gerAtivo').value==='1'});say('Acesso ao piloto atualizado. Nenhum acesso do app de operação foi alterado.');$('gerEmail').value=''}catch(e){say(error(e))}};
$('equipeForm').onsubmit=async e=>{e.preventDefault();const ativo=$('equipeAtivo').value==='1';if(!confirm(ativo?'Esta conta terá acesso às conversas privadas de todos os associados com a equipe. Confirmar?':'Retirar desta conta o acesso à caixa de suporte?'))return;try{await rpc('equipe_adm',{email:$('equipeEmail').value,ativo,confirmado:true});$('equipeEmail').value='';say('Equipe da Comunidade atualizada.')}catch(e){say(error(e))}};
$('iniciar').onsubmit=async e=>{e.preventDefault();try{const x=await rpc('localizar',{email:$('dest').value});pessoa=x.pessoa;const sel=$('pessoa');if(![...sel.options].some(o=>o.value===pessoa))sel.append(new Option(x.nome,pessoa));sel.value=pessoa;erase();nav();tick(true);}catch(e){say(error(e))}};
$('env').onsubmit=async e=>{
 e.preventDefault();if(enviando||!ativo)return;
 if(!podeEnviar){say('Abra a Comunidade pelo ícone na tela inicial do celular para enviar.');return;}
 if(preparandoAnexo){statusMidia('Aguarde preparar o anexo antes de enviar.');return;}
 const ctx=scopeData(), ver=version, texto=$('fala').value.trim(), file=midia;
 if(rec?.state==='recording'||rec?.state==='paused'){
    enviarAoParar=true;$('send').disabled=true;
    rec.stop();return;
 }
 if(!texto&&!file)return;
 enviando=true;$('send').disabled=true;
 try{
 let arquivo;
 if(file){
  const tipo=file.type.split('/')[0];const max=tamanho[tipo];
  if(!max||!file.size||file.size>max)throw Error('O arquivo excede o limite do piloto.');
  const r=await rpc('reservar',{...ctx,tipo,atalho:podeEnviar});
  const up=await chat.storage.from(bucket).upload(r.chave,file,{contentType:file.type,upsert:false,cacheControl:'0'});
  if(up.error)throw Error('Não foi possível carregar o anexo. Verifique a conexão e tente novamente.');arquivo=r.chave;
 }
 await rpc('enviar',{...ctx,texto,arquivo,resposta:window.mrgTools?.reply(),atalho:podeEnviar,voz_ms:file?duracaoDaGravacao.get(file):undefined});if(ver===version)window.mrgTools?.clear();
 if(ver===version){$('fala').value='';window.mrgMencoesReset?.();limparMidia();await tick(true);}
 if(ver===version)say('Mensagem enviada.',1500);
 }catch(e){say(error(e));if(deny(e)){reset();show('login',false);}}
 finally{enviando=false;$('send').disabled=false;}
};
chat.auth.onAuthStateChange(event=>{if(event==='SIGNED_OUT'){reset();show('login',true);show('cadastroPorta',!inline)}});
document.addEventListener('visibilitychange',()=>{if(document.visibilityState==='visible'){if(ativo){revisarVisiveis();enviarRecibos();tick(true);}else enter()}});
setInterval(()=>tick(),5000);

const ios=/iPhone|iPad|iPod/i.test(navigator.userAgent)||(navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1);
const mobile=ios||!!navigator.userAgentData?.mobile||/Android/i.test(navigator.userAgent);
const mrgPCInstalado=!mobile&&(()=>{
 try{
  const h=window.MRG_APP_SHELL||(parent!==window&&parent.location.origin===location.origin&&parent.MRG_APP_SHELL);
  if(h?.isNative===true&&h.isApp===true&&h.platform==='PC')return true;
 }catch{}
 return /Windows NT/i.test(navigator.userAgent)&&/Electron[/][0-9]/i.test(navigator.userAgent);
})();
const standalone=matchMedia('(display-mode: standalone)').matches||navigator.standalone===true;
// A P1 instalada e a Comunidade instalada podem ambas aparecer em standalone no iOS.
// A origem explícita identifica a entrada pela P1; o referrer cobre links antigos.
const veioDaP1=(()=>{
 if(new URLSearchParams(location.search).get('origem')==='p1')return true;
 try{const anterior=new URL(document.referrer);return anterior.origin===location.origin&&(anterior.pathname==='/p1.html'||(anterior.pathname==='/comunidade.html'&&anterior.searchParams.get('origem')==='p1'));}catch{return false;}
})();
const desktopDireto=!mobile&&!inline&&!mrgPCInstalado&&window.top===window;
const envioPC=desktopDireto&&window.isSecureContext&&new URLSearchParams(location.search).get('origem')!=='p1';
const podeEnviar=envioPC||(mobile&&standalone&&!inline&&(!ios||!veioDaP1));
if(envioPC){
 const aviso=markup('p','Ao entrar, este PC passa a ser o aparelho ativo da Comunidade. Para voltar a enviar pelo celular, entre novamente nele. O aplicativo MRG usa outra sessão.');
 aviso.className='muted';$('login').querySelector('button').before(aviso);
}
const orientarIOS=ios&&!standalone&&!inline&&window.parent===window;
// Um iframe da P1 instalada não é a Comunidade iniciada pelo próprio ícone.
const instalacaoViaP1=veioDaP1&&window.parent!==window;
const oferecerInstalacao=!standalone||instalacaoViaP1;
const ofertaAtalhoIOS=ios&&oferecerInstalacao;
const ofertaAndroid=!ios&&/Android/i.test(navigator.userAgent)&&oferecerInstalacao;
const dispositivoIOS=/iPad/i.test(navigator.userAgent)||(navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1)?'iPad':'iPhone';
let eventoInstalar=null;
window.addEventListener('beforeinstallprompt',e=>{e.preventDefault();eventoInstalar=e;});

// PC: o chat independente tem URL e sessão próprias; nenhum token do MRG é transferido.
const pcDireto=desktopDireto&&!veioDaP1;
const pcEmb=!mobile&&!pcDireto;
const pcUrl=location.origin+'/comunidade.html'+(entradaSuporte?'?canal=adm':'');
const pcSec=$('mrgInstalarPC'),pcAbrir=$('mrgAbrirPC'),pcBotao=$('mrgInstalarPCBotao'),pcPassos=$('mrgInstalarPCPassos');
if(!mobile){
 pcAbrir.href=pcUrl;
 $('mrgLinkPC').value=pcUrl;
 show('mrgInstalarPC',pcEmb||!standalone);
 show('mrgAbrirPC',pcEmb);
 show('mrgLinkPCWrap',pcEmb);
 show('mrgInstalarPCBotao',pcDireto&&!standalone);
 $('mrgInstalarPCTexto').textContent=pcEmb?'Abra a Comunidade em uma janela própria do Chrome ou Edge. O MRG principal continuará aberto e a sessão de mensagens é independente.':'Instale o atalho para abrir a Comunidade separadamente do MRG principal.';
 if(pcEmb){
  pcPassos.textContent='Se a janela não abrir fora do MRG, copie o endereço e abra no Chrome ou Edge.';
  show('mrgInstalarPCPassos',true);
 }
 $('mrgCopiarPC').onclick=async()=>{
  try{await (window.MRGCopy?window.MRGCopy.writeText(pcUrl,"Link copiado com sucesso"):navigator.clipboard.writeText(pcUrl));pcPassos.textContent='Link copiado. Cole no Chrome ou Edge.';}
  catch{$('mrgLinkPC').focus();$('mrgLinkPC').select();pcPassos.textContent='Copie o endereço selecionado e abra no Chrome ou Edge.';}
  show('mrgInstalarPCPassos',true);
 };
 pcBotao.onclick=async()=>{
  show('mrgInstalarPCPassos',true);
  if(eventoInstalar){const e=eventoInstalar;eventoInstalar=null;
   try{await e.prompt();const escolha=await e.userChoice;if(escolha.outcome==='accepted'){
    pcPassos.textContent='Abra Comunidade MRG no menu Iniciar ou no seu atalho.';pcBotao.hidden=true;return;
   }}catch{}
  }
  pcPassos.textContent='No Chrome ou Edge, use o ícone Instalar na barra de endereço ou o menu ⋮ → Transmitir, salvar e compartilhar / Aplicativos → Instalar esta página como aplicativo. Se já estiver instalada, abra o atalho Comunidade MRG.';
 };
 // O SW é apenas da Comunidade, sem cache e sem solicitar permissão de notificações.
 if(pcDireto&&window.isSecureContext&&navigator.serviceWorker){
  navigator.serviceWorker.register('/mrg-comunidade-sw.js?v=18',{scope:'/comunidade.html'}).catch(()=>{});
 }
}
window.addEventListener('appinstalled',()=>{
 eventoInstalar=null;
 if(pcDireto)pcSec.hidden=true;
 for(const id of ['instalarMobile','instalar','atalhoIOS','instalarIOSP1'])show(id,false);
});
$('endereco').textContent=location.origin+'/comunidade.html';
$('copiar').onclick=async()=>{try{await (window.MRGCopy?window.MRGCopy.copyText($('endereco').href,'Link copiado com sucesso'):navigator.clipboard.writeText($('endereco').href));say('Link copiado. Abra no celular.')}catch{say('Copie o endereço mostrado acima.')}};
$('android').onclick=async()=>{
 if(eventoInstalar&&mobile&&!inline){const e=eventoInstalar;eventoInstalar=null;try{await e.prompt();const x=await e.userChoice;if(x.outcome==='accepted'){$('passos').textContent='Abra agora Comunidade MRG pela tela inicial.';return;}}catch{}}
 $('passos').textContent='No Android, abra o link abaixo no Chrome. No menu ⋮, escolha Adicionar à tela inicial → Instalar. Depois abra a Comunidade pelo novo ícone.';
};
$('iphone').onclick=()=>{$('passos').textContent='No iPhone, abra esta página no Safari. Toque em Compartilhar e depois em Adicionar à Tela de Início.'};
const telaEstreita=matchMedia('(max-width: 700px)').matches||innerWidth<=700;
show('desktop',ofertaAndroid);
show('iphone',false);
show('android',ofertaAndroid);
$('atalhoIOS').setAttribute('aria-label','Adicionar ao '+dispositivoIOS);
$('atalhoIOS').querySelector('h2').textContent='Adicionar ao '+dispositivoIOS;
show('atalhoIOS',false);
show('instalarIOSP1',ofertaAtalhoIOS);
async function copiarInstalacaoIOS(){
 const campo=$('linkComunidadeIOS'),status=$('statusInstalarIOS');
 campo.value=location.origin+'/comunidade.html';
 try{await (window.MRGCopy?window.MRGCopy.writeText(campo.value,"Endereço copiado com sucesso"):navigator.clipboard.writeText(campo.value));status.textContent='Endereço copiado. Abra o Safari agora.';}
 catch{campo.focus();campo.select();status.textContent='Toque e segure o endereço para copiar.';}
}
$('instalarIOSP1').textContent=orientarIOS?'📲 Adicionar ao '+dispositivoIOS:'📲 Baixar via Safari';
$('instalarIOSP1').onclick=()=>{
 if(orientarIOS){show('atalhoIOS',$('atalhoIOS').hidden);return;}
 const dlg=$('dialogInstalarIOS');
 if(!dlg.open)dlg.showModal();
 copiarInstalacaoIOS();
};
$('copiarComunidadeIOS').onclick=copiarInstalacaoIOS;
show('instalarMobile',ofertaAndroid);
$('instalarMobile').onclick=()=>{show('instalar',$('instalar').hidden);};
show('instalar',ofertaAndroid);
const atalho=location.origin+'/comunidade.html'+(entradaSuporte?'?canal=adm':'');
$('endereco').href=atalho;$('endereco').textContent=atalho;
if(entradaSuporte){document.querySelector('h1').textContent='Suporte MRG';$('subtitulo').textContent='Conversa privada com o administrador, sem WhatsApp.';}show('voltarP1',!inline&&(!standalone||veioDaP1));if(inline)show('sair',false);



if(mobile||inline||desktopDireto)enter();
for(const [id,pista] of [['file',''],['cameraFoto','image'],['cameraVideo','video']])$(id).onchange=()=>{const f=$(id).files[0];$(id).value='';prepararAnexo(f,pista);};
$('foto').onclick=()=>{menuCamera(false);$('cameraFoto').click();};
$('video').onclick=()=>{menuCamera(false);$('cameraVideo').click();};
$('anexar').onclick=()=>{menuCamera(false);$('file').click();};
$('botoesMidia').onkeydown=e=>{if(e.key==='Escape'){menuCamera(false);$('maisMidia').focus();}};
$('removerMidia').onclick=limparMidia;
let micPedindo=false,audioPreview=null,medidorCtx=null,medidorTimer=null,medidorFonte=null;
let enviarAoParar=false,tempoAtivo=0,trechoDesde=0;
function capturando(){return rec?.state==='recording'||rec?.state==='paused';}
function pararECancelar(){enviarAoParar=false;invalido=true;if(capturando())rec.stop();}
function pausaAudio(){
 if(!capturando())return;
 if(rec.state==='recording'){tempoAtivo+=performance.now()-trechoDesde;clearTimeout(relogio);rec.pause();}
 else {rec.resume();trechoDesde=performance.now();limiteCaptura(rec);}
 atualizarCompositor();
}
function limiteCaptura(c){clearTimeout(relogio);relogio=setTimeout(()=>{if(c.state==='recording')c.stop()},Math.max(0,25000-tempoAtivo));}
$('cancelarGravacao').onclick=pararECancelar;
$('pausarGravacao').onclick=pausaAudio;
$('ouvirRascunho').addEventListener('play',()=>{sequenciaVoz++;assumirVoz($('ouvirRascunho'));});
function limparAudioPreview(){
 if(!audioPreview)return;
 const p=$('ouvirRascunho');p.pause();if(vozAtiva===p)vozAtiva=null;p.removeAttribute('src');p.load();URL.revokeObjectURL(audioPreview);audioPreview=null;show('audioRascunho',false);
}
function garantirMedidor(){
 const Audio=window.AudioContext||window.webkitAudioContext;
 if(!Audio)return null;
 try{if(!medidorCtx||medidorCtx.state==='closed')medidorCtx=new Audio();
 if(medidorCtx.state==='suspended')medidorCtx.resume().catch(()=>{});
 return medidorCtx;}catch{return null;}
}
function pararMedidor(){
 clearInterval(medidorTimer);medidorTimer=null;medidorFonte?.disconnect();medidorFonte=null;
 if(medidorCtx&&medidorCtx.state==='running')medidorCtx.suspend().catch(()=>{});
}
function comecarMedidor(stream){
 clearInterval(medidorTimer);let a,buf;
 const c=garantirMedidor();
 try{if(c){a=c.createAnalyser();a.fftSize=256;buf=new Uint8Array(a.fftSize);
 medidorFonte=c.createMediaStreamSource(stream);medidorFonte.connect(a);}}catch{}
 const barras=[...$('capBarras').children];let i=0;
 for(const barra of barras)barra.style.height='3px';
 $('capTempo').textContent='0:00';
 medidorTimer=setInterval(()=>{
    const total=tempoAtivo+(rec?.state==='recording'?performance.now()-trechoDesde:0);
    $('capTempo').textContent=formatarTempo(Math.min(25,total/1000));
    if(rec?.state!=='recording'||!a||!buf||c.state!=='running')return;
    a.getByteTimeDomainData(buf);let energia=0;
    for(let n=0;n<buf.length;n++){const z=(buf[n]-128)/128;energia+=z*z;}
    const nivel=Math.sqrt(energia/buf.length);
    barras[i++%barras.length].style.height=Math.round(3+22*Math.min(1,nivel*6))+'px';
 },75);
}
for(let i=0;i<25;i++)$('capBarras').append(markup('i'));
async function iniciarOuPararGravacao(gesto=null){
 if(capturando()){rec.stop();return;}
 if(!navigator.mediaDevices?.getUserMedia||!window.MediaRecorder){statusMidia('Este navegador não grava áudio aqui. Abra a Comunidade no Safari ou use Arquivo.');return;}
 if(micPedindo)return;garantirMedidor();const ver=version;micPedindo=true;
 try{
   tracks=await navigator.mediaDevices.getUserMedia({audio:true});
   if(ver!==version||!ativo||(gesto&&gesto.fim)){tracks.getTracks().forEach(t=>t.stop());tracks=null;pararMedidor();return;}
   invalido=false;enviarAoParar=false;tempoAtivo=0;
   let duracaoAoParar=0;
   const mime=['audio/mp4','audio/webm','audio/ogg'].find(t=>MediaRecorder.isTypeSupported(t));
   if(!mime)throw Error('Formato de gravação não disponível neste navegador.');
   const capturador=new MediaRecorder(tracks,{mimeType:mime,audioBitsPerSecond:32000});
   rec=capturador;
   const partes=[];
   capturador.ondataavailable=e=>{if(e.data.size)partes.push(e.data)};
   capturador.onstop=()=>{
      const enviar=enviarAoParar;enviarAoParar=false;
      clearTimeout(relogio);pararMedidor();tracks?.getTracks().forEach(t=>t.stop());tracks=null;rec=null;$('audio').textContent='🎙';$('audio').dataset.gravando='0';$('send').disabled=false;atualizarCompositor();
      if(invalido||ver!==version)return;
      const finalMime=(capturador.mimeType||mime).split(';')[0],ext=finalMime==='audio/mp4'?'m4a':finalMime.split('/')[1];
      if(!partes.length){statusMidia('A gravação ficou vazia. Tente de novo.');return;}
      const arquivoVoz=new File(partes,'audio-mrg.'+ext,{type:finalMime});
      if(duracaoAoParar>0)duracaoDaGravacao.set(arquivoVoz,duracaoAoParar);
      selecionar(arquivoVoz);
      if(enviar&&midia&&ver===version)$('env').requestSubmit($('send'));
   };
   const pararOriginal=capturador.stop.bind(capturador);
   capturador.stop=()=>{
      const total=tempoAtivo+(capturador.state==='recording'?performance.now()-trechoDesde:0);
      duracaoAoParar=Math.min(25000,Math.max(1,Math.round(total)));
      pararOriginal();
   };
   capturador.start();trechoDesde=performance.now();comecarMedidor(tracks);$('audio').textContent='⏹';$('audio').dataset.gravando='1';atualizarCompositor();statusMidia('Gravando… solte para parar ou toque no botão.');
   limiteCaptura(capturador);
 }catch(e){pararMedidor();tracks?.getTracks().forEach(t=>t.stop());tracks=null;rec=null;statusMidia('Microfone não disponível aqui. Abra o atalho no Safari, permita o microfone ou envie um Arquivo.');}
 finally{micPedindo=false;}
};
window.addEventListener('pagehide',()=>{invalido=true;pararMedidor();tracks?.getTracks().forEach(t=>t.stop());});
$('anteriores').onclick=async()=>{
 const before=prev[0]?.id??novas[0]?.id,ver=version;if(!before)return;
 $('anteriores').disabled=true;
 try{const geral=canal==='geral',resposta=await rpc('ler',{...scopeData(),antes:before,com_marca:geral,com_fotos:geral});if(ver!==version)return;if(geral&&resposta?.marca!=null&&marcaGrupo!==null&&resposta.marca!==marcaGrupo){tick(true);return;}const rows=Array.isArray(resposta)?resposta:resposta.linhas;if(geral)guardarFotos(resposta?.fotos);const v=$('stream'),dist=v.scrollHeight-v.scrollTop;prev=rows.concat(prev);mais=rows.length===40;renderAtual();v.scrollTop=Math.max(0,v.scrollHeight-dist);}
 catch(e){say(error(e));}finally{$('anteriores').disabled=false;}
};


function atualizarCompositor(){
 const gravando=capturando(), pausada=rec?.state==='paused',tem=!!midia||!!$('fala').value.trim();
 show('send',(tem&&!preparandoAnexo)||gravando);show('audio',gravando||(!tem&&!preparandoAnexo));show('capAudio',gravando);show('fala',!gravando);
 show('cancelarGravacao',gravando);show('pausarGravacao',gravando);
 $('capAudio').dataset.pausa=pausada?'1':'0';$('pausarGravacao').textContent=pausada?'▶':'Ⅱ';
 $('pausarGravacao').setAttribute('aria-label',pausada?'Continuar gravação':'Pausar gravação');
 $('audio').setAttribute('aria-label',gravando?'Parar e ouvir a gravação':'Gravar áudio: segure ou toque');
 $('send').setAttribute('aria-label',gravando?'Finalizar e enviar gravação':'Enviar mensagem');
 show('maisMidia',!gravando);show('anexar',!gravando);show('emGrupoBotao',!gravando);
 if(gravando){show('botoesMidia',false);$('maisMidia').setAttribute('aria-expanded','false');fecharTecladosEmoji();}
 window.mrgChatComposer?.refresh();
}
$('fala').addEventListener('input',atualizarCompositor);
$('maisMidia').onclick=()=>{if(!window.mrgCameraChat)return menuCamera($('botoesMidia').hidden);menuCamera(false);const v=version;window.mrgCameraChat.open((file,pista)=>{if(ativo&&v===version&&podeEnviar)prepararAnexo(file,pista);});};
let micGesto=null,micSuprimir=0;
$('audio').addEventListener('pointerdown',ev=>{
 if(ev.button!==0||capturando())return;
 garantirMedidor();
 const g={id:ev.pointerId,fim:false,segurou:false};
 micGesto=g;try{$('audio').setPointerCapture(ev.pointerId)}catch{}
 g.timer=setTimeout(()=>{if(!g.fim){g.segurou=true;iniciarOuPararGravacao(g);}},270);
});
function fimMic(ev){
 const g=micGesto;if(!g||g.id!==ev.pointerId)return;
 g.fim=true;clearTimeout(g.timer);micGesto=null;
 if(g.segurou){micSuprimir=Date.now()+420;if(rec?.state==='recording')rec.stop();}
}
for(const evt of ['pointerup','pointercancel','lostpointercapture'])$('audio').addEventListener(evt,fimMic);
$('audio').onclick=()=>{if(Date.now()>micSuprimir)iniciarOuPararGravacao();};
$('audio').oncontextmenu=e=>e.preventDefault();
function botaoGrupo(label,fn){
 const b=markup('button',label);b.type='button';b.onclick=async()=>{fecharMenuMsg();try{await fn();}catch(e){say(error(e));}};return b;
}
let pinEstado=null,pinSeq=0,pinTimer,pinUltimo=0;
function limparPin(){
 pinSeq++;clearTimeout(pinTimer);pinEstado=null;pinUltimo=0;
 $('pinGrupo').hidden=true;$('pinGrupo').textContent='';
}
async function pinRPC(acao='ler',id=null,dias=null){
 if(!ativo||!grupoDeInfo()||document.hidden)return;
 const ver=version,seq=++pinSeq,sala=scopeData().sala||null;
 pinUltimo=Date.now();
 try{
  const {data,error:err}=await chat.rpc('mrg_fixacao_grupo_v1',{p_sala:sala,p_acao:acao,p_id:id,p_dias:dias,p_movel:podeEnviar});
  if(seq!==pinSeq||ver!==version||sala!==(scopeData().sala||null))return;
  if(err)throw err;
  clearTimeout(pinTimer);pinEstado=data;
  const b=$('pinGrupo');const visivel=data.id&&!avisosApagados(false).has(String(data.id));b.hidden=!visivel;b.textContent=visivel?'📌 '+data.resumo:'';
  if(data.id&&data.segundos!=null)pinTimer=setTimeout(()=>{if(seq===pinSeq){limparPin();atualizarPin();}},Math.min(2147483000,Math.max(50,data.segundos*1000)));
 }catch(err){if(seq===pinSeq){limparPin();if(acao!=='ler')say(error(err));}}
}
function atualizarPin(){if(Date.now()-pinUltimo>14900)pinRPC();}
setInterval(atualizarPin,15000);
document.addEventListener('visibilitychange',()=>{if(document.hidden){limparPin();fecharInfo();}else atualizarPin();});
$('pinGrupo').onclick=async()=>{const id=pinEstado?.id;if(id)try{if(!await window.mrgIrMencao(id))await pinRPC();}catch{say('Não foi possível abrir a mensagem.');}};
function grupoDeInfo(){return canal==='geral'||(canal==='privado-grupo'&&scopeData().sala_tipo==='sala');}
let infoSeq=0;
function fecharInfo(){infoSeq++;$('listaEnvio').replaceChildren();if($('infoEnvio').open)$('infoEnvio').close();}
$('infoEnvio').addEventListener('close',()=>{if(!$('infoEnvio').open)fecharInfo();});
$('infoMsg').onclick=async()=>{
 const m=menuMsg;if(!m||!(m.x.minha||(!m.direta&&m.x.extras?.info_lista===true))||m.ver!==version||(m.direta?directAtual?.id!==m.idDireto:!grupoDeInfo()))return;
 const sala=m.direta?null:scopeData().sala||null,seq=++infoSeq,box=$('listaEnvio');
 const valido=()=>seq===infoSeq&&(!m.direta||directAtual?.id===m.idDireto)&&m.ver===version&&ativo&&$('infoEnvio').open;
 fecharMenuMsg();box.textContent='Consultando…';$('infoEnvio').showModal();
 try{
  const {data,error}=await (m.direta?chat.rpc('mrg_info_pv_v4',{p_id:m.x.id,p_conversa:m.idDireto}):chat.rpc('mrg_info_grupo_v1',{p_id:m.x.id,p_sala:sala,p_movel:podeEnviar}));
  if(error)throw error;if(!valido())return;
  box.replaceChildren();
  const fmt=new Intl.DateTimeFormat('pt-BR',{dateStyle:'short',timeStyle:'medium'});
  const label=m.x.tipo==='audio'?'Áudio reproduzido':m.x.tipo==='video'?'Vídeo reproduzido':m.x.arquivo?'Visualizada':'Lida';
  if(!data.length){box.textContent='Nenhuma confirmação disponível para esta mensagem.';return;}
  const grupos=[{estado:3,titulo:label,icone:'✓✓'},{estado:2,titulo:'Entregue, ainda não lida',icone:'✓✓'},{estado:1,titulo:'Aguardando confirmação de entrega',icone:'✓'}];
  const estadoItem=item=>Number(item.estado)||(item.visto?3:item.entregue?2:1);
  if(!m.direta&&m.x.extras?.info_lista===true){
   const lidos=data.filter(i=>i.visto).length,entregues=data.filter(i=>i.entregue).length;
   box.append(markup('strong','Visualizações: '+lidos+' · Entregas confirmadas: '+entregues),markup('p','Somente recibos registrados, sem sua própria conta.'));
   grupos.pop();
  }
  for(const g of grupos){
    const itens=data.filter(item=>estadoItem(item)===g.estado);
    const sec=markup('div');sec.className='info-recibo-grupo';sec.dataset.estado=String(g.estado);
    const cab=markup('h3',g.icone+' '+g.titulo+' ('+itens.length+')');sec.append(cab);
    if(!itens.length){sec.append(markup('small','Nenhum participante'));box.append(sec);continue;}
    for(const item of itens){
      const row=markup('article'),pic=markup('span'),meta=markup('div');pic.className='avatar-foto';
      desenharAvatar(pic,item.foto,item.nome);meta.append(markup('strong',item.nome||'Associado'));
      if(g.estado>=2)meta.append(markup('small','Entregue · '+(item.entregue?fmt.format(new Date(item.entregue)):'Horário não registrado')));
      if(g.estado===3)meta.append(markup('small',label+' · '+(item.visto?fmt.format(new Date(item.visto)):'Horário não registrado')));
      row.append(pic,meta);sec.append(row);
    }
    box.append(sec);
  }
 }catch{if(valido())box.textContent='Informações indisponíveis.';}
};
let menuMsg=null;
function fecharMenuMsg(){menuMsg=null;if($('acoesMsg').open)$('acoesMsg').close();}
function botaoAvisoApagado(card){
 const b=markup('button','⋯');b.type='button';b.className='mrg-apagada-acoes';b.setAttribute('aria-label','Opções da mensagem apagada');b.onclick=()=>card.mrgAbrir?.();card.append(b);
}
function ativarMenuMensagem(card,row,direta){
 card.tabIndex=0;let timer,orig;
 card.mrgAbrir=()=>abrir();
 const abrir=()=>{
   clearTimeout(timer);const x=row();if(!x||!card.isConnected)return;
   menuMsg={x,direta,idDireto:directAtual?.id,ver:version};
   const total=!direta&&grupoDeInfo()&&disciplina.total31()&&scopeData().sala!=='df902bbc-2fdf-4938-b598-c8785f51c5bc';
   if(total)menuMsg.alvo31={c:canal==='geral'?'chat':'sala',g:scopeData().sala||null,m:x.id};
   show('apagarTotal31',!!total);
   $('apagarMsg').textContent='Apagar para todos';show('apagarSoMim',true);
   if(x.apagada){
    $('menuLegenda').textContent=total?'Retirar este aviso só neste aparelho ou para todo o grupo?':'Remove este aviso apenas da sua tela neste aparelho.';
    $('menuGrupo').replaceChildren();
    for(const id of ['editarTexto','editarMsg','salvarMsg','infoMsg'])show(id,false);
    show('apagarMsg',false);
    if(!$('acoesMsg').open)$('acoesMsg').showModal();
    return;
   }
   $('menuLegenda').textContent='Só a mensagem selecionada será alterada.';
   const grupoAtual=!direta&&grupoDeInfo();
   const acoesAnteriores=grupoAtual||x.minha&&podeEnviar&&(direta||canal!=='privado-grupo');
   show('editarTexto',false);show('editarMsg',acoesAnteriores&&x.minha&&podeEnviar&&!!x.texto);show('salvarMsg',false);
   show('apagarMsg',acoesAnteriores&&(!grupoAtual||x.minha&&podeEnviar||(canal==='geral'?(adm||modLivre):!!window.mrgSalasGerente?.())));
   const menu=$('menuGrupo');menu.replaceChildren();
   if(grupoAtual){
    $('menuLegenda').textContent='Escolha uma ação';
    card.mrgOpcoes?.(menu);disciplina.opcoes(menu,x);
    if(!podeEnviar&&x.texto)menu.append(botaoGrupo('Copiar texto',()=>(window.MRGCopy?window.MRGCopy.copyText(x.texto,"Texto copiado com sucesso"):navigator.clipboard.writeText(x.texto)).catch(()=>{})));
    if(pinEstado?.gerir){
     if(pinEstado.id===x.id)menu.append(botaoGrupo('Desafixar',()=>pinRPC('desafixar',x.id)));
     else{
      const b=markup('button','Fixar');b.type='button';b.onclick=()=>{
       $('menuLegenda').textContent='Duração da fixação · substitui a anterior deste grupo';
       menu.replaceChildren(...[1,7,30,0].map(n=>botaoGrupo(n===0?'Sempre':n===1?'24 horas':n+' dias',()=>pinRPC('fixar',x.id,n))));
      };menu.append(b);
     }
    }
   }
   show('infoMsg',x.minha&&(direta||grupoDeInfo())||grupoAtual&&x.extras?.info_lista===true);
   if(!$('acoesMsg').open)$('acoesMsg').showModal();
 };
 card.addEventListener('pointerdown',e=>{
   if(e.button!==0||e.target.closest('button,input,a,audio,video'))return;
   orig={x:e.clientX,y:e.clientY};clearTimeout(timer);timer=setTimeout(abrir,510);
 });
 card.addEventListener('pointermove',e=>{if(orig&&Math.hypot(e.clientX-orig.x,e.clientY-orig.y)>12)clearTimeout(timer)});
 ['pointerup','pointercancel','pointerleave'].forEach(evt=>card.addEventListener(evt,()=>clearTimeout(timer)));
 card.addEventListener('contextmenu',e=>{if(e.target.closest('button,input,a,audio,video'))return;e.preventDefault();abrir()});
 card.addEventListener('keydown',e=>{if(e.target===card&&(e.key==='ContextMenu'||e.shiftKey&&e.key==='F10'||e.key==='Enter')){e.preventDefault();abrir();}});
}
$('editarMsg').onclick=()=>{
 if(!menuMsg)return;$('menuGrupo').replaceChildren();show('infoMsg',false);$('editarTexto').value=menuMsg.x.texto;$('menuLegenda').textContent='Editar o texto da mensagem.';
 show('editarTexto',true);show('editarMsg',false);show('apagarMsg',false);show('apagarSoMim',false);show('apagarTotal31',false);show('salvarMsg',true);$('editarTexto').focus();
};
$('acoesMsg').addEventListener('close',()=>{menuMsg=null;});
async function aplicarMensagem(acao){
 const m=menuMsg;if(!m)return;
 const texto=$('editarTexto').value.trim(), apagar=acao==='apagar_uma';
 if(!apagar&&!texto){$('menuLegenda').textContent='Escreva o texto antes de salvar.';return;}
 $('salvarMsg').disabled=true;$('apagarMsg').disabled=true;
 try{
  if(m.direta){
    if(directAtual?.id!==m.idDireto)return;
    await rpcDireto(acao,{id:m.idDireto,mensagem:m.x.id,texto,atalho:podeEnviar});directAntigas=[];directAssinatura='';await diretoAtualizar();
  }else{
    if(m.ver!==version)return;
    await rpc(acao,{...scopeData(),id:m.x.id,texto,atalho:podeEnviar});
    if(m.ver===version){prev=prev.map(x=>x.id!==m.x.id?x:{...x,texto:apagar?'':texto,arquivo:apagar?null:x.arquivo,apagada:apagar,editada:!apagar,revisao:'local-'+Date.now()});sig='';await tick(true);}
  }
  fecharMenuMsg();say(apagar?'Mensagem apagada.':'Mensagem editada.',apagar?1500:0);
 }catch(err){$('menuLegenda').textContent=error(err);}
 finally{$('salvarMsg').disabled=false;$('apagarMsg').disabled=false;}
}
$('apagarTotal31').onclick=async()=>{
 const item=menuMsg,a=item?.alvo31,b=$('apagarTotal31');
 if(!a||b.disabled||item.ver!==version||!ativo||!grupoDeInfo()||!disciplina.total31()||a.g!==(scopeData().sala||null))return;
 if(!confirm(item.x.apagada?'Retirar este aviso para todos do grupo?':'Apagar totalmente esta mensagem para todos do grupo, sem deixar aviso? Esta ação não pode ser desfeita.'))return;
 b.disabled=true;
 try{
  const {data,error:err}=await chat.rpc('mrg_total31',{...a,confirmar:true});
  if(err||data!==true)throw Error();
  if(item.ver!==version)return;
  if(item===menuMsg)fecharMenuMsg();
  prev=prev.filter(x=>x.id!==a.m);novas=novas.filter(x=>x.id!==a.m);sig='';
  if(pinEstado?.id===a.m)limparPin();
  renderAtual();void tick(true);
 }catch{if(item===menuMsg)$('menuLegenda').textContent='Não foi possível confirmar a exclusão. Atualize o grupo.';}
 finally{b.disabled=false;}
};
$('apagarSoMim').onclick=()=>ocultarAvisoApagado(menuMsg);
$('apagarMsg').onclick=()=>{if(menuMsg?.x&&!menuMsg.x.apagada&&confirm('Apagar para todos e deixar o aviso de mensagem apagada?'))aplicarMensagem('apagar_uma');};
$('salvarMsg').onclick=()=>aplicarMensagem('editar_minha');

let directAtual=null,directRodando=false,directGeracao=0,directAntigas=[],directRecentes=[],directAssinatura='';
const directFotos=new Map();let directFotosDono='';
const dtime=(v)=>new Intl.DateTimeFormat('pt-BR',{hour:'2-digit',minute:'2-digit'}).format(new Date(v));
async function rpcDireto(acao,p={}){
 const {data,error}=await chat.rpc('mrg_comunidade_direto',{p_acao:acao,p:{...p,app_movel:podeEnviar}});if(error){voltarParaLoginMobile(error);throw error;}return data;
}
function diretoLimpar(){window.mrgCameraChat?.close();window.mrgFotoMensagem?.close();window.mrgTools?.reset();
 fecharTecladosEmoji();directGeracao++;directAtual=null;directAntigas=[];directRecentes=[];directAssinatura='';
 show('directHome',true);show('directFio',false);show('directMais',false);$('directStream').replaceChildren();
 $('directFala').value='';window.mrgChatComposer?.refresh();$('directFound').replaceChildren();$('directName').value='';
}
function linhaDireta(nome,resumo,foto){
 const b=markup('button');b.type='button';b.className='conv-linha directItem';
 const av=markup('span',nome.trim().split(/\s+/).slice(0,2).map(x=>x.charAt(0)).join('').toUpperCase());av.className='conv-avatar avatar-foto';av.setAttribute('aria-hidden','true');desenharAvatar(av,foto,nome);
 const t=markup('span');t.className='conv-resumo';t.append(markup('strong',nome),markup('small',resumo));
 b.append(av,t);return b;
}
function botaoDireto(texto,fn){
 const b=markup('button',texto);b.type='button';b.onclick=async()=>{b.disabled=true;try{await fn()}catch(err){say(error(err))}finally{b.disabled=false}};return b;
}
function pintarDireto(rows){
 const el=$('directStream'),fundo=el.scrollHeight-el.scrollTop-el.clientHeight<80,scroll=el.scrollTop;
 const lista=filtrarAvisosApagados(directAntigas.concat(rows),true),existing=new Map(Array.from(el.children,e=>[e.dataset.dmsg,e]));let cursor=el.firstElementChild;
 if(!lista.length){el.replaceChildren(markup('p','Nenhuma mensagem nesta conversa.'));return}
 for(const m of lista){
   const old=existing.get(String(m.id)),tag=JSON.stringify([m.revisao,m.apagada,m.arquivo,m.tipo,m.texto]);
   if(old&&old===cursor&&old._tag===tag){
    const c=old.querySelector('.recibo');if(c){c.textContent=m.recibo>1?'✓✓':'✓';c.dataset.estado=m.recibo;c.title=m.recibo===3?(m.arquivo?(m.tipo==='audio'?'Reproduzida':'Visualizada'):'Lida'):m.recibo===2?'Entregue':'Enviada';c.setAttribute('aria-label',c.title)}
    window.mrgTools?.decorate(old,m,true);cursor=old.nextElementSibling;continue
   }
   const card=markup('div');card._tag=tag;card.className='message'+(m.minha?' mine':'');card.dataset.dmsg=m.id;
   const texto=markup('p',m.apagada?'Mensagem apagada':m.texto);if(m.apagada)texto.className='muted';else mrgLinksChat(texto);
   const meta=markup('small',(m.editada&&!m.apagada?'Editada · ':'')+dtime(m.hora));meta.className='metaMsg';
   if(m.minha){const c=markup('span',m.recibo>1?'✓✓':'✓');c.className='recibo';c.dataset.estado=m.recibo;c.title=m.recibo===3?(m.arquivo?(m.tipo==='audio'?'Reproduzida':'Visualizada'):'Lida'):m.recibo===2?'Entregue':'Enviada';c.setAttribute('aria-label',c.title);meta.append(c)}
   card.append(texto,meta);window.mrgTools?.decorate(card,m,true);el.insertBefore(card,cursor);if(old===cursor&&old){cursor=old.nextElementSibling;old.remove()}
   ativarMenuMensagem(card,()=>m,true);
   if(m.apagada)botaoAvisoApagado(card);
 }
 while(cursor){const next=cursor.nextElementSibling;cursor.remove();cursor=next}el.scrollTop=fundo?el.scrollHeight:scroll;
}
async function confirmarDireto(){
 if(!directAtual||document.visibilityState!=='visible')return;
 const id=directAtual.id, el=$('directStream'), bounds=el.getBoundingClientRect();
 const itens=[];
 for(const m of directAntigas.concat(directRecentes)){
    if(m.minha||m.recibo>=3)continue;
    const elem=el.querySelector('[data-dmsg="'+m.id+'"]'), rect=elem?.getBoundingClientRect();
    const vista=rect&&rect.width>0&&rect.bottom>Math.max(bounds.top,0)&&rect.top<Math.min(bounds.bottom,innerHeight);
    const estado=vista&&!m.arquivo&&m.recibo>=2&&!document.querySelector('dialog[open]')?3:2;if(estado>m.recibo)itens.push({id:m.id,estado});
 }
 if(itens.length){await rpcDireto('confirmar',{id,itens:itens.slice(-30)});window.mrgPushAtualizar?.();}
}
async function diretoAtualizar(){
 if(directRodando||canal!=='direto'||!ativo)return;
 directRodando=true;const gen=directGeracao;
 try{
  if(directAtual){
    const rows=await rpcDireto('ler',{id:directAtual.id});
    if(gen!==directGeracao||canal!=='direto'||!ativo)return;
    directRecentes=rows;
    if(rows.length)directAntigas=directAntigas.filter(x=>x.id<rows[0].id);
    const firma=rows.map(m=>[m.id,m.recibo,m.revisao,JSON.stringify(m.extras),m.arquivo].join(':')).join(',');
    if(firma!==directAssinatura||!$('directStream').childElementCount){
      if(!directAssinatura&&!directAntigas.length)show('directMais',rows.length===30);
      directAssinatura=firma;pintarDireto(rows);
    }
    window.mrgAlertasVistoDireto?.(directAtual.id,rows.at(-1)?.id);await confirmarDireto();return;
  }
  if(directFotosDono!==who){directFotosDono=who;directFotos.clear();}
  const res=await rpcDireto('listar',{fotos_conhecidas:[...directFotos.keys()].slice(-120)});
  if(gen!==directGeracao||canal!=='direto'||!ativo)return;
  $('directOpt').checked=res.ativo;show('directSearch',res.ativo&&podeEnviar);
  const el=$('directList');el.replaceChildren();window.mrgTools?.sort(res.conversas,'direto');
  if(!res.conversas.length)el.append(markup('p','Nenhuma conversa direta por enquanto.'));
  for(const c of res.conversas){
   if(c.foto_id&&c.foto){directFotos.set(c.foto_id,c.foto);while(directFotos.size>120)directFotos.delete(directFotos.keys().next().value);}
   const b=linhaDireta(c.nome,c.estado==='aceito'?(c.previa||'Conversa aceita'):c.meu_pedido?'Aguardando aceite':'Pedido recebido',directFotos.get(c.foto_id));
   b.dataset.alerta='direto:'+c.id;
   if(c.estado==='aceito'){b.onclick=()=>abrirDireta(c);window.mrgTools?.label(b,c.nome);}
   else b.disabled=true;
   el.append(b);
   if(c.estado==='pedido'&&podeEnviar){
    if(!c.meu_pedido)el.append(botaoDireto('Aceitar',async()=>{await rpcDireto('aceitar',{id:c.id,atalho:true});diretoAtualizar()}),botaoDireto('Recusar',async()=>{await rpcDireto('recusar',{id:c.id,atalho:true});diretoAtualizar()}));
    else el.append(botaoDireto('Cancelar pedido',async()=>{await rpcDireto('encerrar',{id:c.id,atalho:true});diretoAtualizar()}));
   }
  }
 window.mrgAlertasPintar?.();
 }catch(err){if(gen===directGeracao){if(directAtual)diretoLimpar();say(error(err));}}
 finally{directRodando=false;if(gen!==directGeracao&&ativo&&canal==='direto')diretoAtualizar()}
}
function abrirDireta(c){
 diretoLimpar();directAtual=c;$('directTitulo').textContent=c.nome;
 desenharAvatar($('fotoDiretoPerfil'),directFotos.get(c.foto_id),c.nome);$('fotoDiretoPerfil').setAttribute('aria-label','Ver perfil de '+c.nome);
 show('directHome',false);show('directFio',true);show('directEnv',podeEnviar);show('directEncerrar',podeEnviar);show('directLeitura',!podeEnviar);
 diretoAtualizar();
}
$('fotoDiretoPerfil').onclick=async()=>{
 if(!ativo||canal!=='direto'||!directAtual)return;
 const c=directAtual,dlg=$('dialogCartaoPerfil'),gen=++cartaoVersao;
 cartaoDest=null;fotoInteiraPerfil='';show('abrirFotoInteira',false);show('cartaoPrivado',false);show('cartaoConversar',false);
 $('cartaoNome').textContent=c.nome;$('cartaoNomeReal').textContent='';$('cartaoEmail').textContent='';$('cartaoStatus').textContent='Carregando…';
 desenharAvatar($('cartaoFoto'),directFotos.get(c.foto_id),c.nome);
 if(!dlg.open)dlg.showModal();
 try{
   const x=await rpcDireto('perfil',{id:c.id,com_foto_ampliada:true});
   if(gen!==cartaoVersao||!dlg.open||canal!=='direto'||directAtual?.id!==c.id)return;
   $('cartaoNome').textContent=x.nome;$('cartaoStatus').textContent='';
   fotoInteiraPerfil=typeof x.foto_ampliada==='string'&&x.foto_ampliada.startsWith('/9j/')?x.foto_ampliada:'';
   desenharAvatar($('cartaoFoto'),fotoInteiraPerfil||x.foto,x.nome);desenharAvatar($('fotoDiretoPerfil'),x.foto,x.nome);
   show('abrirFotoInteira',!!fotoInteiraPerfil);$('cartaoNomeReal').textContent=adm?x.nome_cadastro||'':'';$('cartaoEmail').textContent=adm?x.email_adm||'':'';
   show('cartaoPrivado',adm&&(!!x.nome_cadastro||!!x.email_adm));
   for(const id of ['cartaoNomeReal','cartaoRotuloNome'])show(id,adm&&!!x.nome_cadastro);
   for(const id of ['cartaoEmail','cartaoRotuloEmail'])show(id,adm&&!!x.email_adm);
 }catch(e){if(gen===cartaoVersao&&dlg.open)$('cartaoStatus').textContent=error(e);}
};
$('directVoltar').onclick=()=>{diretoLimpar();diretoAtualizar()};
$('directEncerrar').onclick=async()=>{
 if(!directAtual||!confirm('Encerrar esta conversa? Não será possível mandar novas mensagens entre estas contas por aqui.'))return;
 try{await rpcDireto('encerrar',{id:directAtual.id,atalho:podeEnviar});diretoLimpar();diretoAtualizar()}catch(err){say(error(err))}
};
$('directOpt').onchange=async()=>{
 try{await rpcDireto('preferencia',{ativo:$('directOpt').checked});$('directFound').replaceChildren();diretoAtualizar()}catch(err){say(error(err));diretoAtualizar()}
};
$('directSearch').onsubmit=async ev=>{
 ev.preventDefault();const gen=directGeracao, nome=$('directName').value.trim();
 try{
 const pessoas=await rpcDireto('buscar',{nome});if(gen!==directGeracao||canal!=='direto')return;
 const el=$('directFound');el.replaceChildren();
 if(!pessoas.length)el.append(markup('p','Nenhum associado disponível com esse nome.'));
 for(const p of pessoas){
 const b=linhaDireta(p.nome,'Enviar pedido de conversa');
 b.onclick=async()=>{if(!confirm('Pedir para conversar com '+p.nome+'?'))return;b.disabled=true;
 try{await rpcDireto('pedir',{perfil:p.id,atalho:podeEnviar});b.remove();say('Pedido enviado. Aguarde o aceite.');diretoAtualizar()}catch(err){say(error(err));b.disabled=false}};
 el.append(b);}
 }catch(err){say(error(err))}
};
let directEnviando=false, directScrollTimer;
$('directEnv').onsubmit=async ev=>{
 ev.preventDefault();if(!directAtual||!podeEnviar||directEnviando)return;
 const gen=directGeracao, texto=$('directFala').value.trim();if(!texto&&!window.mrgTools?.file())return;
 directEnviando=true;
 try{const id=directAtual.id,resposta=window.mrgTools?.reply(),arquivo=await window.mrgTools?.upload(id,gen);if(gen!==directGeracao)return;await rpcDireto('enviar',{id,texto,atalho:true,resposta,arquivo});if(gen===directGeracao){window.mrgTools?.clear();$('directFala').value='';window.mrgChatComposer?.refresh();diretoAtualizar();say('Mensagem enviada.',1500);}}
 catch(err){say(error(err))}finally{directEnviando=false;}
};
$('directMais').onclick=async()=>{
 const antes=directAntigas[0]?.id??directRecentes[0]?.id,gen=directGeracao;if(!antes||!directAtual)return;
 $('directMais').disabled=true;
 try{
  const rows=await rpcDireto('ler',{id:directAtual.id,antes});if(gen!==directGeracao)return;
  const el=$('directStream'),dist=el.scrollHeight-el.scrollTop;directAntigas=rows.concat(directAntigas);
  show('directMais',rows.length===30);pintarDireto(directRecentes);el.scrollTop=Math.max(0,el.scrollHeight-dist);
 }catch(err){say(error(err))}finally{$('directMais').disabled=false;}
};
$('directStream').addEventListener('scroll',()=>{clearTimeout(directScrollTimer);directScrollTimer=setTimeout(()=>confirmarDireto().catch(()=>{}),250)},{passive:true});

const colecaoEmoji={
 'Carinhas':'😀 😃 😄 😁 😆 😅 😂 🤣 🙂 🙃 😉 😊 😇 🥰 😍 🤩 😘 😋 😛 😜 🤪 🤗 🤔 🫢 🫣 🤫 🤐 😐 😶 😏 🙄 😬 😌 😴 🤤 😮 😳 🥹 🥺 😢 😭 😱 😤 😡 🤯 😎 🥸 🤓 🥳 🤠',
 'Gestos':'👋 🤚 ✋ 🖐️ 🖖 👌 🤌 🤏 ✌️ 🤞 🤟 🤙 👈 👉 👆 👇 ☝️ 👍 👎 ✊ 👊 🤝 👏 🙌 👐 🤲 🙏 💪 💅 👀 👁️ 🫶 🤷 🤦 💁 🙋',
 'Corações':'❤️ 🧡 💛 💚 💙 💜 🤎 🖤 🤍 🩷 🩵 🩶 💔 ❤️‍🔥 ❤️‍🩹 💕 💞 💓 💗 💖 💘 💝 ❣️ ✨ 💫 ⭐ 🌟 🔥',
 'Festa':'🎉 🎊 🥳 🎈 🪩 🎂 🧁 🎁 🎀 🏆 🥇 🎯 🎵 🎶 🎤 🎧 🎬 🥁 🎸 🥂 🍰 🍿',
 'Objetos':'💡 🔔 🔕 📣 📢 📷 🎥 🎙️ 📱 💻 ⌚ 📌 📎 ✏️ 📝 📅 ⏰ ⏳ 🔒 🔑 ☕ 🚀 ✈️ 🛠️ 🧰',
 'Símbolos':'✅ ❌ ❎ ✔️ ✖️ ➕ ➖ ➡️ ⬅️ ⬆️ ⬇️ 🔄 💯 ⚠️ 🚫 ❓ ❗ 📍 🔝 🆗 🆒 🔵 🟣 🟢 🔴 🟡 ⚪ ♻️ 🎵',
 'Natureza':'🐶 🐱 🐭 🐹 🐰 🦊 🐻 🐼 🦁 🐯 🦋 🐝 🌹 🌷 🌻 🌸 🌿 🍀 🌱 🌴 ☀️ 🌙 🌈 ⚡ ☁️ ❄️ 🌊'
};
const atalhosEmoji='😊 😂 ❤️ 👍 👏 🙏 🔥 🎉'.split(' ');
const tecladosEmoji=[];
function fecharTecladosEmoji(){for(const fechar of tecladosEmoji)fechar(false,false);}
function criarTecladoEmoji(id,campo){
 const input=$(campo),botao=$(id+'Botao'),rapido=$(id+'Rapidos'),categorias=$(id+'Categorias'),grade=$(id+'Grade');
 let aberto=false,interagindo=false,cursor=null,cat='Carinhas';
 const salvarCursor=()=>{cursor=[input.selectionStart??input.value.length,input.selectionEnd??input.value.length]};
 function inserir(emoji){
   if(!aberto)salvarCursor();
   const [inicio,fim]=cursor||[input.value.length,input.value.length];
   if(input.value.length+emoji.length-(fim-inicio)>input.maxLength)return;
   input.setRangeText(emoji,inicio,fim,'end');salvarCursor();
   input.dispatchEvent(new Event('input',{bubbles:true}));
   if(!aberto&&document.activeElement!==input)input.focus({preventScroll:true});
 }
 function botaoEmoji(emoji){
   const b=markup('button',emoji);b.type='button';
   b.onpointerdown=ev=>{if(!aberto)ev.preventDefault()};
   b.onclick=()=>inserir(emoji);return b;
 }
 function desenharCategoria(){
   grade.replaceChildren(...colecaoEmoji[cat].split(' ').map(botaoEmoji));grade.scrollTop=0;
   for(const b of categorias.children)b.setAttribute('aria-pressed',String(b.textContent===cat));
 }
 function mudar(mostrar,restaurar){
   if(mostrar){
     if(input===document.activeElement||!cursor)salvarCursor();
     aberto=true;interagindo=true;input.blur();
   }else{aberto=false;if(!restaurar){interagindo=false;cursor=null;}}
   show(id+'Painel',aberto);show(id+'Rapidos',!aberto&&interagindo);
   botao.textContent=aberto?'⌨':'☺';
   botao.setAttribute('aria-label',aberto?'Voltar ao teclado':'Abrir emojis');
   botao.setAttribute('aria-expanded',String(aberto));
   if(!mostrar&&restaurar){input.focus({preventScroll:true});if(cursor)input.setSelectionRange(...cursor);}
 }
 botao.onpointerdown=ev=>{if(document.activeElement===input)ev.preventDefault()};
 botao.onclick=()=>mudar(!aberto,aberto);
 for(const nome of Object.keys(colecaoEmoji)){
   const b=markup('button',nome);b.type='button';b.onclick=()=>{cat=nome;desenharCategoria()};categorias.append(b);
 }
 rapido.append(...atalhosEmoji.map(botaoEmoji));desenharCategoria();
 for(const evt of ['focus','input','click','keyup','select'])input.addEventListener(evt,()=>{
   if(evt==='focus'){if(aberto)mudar(false,false);interagindo=true;show(id+'Rapidos',true);}
   if(!aberto)salvarCursor();
 });
 input.addEventListener('keydown',ev=>{if(ev.key==='Escape')mudar(false,false)});
 $(id+'Painel').addEventListener('keydown',ev=>{if(ev.key==='Escape')mudar(false,true)});
 tecladosEmoji.push(mudar);
}
criarTecladoEmoji('emGrupo','fala');criarTecladoEmoji('emDireto','directFala');

function duracaoAmostrasMp4(buffer){
 try{
 const v=new DataView(buffer),end=buffer.byteLength,u=i=>v.getUint32(i),type=i=>String.fromCharCode(...new Uint8Array(buffer,i,4));
 function boxes(a,b){
    const out=[];
    for(let p=a;p+8<=b;){
      let n=u(p),h=8;if(n===1){if(p+16>b)return [];n=v.getBigUint64(p+8);if(n>BigInt(b-p))return [];n=Number(n);h=16;}else if(n===0)n=b-p;
      if(n<h||n>b-p)return [];out.push({t:type(p+4),a:p+h,b:p+n});p+=n;
    }
    return out;
 }
 const inside=(x,t)=>x?boxes(x.a,x.b).find(z=>z.t===t):undefined, root=boxes(0,end),moov=root.find(x=>x.t==='moov');
 if(!moov)return 0;
 let trackID, scale, stts;
 for(const trak of boxes(moov.a,moov.b).filter(x=>x.t==='trak')){
   const mdia=inside(trak,'mdia'), hdlr=inside(mdia,'hdlr'), mdhd=inside(mdia,'mdhd'), tkhd=inside(trak,'tkhd');
   if(!hdlr||!mdhd||!tkhd||type(hdlr.a+8)!=='soun')continue;
   trackID=u(tkhd.a+(v.getUint8(tkhd.a)===1?20:12));scale=u(mdhd.a+(v.getUint8(mdhd.a)===1?20:12));
   stts=inside(inside(inside(mdia,'minf'),'stbl'),'stts');break;
 }
 if(!trackID||!scale)return 0;
 const mvex=inside(moov,'mvex'), trex=mvex&&boxes(mvex.a,mvex.b).find(x=>x.t==='trex'&&u(x.a+4)===trackID);
 let soma=0;
 for(const moof of root.filter(x=>x.t==='moof')){
    for(const traf of boxes(moof.a,moof.b).filter(x=>x.t==='traf')){
      const tfhd=inside(traf,'tfhd');if(!tfhd||u(tfhd.a+4)!==trackID)continue;
      const f=u(tfhd.a)&0xffffff;let p=tfhd.a+8+(f&1?8:0)+(f&2?4:0);
      const padrao=f&8?u(p):(trex?u(trex.a+12):0);
      for(const trun of boxes(traf.a,traf.b).filter(x=>x.t==='trun')){
        const flag=u(trun.a)&0xffffff,n=u(trun.a+4), stride=(flag&0x100?4:0)+(flag&0x200?4:0)+(flag&0x400?4:0)+(flag&0x800?4:0);
        let q=trun.a+8+(flag&1?4:0)+(flag&4?4:0);
        if(n>200000||q+n*stride>trun.b)return 0;
        if(!(flag&0x100)){if(!padrao&&n)return 0;soma+=n*padrao;}
        else for(let j=0;j<n;j++,q+=stride)soma+=u(q);
      }
    }
 }
 if(!soma&&stts){
    const n=u(stts.a+4);if(stts.a+8+n*8>stts.b)return 0;
    for(let j=0,p=stts.a+8;j<n;j++,p+=8)soma+=u(p)*u(p+4);
 }
 return Number.isSafeInteger(soma)&&soma>0?soma/scale:0;
 }catch{return 0;}
}
