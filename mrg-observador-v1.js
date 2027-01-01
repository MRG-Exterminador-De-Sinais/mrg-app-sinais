(()=>{
'use strict';
function pick(list,mode,r){
 return list.filter(x=>x.target!=null&&r>=x.target-8&&r<=x.target+x.radius&&(mode==='auto'?x.eligible:mode===String(x.level))).sort((a,b)=>a.target-b.target||a.level-b.level)[0]
}
const $=id=>document.getElementById(id);
let owner='',mode='auto',expires=0,source,items=[],key='',dialog,round='',frame=0;
const allowed=()=>!!owner&&Date.now()<expires&&mrgLogado&&MRG_PAGINA_ATUAL===3&&MRG_PADROES_ATIVO;
function grant(data,boom){
 const id=data?.owner||'';
 source=data?.dados;
 items=(source?.items||[]).map(x=>({...x,radius:5,pct:x.n>=2?Math.round(100*x.k/x.n):null,eligible:x.n>=2&&(x.pair===true||x.n===2&&x.k===2||x.n>=3&&(x.k/x.n>=.6||x.k/x.n===.5&&x.up))}));
 expires=id?Date.now()+30000:0;
 if(owner===id)return;
 owner=id;dialog?.close();
 key='mrg.observador.v1.'+(boom?'boom':'win')+'.'+owner;
 mode='auto';try{mode=localStorage.getItem(key)||'auto'}catch{}
}
function label(x){return x.n<2?'Amostra '+x.n+'/2':x.pct+'% '+(x.up?'↑':'↓')+' '+x.k+'/'+x.n}
function paint(){
 if(!allowed()){dialog?.close();return}
 const r=Number(round),age=Date.now()-Date.parse(source?.stamp);
 const live=!!source&&r>=source.round&&r-source.round<=4&&age<90000&&age>=-30000&&mrgP3PadroesFresco();
 if(dialog?.open)menu(live);
 return live?pick(items,mode,r):null;
}
function menu(live){
 const root=dialog.querySelector('.mrg-padroes-grade');
 const entries=[['auto','Automático'],['rosa','Possível Rosa'],...items.slice().sort((a,b)=>(b.pct??-1)-(a.pct??-1)||a.level-b.level).map(x=>[String(x.level),x.level+'x',x])];
 const sig=JSON.stringify([mode,live,items.map(x=>[x.n,x.k,x.up,x.target>=Number(round)-5?x.target:null])]);
 if(root.dataset.sig===sig)return;
 const focused=document.activeElement?.dataset.choice;
 root.dataset.sig=sig;root.replaceChildren();
 for(const [id,title,x] of entries){
 const b=document.createElement('button');b.type='button';b.dataset.choice=id;
 b.className='mrg-padroes-item'+(mode===id?' selecionado':'');b.setAttribute('aria-pressed',String(mode===id));
 for(const [tag,value] of [['b',title],['span',!x?id==='auto'?'Por rodada':'Original':live&&x.target&&x.target+5>=Number(round)?'#'+x.target:'Observando'],['strong',x?label(x):mode===id?'✓':'']]){
 const t=document.createElement(tag);t.textContent=value;if(tag==='strong')t.style.color=x?.n>=2?(x.up?'#71ec7c':'#ff7777'):'#cbd5e1';b.append(t)
 }
 b.onclick=()=>{if(!allowed())return;mode=id;try{localStorage.setItem(key,id)}catch{}dialog.close();mrgP3EspelhoExibir()};
 root.append(b);if(focused===id)b.focus({preventScroll:true});
 }
}
function open(){
 if(!allowed())return;
 if(!dialog){
 dialog=document.createElement('dialog');dialog.className='mrg-obs-dialog';
 dialog.innerHTML='<div class="mrg-padroes-topo"><b>PADRÕES POR RODADA</b><button type="button">FECHAR</button></div><div class="mrg-padroes-grade"></div><small class="mrg-padroes-legenda">Tempo e rodadas · Até 5 avaliações por patamar. ↑ ou ↓ indica o último resultado. Automático com dois acertos seguidos, 60% ou 50% com último acerto a partir de três avaliações. Janela de ±5 rodadas.</small>';
 dialog.setAttribute('aria-label','Padrões por rodada');dialog.querySelector('button').onclick=()=>dialog.close();
 (document.fullscreenElement||document.body).append(dialog);
 }
 dialog.showModal();paint();
}
function fit(){
 frame=0;
 for(const el of document.querySelectorAll('#p3AnalistaUltima,#p3UltimaMobile,[data-source="p3UltimaMobile"],[data-source="p3AnalistaUltima"]')){
 const w=el.parentElement?.clientWidth;if(!w)continue;
 el.classList.add('mrg-inline-round');el.dataset.number=round;
 if(el.dataset.fitKey===w+'|'+round+'|'+el.textContent)continue;el.dataset.fitKey=w+'|'+round+'|'+el.textContent;el.style.removeProperty('font-size');
 const max=el.clientWidth||w;
 for(let px=parseFloat(getComputedStyle(el).fontSize);px>7&&el.scrollWidth>max+1;)el.style.setProperty('font-size',(--px)+'px','important');
 }
}
function reflect(){
 const ok=allowed(),x=paint();
 for(const el of document.querySelectorAll('#p3AnalistaEspelho,[data-source="p3AnalistaEspelho"]')){
 const box=el.parentElement,head=box.firstElementChild;
 if(!box.dataset.obsTitle)box.dataset.obsTitle=head.textContent;
 const title=x?'Possível padrão':box.dataset.obsTitle;
 if(head.textContent!==title)head.textContent=title;
 if(ok){box.dataset.obsButton='1';box.tabIndex=0;box.setAttribute('role','button');box.setAttribute('aria-haspopup','dialog')}
 else if(box.dataset.obsButton){delete box.dataset.obsButton;box.removeAttribute('tabindex');box.removeAttribute('role');box.removeAttribute('aria-haspopup')}
 }
 if(!frame)frame=requestAnimationFrame(fit);
 return x?{v:x.level+'x · '+x.target,note:label(x),color:x.n<2?'#cbd5e1':x.up?'#71ec7c':'#ff7777'}:null
}
for(const type of ['click','keydown'])window.addEventListener(type,e=>{
 if(type==='keydown'&&!['Enter',' '].includes(e.key))return;
 if(!e.target.closest?.('[data-obs-button]')||!allowed())return;
 e.preventDefault();e.stopImmediatePropagation();open();
},true);
window.addEventListener("resize",()=>{if(!frame)frame=requestAnimationFrame(fit)});
const style=document.createElement('style');
style.textContent='.mrg-obs-dialog{background:#101017;color:#fff;border:1px solid #6c5288;border-radius:12px;padding:12px;width:min(92vw,410px);max-height:80dvh;overflow:auto}.mrg-obs-dialog::backdrop{background:#000a}[data-obs-button]{cursor:pointer}.mrg-inline-round{display:block!important;width:100%!important;white-space:nowrap!important;font-variant-numeric:tabular-nums}.mrg-inline-round:not([data-number=""])::after{content:attr(data-number);color:#fff!important;margin-left:.38em;font-size:.93em;letter-spacing:0}';
document.head.append(style);
window.MRGObs={grant,reflect,setRound(s){round=String(s?.numero_rodada??s?.round_id??s?.roundId??s?.round??s?.rodada??s?.game_id??s?.gameId??'').trim().match(/^(?:1WIN_)?([0-9]+)$/i)?.[1]||'';if(!frame)frame=requestAnimationFrame(fit)}};
})();