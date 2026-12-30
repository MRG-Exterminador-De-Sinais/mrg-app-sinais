'use strict';
(()=>{
const el=(tag,t,cls)=>{const n=document.createElement(tag);if(t!=null)n.textContent=t;if(cls)n.className=cls;return n};
const css=el('style',`
.ev26{font:inherit;max-width:min(95vw,490px);width:440px;background:#112637;color:#f5faf8;border:1px solid #476677;border-radius:20px;padding:16px;max-height:86dvh;overflow:auto}
.ev26::backdrop{background:#06101cc9}.ev26 label,.ev26 input:not([type=checkbox]),.ev26 button,.v26 button{display:block;width:100%;margin:6px 0}
.ev26 input{font-size:16px}.ev26 input[type=checkbox]{width:20px}.ev26 canvas,.ev26 video{width:100%;border-radius:15px}
.ev26 h3{margin:7px 0}.ev26 button,.v26 button{border-radius:12px;padding:10px}
.ev26 .sub26{background:#25485c;color:white}.v26{width:min(65vw,365px);font-size:14px;white-space:normal}
#stream .v26 button{background:#e3eeed;color:#15372f;text-align:left;overflow-wrap:anywhere}
.v26 meter{display:block;width:100%;height:9px}.v26 small{display:block}.ev26 .v26{color:white}
#barra26{flex:none;width:100%;font-size:14px;padding:6px;overflow:hidden;white-space:nowrap;text-overflow:ellipsis}
`);document.head.append(css);
const dlg=el('dialog',null,'ev26'),bar=el('button',null);bar.id='barra26';bar.hidden=true;bar.type='button';$('stream').before(bar);document.body.append(dlg);
let snapshot=null,group='',stamp=0,clock=0,mode='',timer,mediaUrl='',counter=0,rec=null,next=0;
const now=()=>Date.now()+clock;
const br=t=>new Date(t).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo',day:'2-digit',month:'2-digit',hour:'2-digit',minute:'2-digit'});
function context(){return ativo&&grupoDeInfo()&&scopeData().sala!=='df902bbc-2fdf-4938-b598-c8785f51c5bc'&&!$('fio').hidden?(scopeData().sala||'livre'):''}
function fail(e){say(e?.message||'Não foi possível concluir. Atualize o grupo.',4700)}
function btn(t,fn,cls){const n=el('button',t,cls);n.type='button';n.onclick=async ev=>{ev.stopPropagation();n.disabled=true;try{await fn()}catch(e){if(dlg.open)dlg.querySelector('output').textContent=e.message;else fail(e)}finally{n.disabled=false}};return n}
function close(){if(dlg.open)dlg.close();mode='';clearInterval(timer);if(mediaUrl)URL.revokeObjectURL(mediaUrl);mediaUrl='';dlg.replaceChildren()}
dlg.oncancel=e=>{e.preventDefault();close()}
function open(title,k){close();mode=k;const o=el('output');o.setAttribute('role','alert');dlg.append(btn('Fechar ×',close,'sub26'),el('h3',title),o);dlg.showModal()}
async function api(acao,p={},g=group){
 if(!g)throw Error('Abra o grupo novamente.')
 const {data,error}=await chat.rpc('mrg_eventos26',{acao,p:{...p,sala:g==='livre'?null:g}})
 if(error)throw Error(error.message||'Acesso indisponível')
 return data
}
function field(label,val='',type='text'){
 const l=el('label',label+' '),i=el('input');i.type=type;i.value=val;l.append(i);dlg.append(l);return i
}
function form(draw){
 open(draw?'Sorteio digital aleatório':'Criar enquete','form')
 const title=draw?{value:'Sorteio digital aleatório'}:field('Pergunta');title.maxLength=180
 const list=[]
 let multi,ate,n,date
 if(draw){
 ate=field('Quantidade de participantes',10,'number');ate.min='2';ate.max='1000000';ate.step='1'
 const faixa=el('small');dlg.append(faixa)
 n=field('Quantidade de prêmios',1,'number');n.min='1';n.step='1'
 ate.oninput=()=>{n.max=String(Math.min(10,+ate.value));faixa.textContent=ate.value&&ate.validity.valid?'Números de 1 a '+ate.value:'Informe pelo menos 2 participantes.'}
 ate.oninput()
 date=field('Data e hora de Brasília','','datetime-local')
 dlg.append(el('p','Cada número pode sair uma única vez. Toque em Preparar sorteio e confira os números antes de iniciar.'))
 }else{
 const box=el('div');dlg.append(box)
 function add(){
 if(list.length>=12)return
 const i=el('input');i.placeholder='Opção '+(list.length+1);i.maxLength=90;i.setAttribute('aria-label',i.placeholder);list.push(i);box.append(i)
 }
 add();add();dlg.append(btn('+ Adicionar opção',add,'sub26'));multi=field('Permitir várias respostas','','checkbox');multi.checked=true;
 dlg.append(el('small','Os integrantes poderão ver quem votou em cada opção pelo nome público.'))
 }
 dlg.append(btn(draw?'Agendar':'Enviar enquete',async()=>{
 const g=group
 if(!title.value.trim())throw Error('Informe o título.')
 if(draw&&(!ate.value||!n.value||!ate.checkValidity()||!n.checkValidity()))throw Error('Confira a quantidade de participantes e de prêmios.')
 if(draw&&!date.value)throw Error('Escolha a data e a hora.')
 await api(draw?'agendar':'enquete',{titulo:title.value.trim(),...(draw?{de:1,ate:+ate.value,premios:+n.value,quando:date.value+'-03:00'}:{opcoes:list.map(x=>x.value.trim()).filter(Boolean),multi:multi.checked})})
 if(g!==context())return;close();await tick(true);await refresh()
 }))
}
function poll(e,box){
 box.replaceChildren(el('small',e.fimVoto?'Encerrada':e.multi?'Selecione uma ou mais opções':'Selecione uma opção'))
 e.opcoes.forEach((label,i)=>{
 const opcao=i+1,selected=e.meus?.includes(opcao),count=e.contagens?.[opcao]||0
 const b=btn((selected?'✓ ':'○ ')+label+' · '+count,async()=>{await api('votar',{id:e.id,opcao,marcar:!selected});await refresh()})
 b.disabled=e.fimVoto||!podeEnviar;b.setAttribute('aria-pressed',String(!!selected));const line=el('meter');line.max=Math.max(1,e.votantes);line.value=count;b.append(line);box.append(b)
 })
 box.append(btn('Ver votos · '+e.votantes,async()=>{
 const g=group,v=await api('votos',{id:e.id});if(g!==context())return
 open(e.titulo,'votos');e.opcoes.forEach((o,i)=>{dlg.append(el('h4',o));const a=v.filter(x=>x.opcao===i+1);if(!a.length)dlg.append(el('small','Sem votos'));for(const x of a)dlg.append(el('div',x.nome+' · '+br(x.hora)))})
 }))
 if(!e.fimVoto&&podeEnviar&&(e.minha||snapshot.dono))box.append(btn('Encerrar enquete',async()=>{if(confirm('Encerrar a votação?')){await api('encerrar',{id:e.id});await refresh()}}))
}
function frame(canvas,e,elapsed){
 const c=canvas.getContext('2d'),ready=e.numeros?.length===e.premios,prep=!e.inicio||elapsed<0
 const mint='#62edbd',dim='#b6cad7'
 function rect(x,y,w,h,r,col){c.fillStyle=col;c.beginPath();c.roundRect(x,y,w,h,r);c.fill()}
 function line(t,x,y,size,color,width=560){c.fillStyle=color;c.textAlign='center';c.font='bold '+size+'px sans-serif';c.fillText(t,x,y,width)}
 const bg=c.createLinearGradient(0,0,600,400);bg.addColorStop(0,'#102c43');bg.addColorStop(1,'#051622');c.fillStyle=bg;c.fillRect(0,0,640,400)
 line('MRG',320,39,18,mint)
 line(ready?'Resultado do sorteio':'Sorteio digital aleatório',320,84,32,'white')
 if(prep){
 rect(45,119,315,115,18,'#1c3a50');rect(372,119,223,115,18,'#1c3a50')
 line('PARTICIPANTES',202,155,18,dim);line('1 a '+e.ate,202,207,38,'white',270)
 line('PRÊMIOS',483,155,18,dim);line(e.premios,483,207,38,'white')
 rect(104,267,432,60,30,mint);line('Preparando o sorteio…',320,306,25,'#072735')
 }else if(!ready){
 const angle=elapsed*4.4;c.lineWidth=11;c.lineCap='round'
 for(const [col,len] of [['#21455c',2*Math.PI],[mint,4.1]]){
 c.strokeStyle=col;c.beginPath();c.arc(320,189,56,angle,angle+len);c.stroke()}
 c.fillStyle='#fff';c.beginPath();c.arc(320+56*Math.cos(angle+4.1),189+56*Math.sin(angle+4.1),8,0,Math.PI*2);c.fill()
 line('Sorteando…',320,305,32,'white')
 }else{
 const cols=Math.min(5,e.premios),w=560/cols
 e.numeros.forEach((num,i)=>{
 const row=Math.floor(i/cols),qty=Math.min(cols,e.premios-row*cols),x=320+(i%cols-(qty-1)/2)*w,y=cols===e.premios?214:162+row*111
 rect(x-w/2+5,y-51,w-10,102,15,'#1a3c50')
 line((i+1)+'º prêmio',x,y-18,16,dim,w-21);line(num,x,y+31,42,mint,w-24)
 })
 }
 line('Números de 1 a '+e.ate+'   •   '+e.premios+(e.premios===1?' prêmio':' prêmios')+'   •   '+br(e.inicio||e.quando)+' (Brasília)',320,372,16,dim)
}
function mime(){
 return window.MediaRecorder&&HTMLCanvasElement.prototype.captureStream&&['video/mp4;codecs=avc1.42E01E','video/mp4','video/webm;codecs=vp8','video/webm'].find(t=>MediaRecorder.isTypeSupported(t))
}
function record(e,g){
 if(rec||!mime())return
 const canvas=el('canvas');canvas.width=640;canvas.height=400
 const parts=[],type=mime(),s=canvas.captureStream(10)
 const r=new MediaRecorder(s,{mimeType:type,videoBitsPerSecond:100000});rec=r
 r.eventId=e.id
 let done=false
 const loop=setInterval(()=>{
 const item=snapshot?.itens.find(x=>x.id===e.id)
 if(!item||context()!==g){if(r.state==='recording')r.stop();return}
 frame(canvas,item,(now()-Date.parse(item.inicio))/1000)
 if(item.fim&&now()>=Date.parse(item.fim)&&r.state==='recording'){done=!!item.numeros?.length;r.stop()}
 },100)
 r.ondataavailable=x=>{if(x.data.size)parts.push(x.data)}
 r.onstop=async()=>{clearInterval(loop);s.getTracks().forEach(t=>t.stop());rec=null
 if(!done)return
 try{
 const blob=new Blob(parts,{type:type.split(';')[0]})
 const dados=await new Promise((ok,no)=>{const f=new FileReader();f.onload=()=>ok(f.result.split(',')[1]);f.onerror=no;f.readAsDataURL(blob)})
 await api('gravar',{id:e.id,mime:blob.type,dados},g)
 if(context()===g)await refresh()
 }catch{fail(Error('Gravação indisponível. Confira o resultado no grupo.'))}}
 try{r.start()}catch(err){clearInterval(loop);s.getTracks().forEach(t=>t.stop());rec=null;throw err}
}
function stage(e){
 open(e.titulo,'live'+e.id)
 const canvas=el('canvas');canvas.width=640;canvas.height=400;dlg.append(canvas)
 if(e.minha&&!e.inicio&&podeEnviar){
 if(!rec)record(e,group)
 const ate=field('Participantes de 1 até',e.ate,'number'),n=field('Quantidade de prêmios',e.premios,'number')
 const g=group
 let draft,chain=Promise.resolve()
 const payload=()=>({id:e.id,ate:+ate.value,premios:+n.value})
 function save(){
  const args=payload()
  if(!Number.isInteger(args.ate)||args.ate<2||args.ate>1000000||!Number.isInteger(args.premios)||args.premios<1||args.premios>Math.min(10,args.ate))throw Error('Confira os participantes e os prêmios.')
  chain=chain.catch(()=>{}).then(async()=>{if(g!==context()||mode!=='live'+e.id)return;await api('configurar',args,g);await refresh()})
  return chain
 }
 ate.oninput=n.oninput=()=>{clearTimeout(draft);draft=setTimeout(()=>{try{save().catch(fail)}catch{}},300)}
 const go=btn('Iniciar sorteio',async()=>{
  if(now()<Date.parse(e.quando))throw Error('Aguarde o horário marcado.')
  if(rec?.eventId!==e.id)throw Error('Reabra a preparação para gravar.')
  clearTimeout(draft);ate.disabled=n.disabled=true
  try{await save();if(g!==context()||mode!=='live'+e.id)return
  await api('rodar',payload(),g);go.hidden=true;ate.parentNode.hidden=n.parentNode.hidden=true;await refresh()}
  catch(err){ate.disabled=n.disabled=false;throw err}
 })
 go.style.cssText='max-width:320px;margin:14px auto;text-align:center;background:#62edbd;color:#062339;font-weight:bold'
 dlg.append(go,el('small','Os participantes veem os valores confirmados. Mantenha o grupo aberto até o fim da gravação.'))
 }
 const result=el('div');dlg.append(result)
 timer=setInterval(()=>{
 const item=snapshot?.itens.find(x=>x.id===e.id);if(!item){close();return}
 frame(canvas,item,(now()-Date.parse(item.inicio))/1000)
 if(now()>=Date.parse(item.fim)){clearInterval(timer);panel();return}
 result.textContent=item.numeros?.length?'Resultado do sorteio · '+item.numeros.join(' · '):item.inicio?'Sorteando…':'Preparando o sorteio…'
 },100)
}
function panel(polls=false){
 if(!snapshot)return
 open(polls?'Enquetes':'Sorteio digital aleatório',polls?'polls':'panel')
 if(polls&&podeEnviar)dlg.append(btn('Criar enquete',()=>form(false)))
 if(!polls&&snapshot.dono&&podeEnviar)dlg.append(btn('Agendar sorteio',()=>form(true)))
 const search=el('input');search.type='search';search.placeholder='Pesquisar nas enquetes carregadas';search.oninput=()=>{for(const node of dlg.querySelectorAll('.pollNav26'))node.hidden=!node.textContent.toLowerCase().includes(search.value.toLowerCase())};if(polls)dlg.append(search)
 if(!polls&&!snapshot.itens.some(x=>!x.mid))dlg.append(el('p','Nenhum sorteio disponível neste grupo.'))
 for(const e of snapshot.itens){
 if(!!e.mid!==polls)continue
 if(e.mid){const wrap=el('div',null,'pollNav26');wrap.append(btn('📊 '+e.titulo,()=>{close();document.querySelector('#stream [data-id="'+e.mid+'"]')?.scrollIntoView({block:'center'})},'sub26'));dlg.append(wrap);continue}
 dlg.append(el('hr'))
 dlg.append(el('div',br(e.quando)+' · Brasília · '+e.de+' a '+e.ate+' · Prêmios: '+e.premios))
 if(!e.preparo&&e.minha&&podeEnviar){
 const prep=btn('Preparar sorteio',async()=>{
 if(!mime()||rec)throw Error('Use o Chrome no PC com gravação disponível.')
 const g=group;await api('preparar',{id:e.id});await refresh()
 const item=snapshot?.itens.find(x=>x.id===e.id)
 if(item&&g===context())stage(item)
 })
 prep.style.cssText='max-width:320px;margin:14px auto;background:#62edbd;color:#062339;font-weight:bold;text-align:center'
 dlg.append(prep)
 }
 if(e.preparo&&(!e.fim||now()<Date.parse(e.fim)))dlg.append(btn(e.minha&&!e.inicio?'Continuar preparação':'🔴 Assistir agora',()=>stage(e)))
 if(e.fim&&now()>=Date.parse(e.fim)){
 dlg.append(el('h4','Resultado do sorteio'),el('p',(e.numeros||[]).map((n,i)=>(i+1)+'º · '+n).join('   ')))
 dlg.append(el('small','Disponível até '+br(Date.parse(e.fim)+86400000)+' (Brasília)'))
 if(e.gravado)dlg.append(btn('▶ Ver gravação',async()=>{
 const g=group,z=await api('video',{id:e.id});if(g!==context()||mode!=='panel')return
 open(e.titulo,'replay'+e.id);const v=el('video');v.controls=true;v.playsInline=true
 mediaUrl=URL.createObjectURL(new Blob([Uint8Array.from(atob(z.dados),x=>x.charCodeAt(0))],{type:z.mime}));v.src=mediaUrl;dlg.append(v);v.play().catch(()=>{})
 }))
 else dlg.append(el('small',' · Vídeo ainda indisponível'))
 }
 if(e.minha&&podeEnviar)dlg.append(btn(e.inicio?'Remover sorteio e vídeo':'Cancelar agendamento',async()=>{
 if(confirm('Retirar este sorteio do grupo e excluir a gravação?')){await api('remover',{id:e.id});await refresh();panel()}
 },'sub26'))
 }
}
function sync(){
 const g=context();if(g===group)return
 group=g;stamp++;snapshot=null;next=0;close();bar.hidden=true
 document.querySelectorAll('.v26').forEach(x=>x.remove())
}
async function refresh(){
 sync();if(!group)return
 const g=group,seq=++counter,ver=stamp
 const ids=[...document.querySelectorAll('#stream .message[data-id]')].filter(c=>c.querySelector('p')?.textContent.startsWith('📊 Enquete · ')).map(c=>c.dataset.id).slice(-150)
 const data=await api('listar',{ids})
 if(g!==context()||seq!==counter||ver!==stamp)return
 const previous=JSON.stringify(snapshot?.itens);snapshot=data;clock=Date.parse(data.agora)-Date.now()
 const draws=data.itens.filter(x=>!x.mid)
 const e=draws.find(x=>!x.fim||Date.parse(x.fim)>now())||draws[0]
 next=Date.now()+(e?.preparo&&(!e.fim||Date.parse(e.fim)>now())?950:e&&!e.inicio&&Date.parse(e.quando)<now()+10000?2000:ids.length?8000:25000)
 bar.hidden=!e
 if(e){
 const live=e.preparo&&(!e.fim||Date.parse(e.fim)>now())
 bar.textContent=(live?(e.inicio?'🔴 Ao vivo · ':'Preparando · '):e.fim?(e.gravado?'▶ Gravação · ':'Resultado · '):'Sorteio '+br(e.quando)+' · ')+e.titulo
 bar.onclick=()=>live?stage(e):panel()
 }
 if(mode==='panel'&&previous!==JSON.stringify(data.itens))panel()
 for(const box of document.querySelectorAll('#stream .v26'))if(!data.itens.some(it=>String(it.mid)===box.closest('[data-id]')?.dataset.id))box.remove()
 if((mode.startsWith('replay')||mode.startsWith('live'))&&!draws.some(x=>mode.endsWith(x.id)))close()
 for(const item of data.itens.filter(x=>x.mid)){
 const card=document.querySelector('#stream .message[data-id="'+item.mid+'"]');if(!card)continue
 let box=card.querySelector('.v26')
 if(!box){box=el('div',null,'v26');card.querySelector('p')?.after(box)}
 const tag=JSON.stringify(item);if(box.dataset.tag!==tag){box.dataset.tag=tag;poll(item,box)}
 }
}
const menu=btn('Enquetes',async()=>{$('menuFio').open=false;await refresh();panel(true)})
const sorteador=btn('Sorteio digital aleatório',async()=>{$('menuFio').open=false;await refresh();panel()});sorteador.id='sorteador26'
menu.id='evMenu26';$('menuFioItens').prepend(menu,sorteador)
const quick=btn('Enquete',()=>{menuCamera(false);sync();form(false)},'acaoMidia');$('botoesMidia').append(quick)
function cycle(){
 sync();menu.hidden=sorteador.hidden=quick.hidden=!group
 if(!group||document.hidden)return
 if(snapshot?.itens.some(e=>e.fim&&Date.parse(e.fim)+86400000<=now())){close();bar.hidden=true;snapshot=null;next=0}
 if(Date.now()>=next){next=Date.now()+12000;refresh().catch(()=>{bar.hidden=true;close();snapshot=null;document.querySelectorAll('.v26').forEach(n=>n.remove())})}
}
window.mrgEventosNav=()=>{sync();menu.hidden=sorteador.hidden=quick.hidden=!group}
window.mrgEventosLimpar=()=>{stamp++;group='';snapshot=null;bar.hidden=true;close()}
setInterval(cycle,900);cycle()
})()
