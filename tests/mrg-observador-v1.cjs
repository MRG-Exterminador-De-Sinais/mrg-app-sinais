const script=require('node:fs').readFileSync('mrg-observador-v1.js','utf8');
const vm=require('node:vm');
const code=script.slice(script.indexOf('function pick('),script.indexOf('const $=id'));
vm.runInNewContext(code+"const a={target:713,level:50,radius:5,eligible:true},b={...a,target:716,level:100};if(pick([a],'auto',704)||pick([b,a],'auto',705)!==a||pick([a,b],'auto',718)!==a||pick([a,b],'auto',719)!==b||pick([a,b],'100',711)!==b||pick([a],'rosa',709)) throw Error('priority')");
function smoke(script){
const hooks={},ids=[], el=()=>({dataset:{},style:{removeProperty(){},setProperty(){}},classList:{add(){}},append(...a){this.kids=(this.kids||[]).concat(a)},replaceChildren(){this.kids=[]},setAttribute(){},removeAttribute(){},close(){this.open=false},showModal(){this.open=true},querySelector(s){return this[s]??=el()}});
let box=el(),b=el(),num=el(),frame;box.firstElementChild={textContent:'Possível Rosa'};b.parentElement=box;num.removeAttribute=()=>{};num.parentElement={clientWidth:115,toggleAttribute:(k,v)=>{if(k==='data-obs-purple')num.purple=v;else if(k==='data-round-stack')num.stack=v}};num.clientWidth=115;num.scrollWidth=101;
const document={head:el(),body:el(),createElement:el,querySelectorAll:s=>s.includes('Espelho')?[b]:[num]};
const window={addEventListener:(k,f)=>hooks[k]=f};
const rows=Array.from({length:272},(_,i)=>({round:i+1,mult:(i+1)%20===0?52:1,ms:Date.now()}));
const context={document,window,requestAnimationFrame:f=>{frame=f;return 1},getComputedStyle:()=>({fontSize:'14px'}),mrgLogado:true,MRG_PAGINA_ATUAL:3,MRG_PADROES_ATIVO:true,MRG_ESPELHO_REGISTROS:rows,mrgP3PadroesFresco:()=>true,mrgP3EspelhoExibir:()=>window.MRGObs.reflect()};
require('node:vm').runInNewContext(script,context);
const x=window.MRGObs;
for(const [nr,expect] of [['1WIN_272','272'],['5023921','5023921'],['bad','']]){x.setRound({numero_rodada:nr});frame();if(num.dataset.number!==expect)throw Error('number')}
let px=8;
num.style.removeProperty=()=>{px=8};
num.style.setProperty=(k,v)=>{px=parseFloat(v)};
Object.defineProperty(num,'scrollWidth',{get(){
 const a=num.textContent.length*px*.6,b=num.dataset.number.length*px*.6;
 return Math.ceil(num.stack?Math.max(a,b):a+b+3)
}});
for(const [width,mult,number,stack] of [[58,'16.00x','5024340',true],[58,'123456789.00x','5024340',true],[115,'16.00x','5024340',false],[47,'20.00x','1WIN_398555',true],[115,'2.04x','1WIN_398555',false]]){
 num.clientWidth=num.parentElement.clientWidth=width;num.textContent=mult;
 x.setRound({numero_rodada:number});frame();
 if(num.stack!==stack||num.scrollWidth>width||num.dataset.number!==number.replace('1WIN_',''))throw Error('wrap '+number);
}
x.setRound({numero_rodada:272});
if(x.reflect()||box.dataset.obsButton)throw Error('denied');
const data={owner:'test',dados:{stamp:new Date().toISOString(),round:272,items:[20,30,50,70,100,200,500,1000].map(level=>({level,n:1,k:1,up:true,target:level===50?280:null}))}};
x.grant(data,false);if(x.reflect())throw Error('small sample');
data.dados.items[2].n=2;x.grant(data,false);if(x.reflect())throw Error('one of two');
data.dados.items[2].k=2;x.grant(data,false);if(!x.reflect()?.note.includes('2/2'))throw Error('two of two');
Object.assign(data.dados.items[2],{n:5,k:2,pair:true});x.grant(data,false);
if(x.reflect()?.v!=='50x · 280'||!box.dataset.obsButton)throw Error('auto');
hooks.click({target:{closest:()=>box},preventDefault(){},stopImmediatePropagation(){}});
const dialog=document.body.kids[0],opts=dialog.querySelector('.mrg-padroes-grade').kids;
if(!dialog.open||opts.length!==10)throw Error('open');
opts[1].onclick();
if(dialog.open||x.reflect()||box.firstElementChild.textContent!=='Possível Rosa')throw Error('fallback');
const now=Date.now(),hour=Math.floor(now/3600000)*3600000;
const synthetic=Array.from({length:27},(_,i)=>({round:i+1,mult:i%8===0?15:i%8===3?2.4:1.22,ms:now-(26-i)*Math.min(1000,Math.floor((now-hour)/26))}));
rows.splice(0,rows.length,...synthetic);
data.dados.round=27;x.grant(data,false);x.setRound({numero_rodada:27});frame();
if(!num.purple)throw Error('highlight');
x.setRound({numero_rodada:28});frame();if(num.purple)throw Error('clear');
x.grant('');
x.reflect();
if(box.dataset.obsButton)throw Error('logout');
}
smoke(script);
vm.runInNewContext(script.slice(script.indexOf("function purpleNext("),script.indexOf("function fit("))+"const check=(v,msg)=>{if(!v)throw Error(msg)};\nconst base=Date.UTC(2027,0,1,13);\nfunction series(size,first=1){return Array.from({length:size},(_,i)=>({ms:base+i*12000,round:first+i,mult:i%8===0?15:i%8===3?2.4:1.22}))}\nconst run=a=>purpleNext(a,a.at(-1).round,a.at(-1).ms);\nfor(let i=1;i<=72;i++)check(run(series(i))===[19,27,51].includes(i),'round '+i);\nlet a=series(27);check(!purpleNext(a,28,a[26].ms),'delay');check(!purpleNext(a,27,a[26].ms+91000),'stale');check(!purpleNext(a,27,base+3600000),'hour');a[11].mult=1.9;check(!run(a),'blue');\na=series(27);a.splice(10,1);check(!run(a),'gap');\na=series(27);a[11].mult=10;check(!run(a),'pink');\na=series(27);a[19].mult=1.01;check(run(a),'fourth after miss');a=series(51);a[43].mult=1.1;check(!run(a),'new confirmations');\n");