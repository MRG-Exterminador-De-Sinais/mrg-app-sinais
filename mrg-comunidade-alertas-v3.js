
'use strict';
(()=>{
 if(typeof chat==='undefined'||!$('mrgNaoLidasTotal'))return;
 let dados=new Map(), total=0, conta=0, pronto=false, carregando=false, versao=0, consulta=0, contexto='', ultimoPull=0, refreshPendente=false;
 let escolhidos=new Map(), todos=false, menuTimer, menuSeq=0, toastTimer, marcaVistos=new Map(), salto=false;
 const $tot=$('mrgNaoLidasTotal'), painel=$('mrgMencoesSugestoes'), fala=$('fala'), btnM=$('mrgMencaoIr'), voltar=$('mrgMencaoVoltar'), saltoBox=$('mrgPularMencao');
 const cap=n=>n>99?'99+':String(n);
 async function api(acao,p={}){
  const {data,error}=await chat.rpc('mrg_comunidade_alertas_v3',{p_acao:acao,p});
  if(error)throw error;return data;
 }
 function chave(p=scopeData()){
  if(p.canal==='geral')return 'geral';
  if(p.canal==='adm')return 'adm:'+(adm?p.pessoa||'':who);
  if(p.canal==='privado-grupo'&&p.sala_tipo==='sala')return 'sala:'+p.sala;
  if(p.canal==='privado-grupo'&&p.sala_tipo==='atendimento')return 'at:'+(p.associado||who);
  return '';
 }
 function deGrupo(p=scopeData()){return p.canal==='geral'||p.canal==='privado-grupo'&&p.sala_tipo==='sala';}
 function configFixa(){
  for(const [id,key,prefix] of [['geral','geral',false],['priv','adm:',true],['direto','direto:',true],['mrgAtendimentoAbrir','at:',true]]){
   const el=$(id);if(el){el.dataset.alerta=key;if(prefix)el.dataset.alertaPrefix='1';}
  }
 }
 function resumo(k,prefix){
   if(!prefix)return dados.get(k)||{qtd:0,mencoes:[]};
   let qtd=0,mencoes=[];for(const [ch,d] of dados)if(ch.startsWith(k)){qtd+=Number(d.qtd)||0;mencoes=mencoes.concat(d.mencoes||[]);}
   return {qtd,mencoes};
 }
 const nomesPV=new Map();
 function nomesPendentes(fonte){
  return [...fonte].filter(([k,x])=>k.startsWith('direto:')&&Number(x.qtd)>0).map(([k])=>nomesPV.get(k)).filter(Boolean);
 }
 function mostrarPV(){
  const el=$('direto')?.querySelector('.conv-resumo small');
  if(!el)return;
  const ns=nomesPendentes(dados);
  el.textContent=ns.length?'Não lidas de '+ns.slice(0,3).join(', ')+(ns.length>3?' e mais '+(ns.length-3):''):'Converse com outros associados';
 }
 function pinta(){
  mostrarPV();
  if(!ativo)return;configFixa();
  $tot.hidden=!total;$tot.textContent=total?cap(total):'';
  for(const el of document.querySelectorAll('[data-alerta]')){
   const d=resumo(el.dataset.alerta,el.dataset.alertaPrefix==='1');
   let badge=el.querySelector('.mrg-badges');
   if(!d.qtd&&!d.mencoes?.length){badge?.remove();continue;}
   if(!badge){badge=markup('span');badge.className='mrg-badges';const seta=el.lastElementChild;
    if(seta?.textContent.trim()==='›')el.insertBefore(badge,seta);else el.append(badge);
   }
   badge.replaceChildren();
   if(d.mencoes?.length){const x=markup('span','@');x.className='mrg-conta-arroba';x.setAttribute('aria-label','Você foi mencionado');badge.append(x);}
   if(d.qtd){const x=markup('span',cap(d.qtd));x.className='mrg-conta-naolida';x.setAttribute('aria-label',d.qtd+' não lidas');badge.append(x);}
  }
  const k=chave(), m=deGrupo()?resumo(k,false).mencoes||[]:[];
  const topo=$('mrgNaoLidasGrupo'), qtd=k?resumo(k,false).qtd:0;
  if(topo){topo.hidden=!qtd;topo.textContent=qtd?cap(qtd):'';topo.setAttribute('aria-label',qtd+' mensagens não lidas nesta conversa');}
  for(const card of $('stream').querySelectorAll('[data-id]'))card.classList.toggle('mrgCitado',m.some(id=>String(id)===card.dataset.id));
  btnM.hidden=!m.length;btnM.textContent='@ '+(m.length?cap(m.length):'')+' menç'+(m.length===1?'ão':'ões');
  voltar.hidden=!salto;saltoBox.hidden=!m.length&&!salto;
 }
 function aviso(n,m,origem){
  if(!n||$('mute').checked||document.visibilityState!=='visible')return;
  const toast=$('toast');toast.textContent=origem&&!m?'Conversa direta · '+origem:m?'Você foi mencionado em um grupo':n===1?'Nova mensagem na Comunidade':n+' novas mensagens na Comunidade';
  toast.hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>{toast.hidden=true;},4000);
 }
 async function atualizar(forcar=false){
  if(!ativo||document.visibilityState!=='visible')return;
  if(carregando){if(forcar)refreshPendente=true;return;}
  if(!forcar&&Date.now()-ultimoPull<10000)return;
  carregarEstado();
 }
 async function carregarEstado(){
  carregando=true;ultimoPull=Date.now();const v=versao, id=who, q=++consulta;
  try{
   const r=await api('resumo');if(v!==versao||id!==who||!ativo||q!==consulta)return;
   const d=new Map((r.conversas||[]).map(x=>[x.chave,x]));
   const pv=[...d].filter(([k,x])=>k.startsWith('direto:')&&Number(x.qtd)>0);
   for(const k of nomesPV.keys())if(!d.has(k))nomesPV.delete(k);
   if(pv.some(([k,x])=>!nomesPV.has(k)||x.qtd!==dados.get(k)?.qtd)){
    try{
     const {data:lista,error}=await chat.rpc('mrg_comunidade_direto',{p_acao:'listar',p:{app_movel:podeEnviar,fotos_conhecidas:[...directFotos.keys()]}});if(error)throw error;
     if(v!==versao||id!==who||!ativo||q!==consulta)return;
     nomesPV.clear();
     for(const c of lista.conversas||[])if(c.estado==='aceito'&&c.nome&&!c.nome.includes('@')&&d.has('direto:'+c.id))nomesPV.set('direto:'+c.id,c.nome);
    }catch{}
    if(v!==versao||id!==who||!ativo||q!==consulta)return;
   }
   const origem=nomesPendentes(pv.filter(([k,x])=>x.qtd>(dados.get(k)?.qtd||0))).slice(0,2).join(', ');
   const novo=Number(r.total)||0, velho=total, mencao=[...d.values()].reduce((n,x)=>n+(x.mencoes?.length||0),0);
   const citado=[...d].some(([k,x])=>x.mencoes?.some(id=>!dados.get(k)?.mencoes?.includes(id)));
   if(pronto&&(novo>velho||citado||origem))aviso(Math.max(1,novo-velho),citado,origem);
   dados=d;total=novo;conta=mencao;pronto=true;pinta();if(novo!==velho)window.mrgPushAtualizar?.();
  }catch{}finally{carregando=false;if(refreshPendente){refreshPendente=false;atualizar(true);}}
 }
 function visto(k,id){
  if(!ativo||!k||!Number.isSafeInteger(Number(id))||Number(id)<1||document.visibilityState!=='visible')return;
  const n=Number(id), anterior=marcaVistos.get(k)||0;if(n<=anterior)return;marcaVistos.set(k,n);
  const v=versao, uid=who;
  api('visto',{conversa:k,ultimo:n}).then(()=>{
   if(v!==versao||uid!==who||!ativo)return;
   // O servidor confirma a contagem após a leitura; não zera mensagens que chegaram durante a confirmação.
   window.mrgPushAtualizar?.();ultimoPull=0;atualizar(true);
  }).catch(()=>{if(v===versao&&marcaVistos.get(k)===n)marcaVistos.delete(k);});
 }
 function limparMencoes(){
  menuSeq++;clearTimeout(menuTimer);escolhidos.clear();todos=false;contexto='';salto=false;
  painel.replaceChildren();painel.hidden=true;saltoBox.hidden=true;btnM.hidden=true;voltar.hidden=true;
 }
 function fecharMenu(){menuSeq++;clearTimeout(menuTimer);painel.replaceChildren();painel.hidden=true;}
 function token(){
  const end=fala.selectionStart??fala.value.length, inicio=fala.value.slice(0,end);
  const m=/(?:^|\s)@([^\s]{0,100})$/.exec(inicio);
  return m?{busca:m[1],start:end-m[1].length-1,end}:null;
 }
 function contem(texto,nome){
  const alvo='@'+nome;
  for(let i=texto.indexOf(alvo);i!==-1;i=texto.indexOf(alvo,i+1)){
   if((i===0||/\s/.test(texto[i-1]))&&(!texto[i+alvo.length]||/[\s.,!?;:]/.test(texto[i+alvo.length])))return true;
  }return false;
 }
 function escolhe(pessoa,marker,seq){
  if(seq!==menuSeq||!deGrupo()||!podeEnviar)return;
  const t=token();
  if(!t||t.start!==marker.start||t.end!==marker.end||t.busca!==marker.busca)return;
  const nome=pessoa.nome, texto='@'+nome+' ';
  fala.setRangeText(texto,t.start,t.end,'end');contexto=chave();
  if(pessoa.todos)todos=true;else escolhidos.set(pessoa.id,nome);
  fecharMenu();fala.dispatchEvent(new Event('input',{bubbles:true}));fala.focus();
 }
 fala.addEventListener('input',()=>{
  for(const [id,nome] of escolhidos)if(!contem(fala.value,nome))escolhidos.delete(id);
  if(todos&&!fala.value.toLowerCase().includes('@todos'))todos=false;
  fecharMenu();
  if(!deGrupo()||!podeEnviar||!ativo)return;
  const t=token();if(!t)return;
  const seq=menuSeq,k=chave(),v=version;
  menuTimer=setTimeout(async()=>{
   try{
    const r=await api('buscar',{...scopeData(),busca:t.busca});
    if(seq!==menuSeq||k!==chave()||v!==version||!ativo)return;
    painel.replaceChildren();
    const lista=[...(r.todos&&('todos'.includes(t.busca.toLowerCase())||'all'.includes(t.busca.toLowerCase()))?[{nome:'todos',todos:true}]:[]),...(r.pessoas||[])];
    for(const x of lista){
     const b=markup('button',x.todos?'@todos · todos os integrantes':'@'+x.nome);b.type='button';b.setAttribute('role','option');b.onpointerdown=e=>e.preventDefault();b.onclick=()=>escolhe(x,t,seq);painel.append(b);
    }
    painel.hidden=lista.length===0;
   }catch{if(seq===menuSeq)painel.hidden=true;}
  },180);
 });
 btnM.onclick=async()=>{
  const k=chave(),v=version,d=resumo(k,false), id=d.mencoes?.at(-1);if(!id)return;
  btnM.disabled=true;
  try{
   if(!await window.mrgIrMencao?.(id)){say('A mensagem não está mais disponível.');return;}
   if(k!==chave()||v!==version)return;
   salto=true;
   await api('mencao_vista',{conversa:k,id});
   if(k!==chave()||v!==version)return;
   dados.set(k,{...d,mencoes:d.mencoes.filter(x=>x!==id)});pinta();atualizar(true);
  }catch{say('Não foi possível abrir a menção.');}finally{btnM.disabled=false;}
 };
 voltar.onclick=()=>{salto=false;window.mrgUltimasMencao?.();pinta();};
 window.mrgMencoesPayload=p=>{
  if(!deGrupo(p)||contexto!==chave(p))return null;
  const txt=String(p.texto||''), xs=[...escolhidos].filter(([id,nome])=>contem(txt,nome)).map(([id])=>id);
  const all=todos&&/(?:^|\s)@todos(?=$|[\s.,!?;:])/i.test(txt);return xs.length||all?{mencoes:all?[]:xs,mencao_todos:all}:null;
 };
 window.mrgAlertasVisto=(p,id)=>visto(chave(p),id);
 window.mrgAlertasVistoDireto=(id,n)=>visto('direto:'+id,n);
 window.mrgAlertasTotal=()=>pronto?total:null;
 window.mrgAlertasPintar=pinta;
 window.mrgMencoesReset=limparMencoes;

 window.mrgAlertasLogout=()=>{versao++;dados.clear();nomesPV.clear();mostrarPV();clearTimeout(toastTimer);$('toast').hidden=true;marcaVistos.clear();total=0;conta=0;pronto=false;ultimoPull=0;refreshPendente=false;limparMencoes();$tot.hidden=true;const topo=$('mrgNaoLidasGrupo');if(topo)topo.hidden=true;for(const x of document.querySelectorAll('.mrg-badges'))x.remove();};
 const cont=$('com');new MutationObserver(()=>{if(cont.hidden)window.mrgAlertasLogout();else atualizar(true);}).observe(cont,{attributes:true,attributeFilter:['hidden']});
 document.addEventListener('visibilitychange',()=>{if(document.visibilityState==='visible')atualizar(true);else fecharMenu();});
 setInterval(()=>atualizar(),10000);
 atualizar(true);
})();

