(()=>{
'use strict';
const $=id=>document.getElementById(id);
const sec=$('secaoAuditoria'),badge=$('mrgAuditoriaQtd'),lista=$('mrgAuditoriaLista'),det=$('mrgAuditoriaDetalhe'),info=$('mrgAuditoriaInfo');
if(!sec||!badge||!lista||!det||!info)return;
let rows=[],selecionado=null,carregando=false,seq=0,summaryBusy=false;
const el=(tag,text='',className='')=>{const x=document.createElement(tag);x.textContent=text;if(className)x.className=className;return x};
const active=()=>!$('adminBox')?.classList.contains('escondido');
const visible=()=>active()&&!sec.classList.contains('escondido')&&!document.hidden;
const rpc=async(acao,perfil=null,alerta=null)=>{
 const {data,error}=await db.rpc('admin_mrg_auditoria_uso_v1',{p_acao:acao,p_perfil:perfil,p_alerta:alerta});
 if(error)throw error;
 return data;
};
const date=(v)=>v?new Date(v).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo',dateStyle:'short',timeStyle:'short'}):'—';
const time=(min)=>{
 const m=Math.max(0,Math.round(Number(min)||0));
 return m>=60?Math.floor(m/60)+'h '+(m%60)+'min':m+'min';
};
const labels={
 CONEXAO_24H:'Conexão observada por 24h ou mais',
 TROCAS_INSTALACAO:'Alternâncias de instalação ou navegador',
 REENTRADAS_REGULARES:'Novos logins em intervalos regulares',
 MUITOS_LOGINS:'Muitos novos logins'
};
function badgeSet(n){badge.hidden=!n;badge.textContent=n?String(n):'';badge.style.display=n?'inline-block':'none'}
async function summary(){
 if(summaryBusy||!active()||document.hidden)return;summaryBusy=true;
 try{const r=await rpc('resumo');if(active())badgeSet(Number(r?.associados_alerta)||0)}catch{badge.hidden=true;badge.style.display='none'}finally{summaryBusy=false}
}
function render(){
 const q=$('mrgAuditoriaBusca').value.trim().toLowerCase(),filter=$('mrgAuditoriaFiltro').value;
 lista.replaceChildren();
 const show=rows.filter(x=>(filter==='todos'||(filter==='pendentes'?x.pendentes>0:x.alertas>0))&&[x.nome,x.email].some(v=>String(v||'').toLowerCase().includes(q)));
 if(!show.length){lista.append(el('p',filter==='pendentes'?'Nenhum associado com alerta pendente.':'Nenhum associado encontrado.','linha'));return}
 for(const x of show){
  const box=el('div','','usuario-card');box.style.cssText='text-align:left;overflow-wrap:anywhere';
  const nome=el('div',x.nome||'Associado','nome');box.append(nome,el('div',x.email||'','linha'));
  const s=el('div',x.pendentes?x.pendentes+' alerta(s) para verificar':x.alertas?'Alertas já revisados':'Sem alertas','linha');s.style.color=x.pendentes?'#ffcf6a':'#a0d4b4';box.append(s,el('div','Instalações identificadas (30 dias): '+Number(x.instalacoes||0)+' · Último registro: '+date(x.ultimo),'linha'));
  const b=el('button','VER UTILIZAÇÃO','pequeno hist');b.type='button';b.onclick=()=>detail(x.id,x.nome);box.append(b);lista.append(box);
 }
}
async function load(){
 if(carregando||!active())return;carregando=true;info.textContent='Consultando auditoria…';
 try{const r=await rpc('listar');rows=Array.isArray(r)?r:[];badgeSet(rows.filter(x=>x.pendentes>0).length);info.textContent=rows.filter(x=>x.pendentes>0).length+' associado(s) com alertas pendentes. Nenhuma restrição de acesso é aplicada.';render()}
 catch{info.textContent='Auditoria indisponível. Tente atualizar novamente.';rows=[];lista.replaceChildren()}
 finally{carregando=false}
}
const textValue=a=> a.tipo==='REENTRADAS_REGULARES'?'Intervalo médio: '+time(Number(a.valor)/60):a.tipo==='CONEXAO_24H'?'24h de comunicação regular observada':Number(a.valor)+' ocorrências em 24h';
async function detail(id,nome,scroll=true){
 if(!active()||!id)return;
 selecionado={id,nome};const t=++seq;
 det.hidden=false;det.replaceChildren(el('p','Consultando utilização…'));
 if(scroll)det.scrollIntoView({block:'start',behavior:'smooth'});
 try{
  const v=await rpc('detalhe',id);if(t!==seq||!active())return;
  det.replaceChildren();
  const h=el('h3',nome||'Utilização');h.style.margin='8px 0';const fechar=el('button','VOLTAR À LISTA','pequeno hist');fechar.type='button';fechar.onclick=()=>{seq++;selecionado=null;det.hidden=true;det.replaceChildren();lista.scrollIntoView({block:'start'})};
  det.append(h,fechar,el('p','Último ping do MRG: '+date(v.ultimo_atual),'linha'),el('p','Tempo de conexão observado nas últimas 24h: '+time(v.minutos24h),'linha'),el('p','Instalações identificadas nos últimos 30 dias: '+Number(v.instalacoes||0)+' · Novos logins em 24h: '+Number(v.logins24h||0)+' · Alternâncias: '+Number(v.trocas24h||0),'linha'));
  det.append(el('small','Conexão observada não é tempo de atenção na tela; instalações podem ser navegadores diferentes no mesmo aparelho. Alertas não comprovam cópia ou compartilhamento.','linha'));
  det.append(el('h4','ALERTAS · ÚLTIMOS 30 DIAS'));
  if(!v.alertas?.length)det.append(el('p','Sem alertas registrados.','linha'));
  for(const a of v.alertas||[]){
   const box=el('div','','usuario-card');box.style.cssText='text-align:left;border-color:'+(a.revisado?'#3a6556':'#ba953f');
   box.append(el('b',labels[a.tipo]||'Alerta de utilização'),el('p',textValue(a)+' · '+date(a.gerado),'linha'));
   if(a.revisado)box.append(el('small','Revisado: '+date(a.revisado)));
   else{
    const b=el('button','MARCAR COMO REVISADO','pequeno hist');b.type='button';b.onclick=async()=>{b.disabled=true;try{const r=await rpc('revisar',null,a.id);if(!r?.ok)throw Error();await load();await detail(id,nome,false)}catch{b.disabled=false;info.textContent='Não foi possível marcar este alerta. Tente novamente.'}};box.append(b);
   }
   det.append(box)
  }
  det.append(el('h4','PERÍODOS RECENTES · ATÉ 100'));
  if(!v.periodos?.length)det.append(el('p','Ainda não há períodos observados. A auditoria registra a partir da publicação.','linha'));
  for(const p of v.periodos||[]){
   const box=el('div','','usuario-card');box.style.textAlign='left';
   const estado=p.encerrado?(p.motivo==='SAIDA'?'Saída registrada':p.motivo==='NOVA_SESSAO'?'Sessão substituída':'Comunicação interrompida'):'Última comunicação observada';
   box.append(el('b',p.plataforma+' · '+time(p.minutos)),el('p','Início: '+date(p.inicio)+' · '+estado+': '+date(p.ultimo),'linha'),el('small',p.identificada?'Instalação identificada':'Instalação não identificada'));
   det.append(box)
  }
 }catch{if(t===seq)det.replaceChildren(el('p','Falha ao carregar utilização. Atualize e tente novamente.','linha'))}
}
window.mrgAuditoriaUsoAbrir=()=>{det.hidden=true;seq++;selecionado=null;load()};
window.mrgAuditoriaUsoAssociado=(id,nome)=>{
 nome=nome||(window.USUARIOS_CACHE||[]).find(u=>u.id===id)?.nome;mostrarSecaoAdm('auditoria');$('mrgAuditoriaFiltro').value='todos';$('mrgAuditoriaBusca').value='';render();detail(id,nome);
};
window.mrgAuditoriaUsoResumo=summary;
$('mrgAuditoriaBusca').addEventListener('input',render);
$('mrgAuditoriaFiltro').addEventListener('change',render);
$('mrgAuditoriaAtualizar').onclick=async()=>{await load();if(selecionado)await detail(selecionado.id,selecionado.nome,false)};
document.addEventListener('visibilitychange',()=>{if(!document.hidden&&active())summary()});
setInterval(()=>{if(active()&&!document.hidden)summary()},300000);
if(active())summary();
})();
