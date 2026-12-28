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
let contrato=null,sessaoFree=null,filter='TODAS',historyLimit=50,busy=false,rerun=false,rev=0,active=false,heartbeat=0,expireTimer=null;
let canalRodada=null,rodadaEvento=null,tempoRodada=-Infinity,hipFechada=false,radarEm=0,radarBusy=false;
const alert=window.MRG_P5_ALERTA.create({isActive:()=>active,toast:()=>el('p5AlertaToast')});
function alertUI(){const b=el('p5AlertaToggle');b.hidden=!active;alert.paint(b)}
el('p5AlertaToggle').onclick=()=>void alert.toggle(el('p5AlertaToggle'));
function bloquear(msg){
 pararRodada();active=false;alertUI();alert.reset();rev++;el('p5Conteudo').hidden=true;el('p2HistoricoGrid').replaceChildren();el('p5Norte').replaceChildren();el('p5LeituraEsquerda')?.replaceChildren();el('p5LeituraDireita')?.replaceChildren();
 el('p5StatusPanel').hidden=false;el('p5Radar15').replaceChildren();el('p5ProResumo').replaceChildren();radarEm=0;set('p5Status',msg);set('p2StatusAcesso','ACESSO INDISPONÍVEL');
 for(const i of ['p5P2','p5P3','p5P4'])el(i).hidden=true;
}
const rpc=async(n,args={})=>{const {data,error}=await db.rpc(n,args);if(error)throw error;return data};
function pararRodada(){canalRodada?.parar();rodadaEvento=null;tempoRodada=-Infinity}
function assinarRodada(){
 if(!window.MRG_RODADA_REALTIME||!active||document.hidden)return;
 if(!canalRodada)canalRodada=window.MRG_RODADA_REALTIME.criar({db,fonte:'BOOM',permitido:()=>active,aoReceber:r=>{const t=Date.parse(r.data_hora);if(!Number.isFinite(t)||t<tempoRodada)return;tempoRodada=t;rodadaEvento=r;window.MRG_P5_RENDER.atualizarCamposRodada(el('p5Conteudo'),r.multiplicador)},aoEstado:on=>{if(!on)rodadaEvento=null}});
 canalRodada.iniciar();
}
function render(d){
 if(filter==='TODAS'){const t=Date.parse(d?.historico?.[0]?.data_hora);if(Number.isFinite(t))tempoRodada=Math.max(tempoRodada,t)}
 d=window.MRG_P5_RENDER.sincronizarRodada(d,filter,rodadaEvento);
 window.MRG_P5_RENDER?.render([el("p5LeituraEsquerda"),el("p5LeituraDireita")],d.leitura,d.norte);
 renderResumo(d.pro_fechados);configHip();pintar(d.leitura?.tipo_publicado);alertUI();alert.check(d.leitura);
 window.MRG_P5_RENDER?.renderHistorico(el('p2HistoricoGrid'),d.historico);
 set('p5Meta',(d.historico||[]).length+' velas');
 el('p5StatusPanel').hidden=true;el('p5Mais').disabled=historyLimit>=1000||(d.historico||[]).length<historyLimit;
}
function renderResumo(dados){
 const host=el('p5ProResumo');const rendered=window.MRG_P5_RENDER.renderPro(dados);const summary=rendered.querySelector('.b5-info');
 const rows=summary?[...summary.children].filter(n=>n.tagName!=='H3'):[];
 host.replaceChildren(...rows);
}
function configHip(){
 const panel=el('p5Conteudo').querySelector('.p2-hipoteses-curto-prazo'),title=panel?.querySelector('.p2-panel-title');if(!title)return;
 panel.classList.add('p5-hyp-collapsible');panel.classList.toggle('p5-hyp-collapsed',hipFechada);title.setAttribute('role','button');title.tabIndex=0;title.setAttribute('aria-expanded',String(!hipFechada));
 const click=()=>{hipFechada=!hipFechada;panel.classList.toggle('p5-hyp-collapsed',hipFechada);title.setAttribute('aria-expanded',String(!hipFechada))};title.onclick=click;title.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();click()}};
}
function pintar(tipo){
 const t=String(tipo||'').toUpperCase();
 const [hex,rgb]=t.includes('ROSA')?['#ff4ba7','255,75,167']:t.includes('ROXO')||t.includes('ROXA')||t.includes('SURF')?['#ad69ff','173,105,255']:t.includes('AZUL')||t.includes('VALA')?['#36c3f8','54,195,248']:['#28e59b','40,229,155'];
 document.documentElement.style.setProperty('--p2pred',hex);document.documentElement.style.setProperty('--p2pred-rgb',rgb);
}
async function carregarRadar(){
 if(!active||document.hidden||radarBusy||Date.now()-radarEm<60000||!window.MRGProjecoes15)return;
 radarBusy=true;radarEm=Date.now();const host=el('p5Radar15');const old=contrato;
 try{const d=contrato?.pagina_4===true?await window.MRGProjecoes15.ler(db):null;if(active&&!document.hidden&&contrato===old)window.MRGProjecoes15.render(host,d||{permitido:false},{compact:true,allowList:false})}
 catch{if(active&&!document.hidden)window.MRGProjecoes15.render(host,null,{erro:true})}finally{radarBusy=false}
}
async function encerrar(){
 pararRodada();const id=sessaoFree;sessaoFree=null;heartbeat=0;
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
  const args={p_filtro:filter,p_limite:historyLimit,p_sessao:sessaoFree,p_token:token};
  let dataHist;
  try{dataHist=await rpc('mrg_p5_painel_rt_v1',args)}catch(e){if(e?.code!=='PGRST202'&&e?.code!=='42883')throw e;dataHist=await rpc('mrg_p5_painel_v2',args)}
  if(r!==rev||document.hidden)return;
  active=true;el('p5Conteudo').hidden=false;el('p5P2').hidden=false;el('p5P3').hidden=contrato.pagina_3!==true;el('p5P4').hidden=contrato.pagina_4!==true;
  set('p2StatusAcesso',String(contrato.nivel_acesso||(contrato.regime_free?'FREE':'LIBERADO')).replaceAll('_',' '));
  render(dataHist);void carregarRadar();if(dataHist.realtime_habilitado===true)assinarRodada();else pararRodada();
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
 b.onclick=()=>{if(!active)return;filter=b.dataset.filtro;historyLimit=filter==='TODAS'?50:100;for(const x of el('p5Filtros').querySelectorAll('button'))x.classList.toggle('ativo',x===b);rev++;if(busy)rerun=true;else void carregar()};
}
el('p5Mais').onclick=()=>{if(!active)return;historyLimit=Math.min(1000,historyLimit+(filter==='TODAS'?50:100));rev++;if(busy)rerun=true;else void carregar()};
el('p5Inicio').onclick=()=>{if(!active)return;const b=el('p5Filtros').querySelector('[data-filtro="TODAS"]');b.click()};
document.addEventListener('visibilitychange',()=>{if(document.hidden){alert.reset();rev++;void encerrar()}else if(busy)rerun=true;else void carregar()});
window.addEventListener('pagehide',()=>{rev++;clearTimeout(expireTimer);void encerrar()});
db.auth.onAuthStateChange(ev=>{if(ev==='SIGNED_OUT'){bloquear('Sessão encerrada. Retorne à P1.');void encerrar()}});
setInterval(carregar,30000);void carregar();
})();
