'use strict';
(() => {
const db=supabase.createClient('https://bflptqejltvwfjhixwpj.supabase.co','sb_publishable_b2JbHd6f4drsWQIFgKEyRQ_QEDi4ODO');
const el=id=>document.getElementById(id), set=(id,text)=>{el(id).textContent=text};
// Preserve the original P2 online/split convention on all outgoing routes.
const modoSplit=new URLSearchParams(location.search).get('modo')==='split';
if(modoSplit){
 document.documentElement.classList.add('modo-split');
 for(const a of document.querySelectorAll('.p5-nav a[href]')){
  const u=new URL(a.getAttribute('href'),location.origin);u.searchParams.set('modo','split');
  a.setAttribute('href',u.pathname+u.search);
 }
}
const key='mrg_session_token_unica';
let contrato=null,sessaoFree=null,filter='TODAS',busy=false,rerun=false,rev=0,active=false,heartbeat=0,expireTimer=null;
function bloquear(msg){
 active=false;rev++;el('p5Conteudo').hidden=true;el('p2HistoricoGrid').replaceChildren();el('p5Norte').replaceChildren();el('p5LeituraEsquerda')?.replaceChildren();el('p5LeituraDireita')?.replaceChildren();
 set('p5Status',msg);set('p2StatusAcesso','ACESSO INDISPONÍVEL');
 for(const i of ['p5P2','p5P3','p5P4'])el(i).hidden=true;
}
const rpc=async(n,args={})=>{const {data,error}=await db.rpc(n,args);if(error)throw error;return data};
function render(d){
 window.MRG_P5_RENDER?.render([el("p5LeituraEsquerda"),el("p5LeituraDireita")],d.leitura);
 const frag=document.createDocumentFragment();
 for(const v of d.historico||[]){
  const n=Number(v.multiplicador);if(!Number.isFinite(n))continue;
  const c=String(v.cor||'').toUpperCase();
  const card=document.createElement('div'),mult=document.createElement('div'),hora=document.createElement('div');
  card.className='mrg-vela-card '+(c==='ROXO'||c==='ROXA'?'ROXO':c==='ROSA'?'ROSA':c==='AZUL'?'AZUL':n>=10?'ROSA':n>=2?'ROXO':'AZUL');
  mult.className='mrg-vela-mult';hora.className='mrg-vela-hora';mult.textContent=n.toFixed(2)+'x';
  hora.textContent=String(v.hora||new Date(v.data_hora).toLocaleTimeString('pt-BR',{timeZone:'America/Sao_Paulo',hour12:false})).slice(-8);
  card.append(mult,hora);frag.append(card);
 }
 el('p2HistoricoGrid').replaceChildren(frag);set('p5Meta',(d.historico||[]).length+' velas fechadas · fonte Aposta Boom · últimas 24h');
 const norte=Array.isArray(d.norte)?d.norte:[],nodes=norte.map(v=>{
   const span=document.createElement('span');span.dataset.result=v.resultado;span.textContent=v.resultado;return span;
 });
 el('p5Norte').replaceChildren(...nodes);set('p5NorteMeta',norte.length?norte.length+' resultados encerrados disponíveis':'Nenhum resultado encerrado disponível.');
 set('p5Status','Histórico Aposta Boom atualizado.');
}
async function encerrar(){
 const id=sessaoFree;sessaoFree=null;heartbeat=0;
 if(id)try{await rpc('mrg_encerrar_sessao_free',{p_sessao_id:id})}catch{}
}
async function carregar(){
 if(busy||document.hidden)return;busy=true;const r=++rev;
 try{
  const {data,error}=await db.auth.getSession();if(error)throw error;
  const user=data?.session?.user,token=localStorage.getItem(key);
  if(!user||!token){bloquear('Entre pelo aplicativo principal MRG para acessar a P5.');return}
  const {data:reg,error:err}=await db.from('sessoes_ativas').select('session_token,ativo').eq('email',user.email).maybeSingle();
  if(err)throw err;
  if(!reg?.ativo||reg.session_token!==token){bloquear('Sessão encerrada. Retorne à P1.');return}
  const c=await rpc('obter_acesso_mrg');contrato=Array.isArray(c)?c[0]:c;
  if(contrato?.pagina_1!==true||contrato?.pagina_2!==true||contrato?.bloqueado!==false){bloquear('P5 indisponível para este acesso.');return}
  if(document.hidden||r!==rev)return;
  const cortesia=contrato.regime_free===true&&contrato.cortesia_inicial?.concedida===true;
  if(cortesia&&!sessaoFree){
   const host=window.MRG_APP_SHELL,plataforma=String(host?.platform||'').toUpperCase()==='ANDROID'?'ANDROID':host?'PC':'VERCEL';
   const d=await rpc('mrg_iniciar_sessao_free',{p_plataforma:plataforma});
   if(!d?.permitido||!d?.sessao_id){bloquear('Tempo FREE indisponível. Retorne à P1.');return}
   sessaoFree=d.sessao_id;heartbeat=Date.now();
   if(r!==rev||document.hidden){void encerrar();return}
  }
  if(cortesia&&Date.now()-heartbeat>=30000){
   const d=await rpc('mrg_heartbeat_sessao_free',{p_sessao_id:sessaoFree});
   if(!d?.permitido){bloquear('Limite FREE atingido. Retorne à P1.');void encerrar();return}
   heartbeat=Date.now();
  }
  const dataHist=await rpc('mrg_p5_painel_v2',{p_filtro:filter,p_limite:filter==='TODAS'?50:100,p_sessao:sessaoFree,p_token:token});
  if(r!==rev||document.hidden)return;
  active=true;el('p5Conteudo').hidden=false;el('p5P2').hidden=false;el('p5P3').hidden=contrato.pagina_3!==true;el('p5P4').hidden=contrato.pagina_4!==true;
  set('p2StatusAcesso','ACESSO '+(contrato.regime_free?'FREE':'LIBERADO'));
  render(dataHist);
  if(contrato.cortesia_inicial?.ativa===true&&expireTimer===null){
   const ms=Date.parse(contrato.cortesia_inicial.fim_em)-Date.parse(contrato.consultado_em);
   if(Number.isFinite(ms))expireTimer=setTimeout(()=>{bloquear('Cortesia encerrada. Retorne à P1.');void carregar()},Math.max(0,ms)+50);
  }
 }catch(e){
  if(r!==rev||document.hidden)return;
  if(e?.code==='42501')bloquear('Acesso histórico indisponível. Retorne à P1.');
  else {bloquear('Histórico temporariamente indisponível. Tentaremos novamente.');}
 }finally{busy=false;if(rerun&&!document.hidden){rerun=false;setTimeout(carregar,0)}}
}
for(const b of el('p5Filtros').querySelectorAll('button')){
 b.onclick=()=>{if(!active)return;filter=b.dataset.filtro;for(const x of el('p5Filtros').querySelectorAll('button'))x.classList.toggle('ativo',x===b);rev++;if(busy)rerun=true;else void carregar()};
}
document.addEventListener('visibilitychange',()=>{if(document.hidden){rev++;void encerrar()}else if(busy)rerun=true;else void carregar()});
window.addEventListener('pagehide',()=>{rev++;clearTimeout(expireTimer);void encerrar()});
db.auth.onAuthStateChange(ev=>{if(ev==='SIGNED_OUT'){bloquear('Sessão encerrada. Retorne à P1.');void encerrar()}});
setInterval(carregar,30000);void carregar();
})();
