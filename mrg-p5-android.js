/* Compact P5 Android, based on P2 B5 layout. Own data only; retains existing P4 WebView and session. */
(function(){
'use strict';
const el=(tag,cl,t)=>{const n=document.createElement(tag);if(cl)n.className=cl;if(t!=null)n.textContent=String(t);return n};
const btn=(t,fn,cl='')=>{const n=el('button',cl,t);n.type='button';n.onclick=fn;return n};
const txt=x=>x==null||x===''?'—':String(x);
const pct=x=>{if(x==null||x==='')return '—';const n=Number(String(x).replace('%','').replace(',','.'));return Number.isFinite(n)?Math.round(n>=0&&n<=1?n*100:n)+'%':'—'};
const mult=x=>x==null||x===''?'—':String(x).replace(/x$/i,'')+'x';
const hora=x=>String(x||'').match(/\d\d:\d\d:\d\d/)?.[0]||'—';
const cor=t=>/ROSA/i.test(t)?'#ff86c2':/ROX/i.test(t)?'#c4a5ff':/AZUL/i.test(t)?'#40b7ff':'#ddd';
let dados={},op={},mode='',dialog=null,body=null,titulo=null,clock=null,latestTarget=null,defaultCandles=[];
const options=['Predominante','Alternativa','Convicção','Última vela','Exato 30','Família 30'];
let metrics=[0,1,2,3];
try{const a=JSON.parse(localStorage.getItem('mrg.p5.android.compacto.v1')||'null');if(Array.isArray(a)&&a.length&&a.every(i=>Number.isInteger(i)&&i>=0&&i<options.length))metrics=[...new Set(a)].slice(0,4)}catch(_){}
const host=()=>window.MRG_APP_SHELL;
function fit(n){if(n.scrollWidth>n.clientWidth&&n.clientWidth>0){n.style.fontSize='';let px=parseFloat(getComputedStyle(n).fontSize);while(n.scrollWidth>n.clientWidth&&px>5){n.style.fontSize=(px-=.5)+'px'}}}
function canvas(){
 if(dialog)return;
 dialog=el('section','b5-dialog');dialog.id='mrgP5AndroidDialog';dialog.hidden=true;dialog.setAttribute('role','dialog');dialog.setAttribute('aria-modal','true');
 const header=el('header','b5-dhead');titulo=el('b','');header.append(titulo,btn('✕ FECHAR',close));body=el('div','b5-dbody');dialog.append(header,body);document.body.append(dialog);
}
function isOpen(){return !!dialog&&!dialog.hidden}
function close(){if(!isOpen())return;dialog.hidden=true;body.replaceChildren();mode='';try{host()?.setOverlay?.(false)}catch(_){}}
function open(m,t){canvas();mode=m;titulo.textContent=t;dialog.hidden=false;try{host()?.setOverlay?.(true)}catch(_){}detail()}
function read(){return dados?.leitura||{}}
function detail(){
 if(!isOpen())return;const top=body.scrollTop;body.replaceChildren();const l=el('div',''),r=el('div','');window.MRG_P5_RENDER.render([l,r],dados.leitura,dados.norte);
 const move=(n)=>{if(n)body.append(n)};
 if(mode==='hip')move(l.querySelector('.p2-hipoteses-curto-prazo'));
 else if(mode==='map')move(l.querySelector('.p2-mapa-prospectivo'));
 else if(mode==='obs')move(r.lastElementChild);
 else if(mode==='read'){move(r.querySelector('.p2-leitura-publicada'));move(r.querySelector('.p5-norte-card'))}
 else if(mode==='north')move(r.querySelector('.p5-norte-card'));
 else if(mode==='pro'){body.append(el('p','','P4 · APOSTA BOOM PRO'),el('p','','Painel PRO disponível para associados com essa assinatura ativa. A P5 mantém apenas a leitura liberada de acordo com a P2.'));}
 else if(mode==='settings'){
   body.append(el('div','','Escolha até quatro informações do Norte do Analista.'));
   for(const [i,t] of options.entries()){const row=el('label','p5-mobile-option'),cb=el('input','');cb.type='checkbox';cb.checked=metrics.includes(i);cb.disabled=!cb.checked&&metrics.length>=4;cb.onchange=()=>{metrics=cb.checked?[...metrics,i].slice(0,4):metrics.filter(x=>x!==i);if(!metrics.length)metrics=[0];try{localStorage.setItem('mrg.p5.android.compacto.v1',JSON.stringify(metrics))}catch(_){};if(latestTarget)render(latestTarget,dados,op);detail()};row.append(cb,el('span','',t));body.append(row)}
 }
 else if(mode==='history'){
   const tools=el('div','b5-filters');
   for(const [f,label] of [['TODAS','TODAS'],['AZUL','AZUIS'],['ROXO','ROXAS'],['ROSA','ROSAS'],['10-50','10–50'],['50-100','50–100'],['100-200','100–200'],['200+','200+']]){
     const b=btn(label,()=>op.onFilter?.(f));b.classList.toggle('active',op.filter===f);tools.append(b)
   }
   const grid=el('div','p5-history-grid');window.MRG_P5_RENDER.renderHistorico(grid,dados.historico);body.append(tools,el('div','b5-meta',(dados.historico||[]).length+' velas · Aposta Boom'),grid);
 }
 body.scrollTop=top;
}
function candle(v){let n=Number(v.multiplicador),c=String(v.cor||'').toUpperCase();if(!Number.isFinite(n))return null;c=c==='ROXA'?'ROXO':c;if(!['AZUL','ROXO','ROSA'].includes(c))c=n>=10?'ROSA':n>=2?'ROXO':'AZUL';const a=el('div','b5-candle '+c);a.append(el('b','',n.toFixed(2)+'x'),el('small','',String(v.hora||hora(v.data_hora)).slice(-8)));return a}
function render(target,data,optionsArg){
 latestTarget=target;dados=data||{};op=optionsArg||{};
 const s=read();if(op.filter==='TODAS'||!defaultCandles.length)defaultCandles=(dados.historico||[]).slice(0,50);
 target.replaceChildren();const compact=el('section','b5-frame');compact.id='mrgP5AndroidCompact';
 const water=el('div','b5-water');water.setAttribute('aria-hidden','true');
 const art=document.querySelector('#mrgA5Panel .a5-watermark img')?.getAttribute('src')||document.querySelector('#mrgPagina3 .mrg-identidade-arte img')?.getAttribute('src');if(art){const i=el('img','');i.alt='';i.src=art;water.append(i)}compact.append(water);
 const pred=el('div','b5-pred'),ph=el('div','b5-pred-head'),pv=el('div','b5-pred-values');ph.append(el('span','','AO VIVO · LEITURA PUBLICADA'),el('span','','ALTERNATIVA'),el('span','','ÚLTIMA VELA'));
 const pt=el('strong','',txt(s.tipo_publicado)+' · '+pct(s.confianca_publicada)),pa=el('strong','',txt(s.alternativa_publicada)+' · '+pct(s.alternativa_forca)),pg=el('strong','b5-trigger',mult(s.ultima));pt.style.color=cor(s.tipo_publicado);pa.style.color=cor(s.alternativa_publicada);pv.append(pt,pa,pg);pred.append(ph,pv);
 const norte=el('section','b5-norte'),nh=btn('NORTE DO ANALISTA ⚙',()=>open('settings','Norte do Analista'),'b5-nhead'),grid=el('div','b5-metrics');
 const values=[txt(s.tipo_publicado)+' · '+pct(s.confianca_publicada),txt(s.alternativa_publicada)+' · '+pct(s.alternativa_forca),pct(s.conviccao),mult(s.ultima),pct(s.exato_pct),pct(s.familia_pct)];
 grid.style.gridTemplateColumns='repeat('+metrics.length+',minmax(0,1fr))';for(const i of metrics){const card=el('div','b5-metric');card.append(el('small','',options[i]),el('b','',values[i]));grid.append(card)}
 const u=(dados.norte||[]).filter(x=>['ACERTO','PROTECAO','ERRO'].includes(x.resultado)).slice(0,10),a=u.filter(x=>x.resultado==='ACERTO').length,p=u.filter(x=>x.resultado==='PROTECAO').length,e=u.filter(x=>x.resultado==='ERRO').length,n=u.length?Math.round((a+p)*100/u.length):0;
 const bar=el('div','b5-bar'),bp=el('b','',u.length?n+'%':'—'),counts=el('span','b5-counts'),track=el('span','b5-track'),fill=el('i');bp.style.color=n>=70?'#92ff69':'#ffe273';counts.append(el('b','good',a+'A'),el('b','warn',p+'P'),el('b','bad',e+'E'));fill.style.width=n+'%';fill.style.backgroundSize=(n?10000/n:100)+'% 100%';track.append(fill);bar.append(bp,counts,track);bar.onclick=()=>open('north','Norte · Últimos 10');norte.append(nh,grid,bar);
 const shortcuts=el('div','b5-row');shortcuts.append(btn('Hipóteses',()=>open('hip','Hipóteses de curto prazo')),btn('Mapa prospectivo',()=>open('map','Mapa prospectivo')),btn('Observação',()=>open('obs','Observação')),btn('Leitura',()=>open('read','Leitura publicada')));
 const vitrine=el('div','b5-vitrine-row'),pro=btn('',()=>open('pro','P4 PRO'),'b5-pro');pro.append(el('b','','APOSTA BOOM PRO'),el('span','b5-pro-hint','Conheça os recursos PRO ›'));vitrine.append(pro);
 const actionsRow=el('div','b5-row');clock=el('div','b5-clock',new Date().toLocaleTimeString('pt-BR',{hour12:false}));actionsRow.append(btn('Atualização',()=>open('obs','Atualização da fonte')),clock,btn('⚙ Ajustes',()=>open('settings','Ajustes P5')));
 const legal=el('div','b5-legal');legal.append(el('span','','18+ · APOSTA NÃO É INVESTIMENTO · JOGUE COM RESPONSABILIDADE'),btn('▼ HISTÓRICO',()=>open('history','Histórico Aposta Boom')));
 const candles=el('div','b5-candles');candles.setAttribute('aria-label','Últimas velas fechadas Aposta Boom');candles.onclick=()=>open('history','Histórico Aposta Boom');for(let v of defaultCandles){const c=candle(v);if(c)candles.append(c)}
 compact.append(pred,norte,shortcuts,vitrine,actionsRow,legal,candles);target.append(compact);requestAnimationFrame(()=>{for(const n of compact.querySelectorAll('.b5-pred-values strong,.b5-metric b,.b5-candle b'))fit(n)});
 if(isOpen())detail();
}
window.MRG_P5_ANDROID={render,close,isOpen};
window.addEventListener('mrg-native-back',close);
window.addEventListener('pagehide',close);
setInterval(()=>{if(clock?.isConnected)clock.textContent=new Date().toLocaleTimeString('pt-BR',{hour12:false})},1000);
})();
