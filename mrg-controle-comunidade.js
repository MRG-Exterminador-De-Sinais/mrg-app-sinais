(()=>{
'use strict';
const el=id=>document.getElementById(id); let rows=[],busy=false,geracao=0;
const data=x=>x?new Date(x).toLocaleString('pt-BR'):'—';
const recente=x=>x.ultima&&Date.now()-new Date(x.ultima).getTime()<30*864e5;
function texto(tag,t){const n=document.createElement(tag);n.textContent=t;return n;}
function render(){
 const cards=el('mrgUsoResumo');cards.replaceChildren();
 for(const [label,n] of [['Associados liberados',rows.filter(x=>x.liberado).length],['Já acessaram',rows.filter(x=>x.ultima).length],['Abriram pelo ícone',rows.filter(x=>x.instalado).length],['Sem acesso registrado',rows.filter(x=>!x.ultima).length],['Últimos 30 dias',rows.filter(recente).length],['30+ dias sem acesso',rows.filter(x=>x.ultima&&!recente(x)).length],['Notificações ativas',rows.filter(x=>x.notificacoes).length]]){
  const b=document.createElement('div');b.style.cssText='border:1px solid #52675b;border-radius:8px;padding:8px;min-width:0;overflow-wrap:anywhere';const v=texto('strong',String(n));v.style.cssText='display:block;color:#6ce6a0;font-size:24px';b.append(v,texto('small',label));cards.append(b);
 }
 const filtro=el('mrgUsoFiltro').value,q=el('mrgUsoBusca').value.trim().toLocaleLowerCase('pt-BR');
 const lst=el('mrgUsoUsuarios');lst.replaceChildren();
 const list=rows.filter(x=>[x.nome,x.email,x.apelido].some(v=>String(v||'').toLocaleLowerCase('pt-BR').includes(q))).filter(x=>filtro==='todos'||filtro==='abriu'&&x.ultima||filtro==='instalado'&&x.instalado||filtro==='nenhum'&&!x.ultima||filtro==='recentes'&&recente(x)||filtro==='afastados'&&x.ultima&&!recente(x)||filtro==='bloqueado'&&!x.liberado);
 for(const x of list){
  const box=document.createElement('article');box.style.cssText='border:1px solid #464d4a;border-radius:10px;padding:10px;margin:8px 0;overflow-wrap:anywhere';
  const title=texto('strong',x.nome||'Associado');title.style.display='block';box.append(title,texto('small',x.email||''));
  const status=texto('div',(!x.liberado?'⛔ Bloqueado / inativo':x.instalado?'✅ Abriu pelo ícone instalado':x.ultima?'🟡 Já acessou · instalação não confirmada':'⚪ Sem acesso registrado')+' · '+(x.elite?'ELITE':x.pro?'PRO':'LIVRE'));status.style.marginTop='5px';box.append(status);
  for(const v of ['Última atividade registrada: '+data(x.ultima),'Notificações: '+(x.notificacoes?'ativadas':'não confirmadas')]){const p=texto('div',v);p.className='linha';box.append(p);}
  for(const d of x.dispositivos||[]){const p=texto('div',({IOS:'iPhone/iPad',ANDROID:'Android',PC:'PC',OUTRO:'Outro'})[d.plataforma]+' · '+(d.instalado?'ícone identificado':'navegador')+' · '+data(d.ultimo));p.className='linha';box.append(p);}
  lst.append(box);
 }
 if(!list.length)lst.append(texto('p','Nenhum associado neste filtro.'));
}
window.mrgUsoAdmCarregar=async function(){
 if(busy)return;busy=true;const g=++geracao;
 el('mrgUsoInfo').textContent='Consultando acessos…';el('mrgUsoAtualizar').disabled=true;
 try{const{data,error}=await db.rpc('mrg_comunidade_controle_adm_v1');if(error)throw error;if(g!==geracao)return;rows=Array.isArray(data)?data:[];render();el('mrgUsoInfo').textContent='Atualizado: '+new Date().toLocaleString('pt-BR');}
 catch(e){rows=[];el('mrgUsoUsuarios').replaceChildren();el('mrgUsoResumo').replaceChildren();el('mrgUsoInfo').textContent='Não foi possível consultar os acessos.';}
 finally{busy=false;el('mrgUsoAtualizar').disabled=false;}
};
el('mrgUsoAtualizar').onclick=window.mrgUsoAdmCarregar;
el('mrgUsoBusca').oninput=el('mrgUsoFiltro').onchange=render;
db.auth.onAuthStateChange(event=>{if(event==='SIGNED_OUT'){geracao++;rows=[];render();el('mrgUsoInfo').textContent='';}});
})();
