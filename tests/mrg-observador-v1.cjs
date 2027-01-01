const script=require('node:fs').readFileSync('mrg-observador-v1.js','utf8');
const vm=require('node:vm');
const code=script.slice(script.indexOf('function pick('),script.indexOf('const $=id'));
vm.runInNewContext(code+"const a={target:713,level:50,radius:5,eligible:true},b={...a,target:716,level:100};if(pick([a],'auto',704)||pick([b,a],'auto',705)!==a||pick([a,b],'auto',718)!==a||pick([a,b],'auto',719)!==b||pick([a,b],'100',711)!==b||pick([a],'rosa',709)) throw Error('priority')");
function smoke(script){
const hooks={},ids=[], el=()=>({dataset:{},style:{removeProperty(){},setProperty(){}},classList:{add(){}},append(...a){this.kids=(this.kids||[]).concat(a)},replaceChildren(){this.kids=[]},setAttribute(){},removeAttribute(){},close(){this.open=false},showModal(){this.open=true},querySelector(s){return this[s]??=el()}});
let box=el(),b=el(),num=el(),frame;box.firstElementChild={textContent:'Possível Rosa'};b.parentElement=box;num.parentElement={clientWidth:115};num.clientWidth=115;num.scrollWidth=101;
const document={head:el(),body:el(),createElement:el,querySelectorAll:s=>s.includes('Espelho')?[b]:[num]};
const window={addEventListener:(k,f)=>hooks[k]=f};
const rows=Array.from({length:272},(_,i)=>({round:i+1,mult:(i+1)%20===0?52:1,ms:Date.now()}));
const context={document,window,requestAnimationFrame:f=>{frame=f;return 1},getComputedStyle:()=>({fontSize:'14px'}),mrgLogado:true,MRG_PAGINA_ATUAL:3,MRG_PADROES_ATIVO:true,MRG_ESPELHO_REGISTROS:rows,mrgP3PadroesFresco:()=>true,mrgP3EspelhoExibir:()=>window.MRGObs.reflect()};
require('node:vm').runInNewContext(script,context);
const x=window.MRGObs;
for(const [nr,expect] of [['1WIN_272','272'],['5023921','5023921'],['bad','']]){x.setRound({numero_rodada:nr});frame();if(num.dataset.number!==expect)throw Error('number')}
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
x.grant('');
x.reflect();
if(box.dataset.obsButton)throw Error('logout');
}
smoke(script);