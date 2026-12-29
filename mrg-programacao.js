(()=>{
const controls=new WeakMap();
window.mrgProgramacao=(db,tab)=>{
 if(!tab)return;
 const old=controls.get(tab);
 if(old){old.stop();controls.delete(tab)}
 if(!db)return;
 const b=document.createElement('button');b.type='button';b.dataset.programacao='';b.hidden=true;b.style.cssText='display:none;align-items:center;justify-content:center;gap:7px;flex-wrap:wrap;padding:9px;min-height:44px;max-width:100%;border:1px solid #517185;border-radius:10px;font:bold 13px system-ui;background:#112133;color:white;cursor:pointer;white-space:normal';
 b.innerHTML='<span>Lista automática</span><strong style="border-radius:12px;padding:4px 8px"></strong>';
 const chip=b.lastElementChild;
 tab.after(b);
 if(tab.id==='partListasBtn')b.style.gridColumn='1/-1';
 let busy=false,stopped=false,timer;
 function stop(){stopped=true;b.remove();clearInterval(timer);window.removeEventListener('focus',refresh)}
 const refresh=()=>{if(!document.hidden&&tab.getClientRects().length)request('estado')};
 async function request(acao){
  if(stopped||busy)return;
  busy=true;b.disabled=true;
  try{
   const {data,error}=await db.rpc('mrg_programacao_controle_v1',{acao});
   if(stopped)return;
   if(error?.code==='42501'){stop();return}
   if(error||typeof data?.ativa!=='boolean')throw Error();
   const active=data.ativa;
   b.hidden=false;b.style.display='inline-flex';
   b.setAttribute('role','switch');b.setAttribute('aria-checked',String(active));
   b.setAttribute('aria-label','Lista automática');
   chip.textContent=active?'Ligada':'Desligada';
   chip.style.background=active?'#066746':'#495765';
   b.title=active?'Pausar novos avisos e listas. Resultados em andamento continuam.':'Ligar novos avisos e listas';
   b.onclick=()=>{if(active||confirm('Ligar a Lista automática no Livre e no PRO? As listas em andamento serão preservadas.'))request(active?'pausar':'ativar')};
  }catch{
   b.removeAttribute('aria-checked');b.removeAttribute('role');chip.textContent='Consultar';b.title='Estado não confirmado. Clique para consultar.';b.onclick=refresh;
  }finally{busy=false;b.disabled=false}
 }
 controls.set(tab,{stop});timer=setInterval(refresh,60000);window.addEventListener('focus',refresh);request('estado');
};
})();
