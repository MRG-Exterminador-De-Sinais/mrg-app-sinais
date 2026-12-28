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
// Existing saved numeric indices remain unchanged; new entries are appended.
const options=['Predominante','Alternativa','Convicção','Última vela','Exato 30','Família 30','Gatilho','Convergência'];
const optionOrder=[0,1,2,3,6,7,4,5],defaultMetrics=()=>[0,1,2,3];
let metrics=defaultMetrics(),showBar=true,showPro=true,showClock=true;
try{const a=JSON.parse(localStorage.getItem('mrg.p5.android.compacto.v1')||'null');if(Array.isArray(a)&&a.every(i=>Number.isInteger(i)&&i>=0&&i<options.length))metrics=[...new Set(a)].slice(0,6);showBar=localStorage.getItem('mrg.p5.android.norte.barra.v1')!=='false';showPro=localStorage.getItem('mrg.p5.android.pro.v1')!=='false';showClock=localStorage.getItem('mrg.p5.android.clock.v1')!=='false'}catch(_){}
function saveNorte(){try{localStorage.setItem('mrg.p5.android.compacto.v1',JSON.stringify(metrics));localStorage.setItem('mrg.p5.android.norte.barra.v1',String(showBar));localStorage.setItem('mrg.p5.android.pro.v1',String(showPro));localStorage.setItem('mrg.p5.android.clock.v1',String(showClock))}catch(_){}}
function updateNorte(){saveNorte();if(latestTarget)render(latestTarget,dados,op);else detail()}
function formatGatilho(v){
 if(v==null||v==='')return '—';const raw=String(v).trim().replace(/x$/i,'').replace(',','.');const n=Number(raw);
 if(!Number.isFinite(n)||n<=0)return '—';if(!/^\d+(?:\.\d+)?$/.test(raw))return n.toFixed(2)+'x';
 let [a,b='']=raw.split('.');b=b.padEnd(2,'0');if(a==='1'&&b==='20')b='200';return a+'.'+b+'x';
}
function convergence(s){const c=s.convergencia||{};return [c.alvo?String(c.alvo).toUpperCase():'',c.score!=null?pct(c.score):'',Number(c.total_fontes)>0?String(c.fontes||0)+'/'+c.total_fontes+' FONTES':'',c.nivel?String(c.nivel).toUpperCase():''].filter(Boolean).join(' · ')||'—'}
const host=()=>window.MRG_APP_SHELL;
function fit(n){if(n.scrollWidth>n.clientWidth&&n.clientWidth>0){n.style.fontSize='';let px=parseFloat(getComputedStyle(n).fontSize);while(n.scrollWidth>n.clientWidth&&px>5){n.style.fontSize=(px-=.5)+'px'}}}
function canvas(){
 if(dialog)return;
 dialog=el('section','b5-dialog');dialog.id='mrgP5AndroidDialog';dialog.hidden=true;dialog.setAttribute('role','dialog');dialog.setAttribute('aria-modal','true');
 const header=el('header','b5-dhead');titulo=el('b','');header.append(titulo,btn('✕ FECHAR',close));body=el('div','b5-dbody');dialog.append(header,body);document.body.append(dialog);
}
function isOpen(){return !!dialog&&!dialog.hidden}
function close(){if(!isOpen())return;dialog.hidden=true;delete body.dataset.p5Radar;body.replaceChildren();mode='';try{host()?.setOverlay?.(false)}catch(_){}}
function open(m,t){canvas();delete body.dataset.p5Radar;mode=m;titulo.textContent=t;dialog.hidden=false;try{host()?.setOverlay?.(true)}catch(_){}detail();if(m==='radar15')void op.onRadar?.(body)}
function read(){return dados?.leitura||{}}
function detail(){
 if(!isOpen()||mode==='radar15')return;const top=body.scrollTop;body.replaceChildren();const l=el('div',''),r=el('div','');window.MRG_P5_RENDER.render([l,r],dados.leitura,dados.norte);
 const move=(n)=>{if(n)body.append(n)};
 if(mode==='hip')move(l.querySelector('.p2-hipoteses-curto-prazo'));
 else if(mode==='map')move(l.querySelector('.p2-mapa-prospectivo'));
 else if(mode==='obs')move(r.lastElementChild);
 else if(mode==='read'){move(r.querySelector('.p2-leitura-publicada'));move(r.querySelector('.p5-norte-card'))}
 else if(mode==='north')move(r.querySelector('.p5-norte-card'));
 else if(mode==='pro'){body.append(window.MRG_P5_RENDER.renderPro(dados.pro_fechados));}
 else if(mode==='settings'){
   const option=(label,value,fn)=>{const row=el('label','b5-option'),cb=el('input','');cb.type='checkbox';cb.checked=value;cb.onchange=()=>{fn(cb.checked);updateNorte()};row.append(cb,el('span','',label));body.append(row)};
   option('Vitrines de resultados P3/P4',showPro,v=>showPro=v);option('Relógio',showClock,v=>showClock=v);body.append(btn('Configurar Norte do Analista',()=>open('northsettings','Personalizar Norte do Analista')),btn('Restaurar padrão inicial',()=>{showPro=true;showClock=true;metrics=defaultMetrics();showBar=true;updateNorte()}));
 }
 else if(mode==='northsettings'){
   for(const i of optionOrder){const row=el('label','b5-option'),cb=el('input','');cb.type='checkbox';cb.checked=metrics.includes(i);cb.disabled=!cb.checked&&metrics.length>=6;cb.onchange=()=>{metrics=cb.checked?[...metrics,i].slice(0,6):metrics.filter(x=>x!==i);updateNorte()};row.append(cb,el('span','',options[i]));body.append(row)}
   const row=el('label','b5-option'),cb=el('input','');cb.type='checkbox';cb.checked=showBar;cb.onchange=()=>{showBar=cb.checked;updateNorte()};row.append(cb,el('span','','Assertividade e barra'));body.append(row,btn('Restaurar Norte ao padrão',()=>{metrics=defaultMetrics();showBar=true;updateNorte()}));
 }
 else if(mode==='history'){
   const tools=el('div','b5-filters');
   for(const [f,label] of [['TODAS','TODAS'],['AZUL','AZUIS'],['ROXO','ROXAS'],['ROSA','ROSAS'],['10-50','10–50'],['50-100','50–100'],['100-200','100–200'],['200+','200+']]){
     const b=btn(label,()=>op.onFilter?.(f));b.classList.toggle('active',op.filter===f);tools.append(b)
   }
   const grid=el('div','p5-history-grid');window.MRG_P5_RENDER.renderHistorico(grid,dados.historico);body.append(tools,el('div','b5-meta',(dados.historico||[]).length+' velas · Aposta Boom'),grid);const row=el('div','b5-row');row.append(btn('CARREGAR MAIS',()=>op.onMore?.()),btn('ÚLTIMAS 50 VELAS',()=>op.onReset?.()));body.append(row);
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
 const pred=el('div','b5-pred'),ph=el('div','b5-pred-head'),pv=el('div','b5-pred-values');ph.append(el('span','','AO VIVO · PREVISÃO ATUAL'),el('span','','ALTERNATIVA'),el('span','','GATILHO'));
 const pt=el('strong','',txt(s.tipo_publicado)+' · '+pct(s.confianca_publicada)),pa=el('strong','',txt(s.alternativa_publicada)+' · '+pct(s.alternativa_forca)),pg=el('strong','b5-trigger',formatGatilho(s.ultima));pg.dataset.p5Rodada='gatilho';compact.style.setProperty('--b5-cor',cor(s.tipo_publicado));pt.style.color=cor(s.tipo_publicado);pa.style.color=cor(s.alternativa_publicada);pv.append(pt,pa,pg);pred.append(ph,pv);
 const norte=el('section','b5-norte'),nh=btn('NORTE DO ANALISTA ⚙',()=>open('northsettings','Personalizar Norte do Analista'),'b5-nhead'),grid=el('div','b5-metrics');
 const values=[txt(s.tipo_publicado)+' · '+pct(s.confianca_publicada),txt(s.alternativa_publicada)+' · '+pct(s.alternativa_forca),pct(s.conviccao),mult(s.ultima),pct(s.exato_pct),pct(s.familia_pct),formatGatilho(s.ultima),convergence(s)];
 grid.style.gridTemplateColumns='repeat('+Math.max(1,metrics.length)+',minmax(0,1fr))';grid.style.display=metrics.length?'':'none';for(const i of metrics){const card=el('div','b5-metric'),label=metrics.length>4?options[i].replace('Predominante','Predom.').replace('Alternativa','Altern.').replace('Última vela','Últ. vela'):options[i];const val=el('b','',values[i]);if(i===3||i===6)val.dataset.p5Rodada=i===6?'gatilho':'ultima';card.append(el('small','',label),val);grid.append(card)}
 const u=(dados.norte||[]).filter(x=>['ACERTO','PROTECAO','ERRO'].includes(x.resultado)).slice(0,10),a=u.filter(x=>x.resultado==='ACERTO').length,p=u.filter(x=>x.resultado==='PROTECAO').length,e=u.filter(x=>x.resultado==='ERRO').length,n=u.length?Math.round((a+p)*100/u.length):0;
 const bar=el('div','b5-bar'),bp=el('b','',u.length?n+'%':'—'),counts=el('span','b5-counts'),track=el('span','b5-track'),fill=el('i');bp.style.color=n>=70?'#92ff69':'#ffe273';counts.append(el('b','good',a+'A'),el('b','warn',p+'P'),el('b','bad',e+'E'));fill.style.width=n+'%';fill.style.backgroundSize=(n?10000/n:100)+'% 100%';track.append(fill);bar.append(bp,counts,track);bar.onclick=()=>open('north','Norte · Últimos 10');bar.hidden=!showBar;bar.style.display=showBar?'':'none';norte.append(nh,grid,bar);
 const shortcuts=el('div','b5-row');shortcuts.append(btn('Hipóteses',()=>open('hip','Hipóteses de curto prazo')),btn('Mapa prospectivo',()=>open('map','Mapa prospectivo')),btn('Observação',()=>open('obs','Observação')),btn('Projeções',()=>open('radar15','Projeções Futuras · 15 min')));
 const vitrine=el('div','b5-vitrine-row'),pro=btn('',()=>open('pro','Conheça a P4 PRO'),'b5-pro');pro.append(el('b','','P4 · APOSTA BOOM PRO'),el('span','b5-pro-hint','Últimos 5 encerrados ›'));vitrine.append(pro);vitrine.hidden=!showPro;
 const actionsRow=el('div','b5-row mrg-free-actions');clock=el('div','b5-clock',new Date().toLocaleTimeString('pt-BR',{hour12:false}));clock.hidden=!showClock;const alertButton=btn('',()=>op.onAlert?.(alertButton));op.paintAlert?.(alertButton);actionsRow.append(alertButton,clock,btn('⚙ Ajustes',()=>open('settings','Ajustes P5 FREE')));
 const legal=el('div','b5-legal');legal.append(el('span','','18+ · APOSTA NÃO É INVESTIMENTO · JOGUE COM RESPONSABILIDADE'),btn('▼ HISTÓRICO',()=>open('history','Histórico Aposta Boom')));
 const candles=el('div','b5-candles');candles.setAttribute('aria-label','Últimas velas fechadas Aposta Boom');candles.onclick=()=>open('history','Histórico Aposta Boom');for(let v of defaultCandles){const c=candle(v);if(c)candles.append(c)}
 compact.append(pred,norte,shortcuts,vitrine,actionsRow,legal,candles);target.append(compact);requestAnimationFrame(()=>{for(const n of compact.querySelectorAll('.b5-pred-values strong,.b5-metric b,.b5-candle b'))fit(n)});
 if(isOpen())detail();
}
function atualizarRodada(v){
 if(v==null||!Number.isFinite(Number(v))||Number(v)<=0)return;
 dados={...dados,leitura:{...(dados.leitura||{}),ultima:v}};
 const root=document.getElementById('mrgP5AndroidCompact');
 window.MRG_P5_RENDER.atualizarCamposRodada(root,v);
 for(const n of root?.querySelectorAll('[data-p5-rodada="gatilho"]')||[])n.textContent=formatGatilho(v);
 for(const n of root?.querySelectorAll('[data-p5-rodada]')||[])fit(n);
 if(isOpen()&&mode==='read')window.MRG_P5_RENDER.atualizarCamposRodada(body,v);
}
window.MRG_P5_ANDROID={render,close,isOpen,atualizarRodada};
window.addEventListener('mrg-native-back',close);
window.addEventListener('pagehide',close);
setInterval(()=>{if(clock?.isConnected)clock.textContent=new Date().toLocaleTimeString('pt-BR',{hour12:false})},1000);
})();
