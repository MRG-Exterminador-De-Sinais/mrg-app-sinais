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
 if(!id)document.querySelectorAll('[data-obs-purple]').forEach(x=>x.removeAttribute('data-obs-purple'));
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
function purpleNext(rows,current,now,seen){
 const last=rows?.at(-1),hour=Math.floor(now/3600000);
 if(!last||last.round!==current||now-last.ms>=90000||last.ms>now+30000||Math.floor(last.ms/3600000)!==hour)return false;
 let start=rows.length-1;
 while(start>0&&Math.floor(rows[start-1].ms/3600000)===hour)start--;
 const pink=[];
 const targets=new Set();
 let distance=0;
 for(let i=start;i<rows.length;i++){
  const v=rows[i];
  if(!Number.isFinite(v.mult)||v.mult<1||!Number.isSafeInteger(v.round)||!Number.isFinite(v.ms)||(i>start&&(v.round!==rows[i-1].round+1||v.ms<rows[i-1].ms)))return false;
  if(v.mult<10)continue;
  if(distance){
   targets.add(v.round+distance);
   distance=0;pink.length=0;
  }else{
   if(pink.length===2){
    for(let d=1;d<=20&&pink[1]+d<i;d++){
     if(pink.every(j=>rows[j+d].mult>=2&&rows[j+d].mult<10)){
      distance=d;targets.add(v.round+d);break;
     }
    }
   }
   if(!distance){pink.push(i);if(pink.length>2)pink.shift()}
  }
  if(targets.size===3)break;
 }
 if(!seen)return targets.has(current+1);
 if(seen.hour!==hour){seen.hour=hour;seen.ids=new Set()}
 for(const t of targets)if(t<=current+1&&seen.ids.size<3)seen.ids.add(t);
 return targets.has(current+1)&&seen.ids.has(current+1);
}
const purpleHistory={};
function fit(){
 frame=0;
 const r=Number(round),now=Date.now();
 const purple=allowed()&&!!source&&r>=source.round&&r-source.round<=4&&now-Date.parse(source.stamp)<90000&&mrgP3PadroesFresco()&&purpleNext(MRG_ESPELHO_REGISTROS,r,now,purpleHistory);
 for(const el of document.querySelectorAll('#p3AnalistaUltima,#p3UltimaMobile,[data-source="p3UltimaMobile"],[data-source="p3AnalistaUltima"]')){
 el.parentElement?.toggleAttribute('data-obs-purple',purple);
 const w=el.parentElement?.clientWidth;if(!w)continue;
 el.classList.add('mrg-inline-round');el.dataset.number=round;
 const box=el.parentElement;
 const key=[w,round,el.textContent,window.innerWidth,box.parentElement?.dataset?.count].join('|');
 if(el.dataset.fitKey===key)continue;
 el.dataset.fitKey=key;
 box.toggleAttribute('data-round-stack',false);
 el.style.removeProperty('font-size');
 const max=el.clientWidth||w;
 if(!round||el.scrollWidth<=max)continue;
 const oldHeight=box.clientHeight;
 box.toggleAttribute('data-round-stack',true);
 let px=parseFloat(getComputedStyle(el).fontSize);
 // Fit both unbroken values without growing the native panel.
 while(px>5&&(el.scrollWidth>(el.clientWidth||w)||
   (oldHeight&&box.scrollHeight>oldHeight+1))){
   px-=0.5;
   el.style.setProperty('font-size',px+'px','important');
 }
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
style.textContent+='#mrgPagina3 .mrg-norte-grid .mrg-norte-cell[data-obs-purple],html.mrg-a5-p3 #mrgA5Panel .a5-metrics .a5-metric[data-obs-purple],[data-obs-purple][data-obs-purple]{background:#612596!important;box-shadow:inset 0 0 0 1px #cf9bff!important}[data-obs-purple] :is(b,span,small){color:white!important}';
style.textContent+=`
:is(#mrgA5Panel,#mrgPagina3) b.mrg-inline-round[data-number][data-fit-key]:is(#p3AnalistaUltima,#p3UltimaMobile,[data-source]){
 display:block!important;white-space:nowrap!important;overflow-wrap:normal!important;word-break:normal!important;min-width:0!important;box-sizing:border-box
}
.mrg-inline-round[data-number]::after{
 display:inline-block;white-space:nowrap!important;overflow-wrap:normal!important;word-break:normal!important
}
:is(#mrgA5Panel,#mrgPagina3) [data-round-stack]:is(.a5-metric,.mrg-norte-cell)>:is(span,small){display:none!important}
[data-round-stack]>.mrg-inline-round[data-number]::after{display:block!important;margin:0!important;font-size:1em}
`;
document.head.append(style);
window.MRGObs={grant,reflect,setRound(s){round=String(s?.numero_rodada??s?.round_id??s?.roundId??s?.round??s?.rodada??s?.game_id??s?.gameId??'').trim().match(/^(?:1WIN_)?([0-9]+)$/i)?.[1]||'';if(!frame)frame=requestAnimationFrame(fit)}};
})();