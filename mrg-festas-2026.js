/* P3/P4. Só o OK deste login, sem gravar token, e-mail ou ID de associado. */
(()=>{
'use strict';
const path=location.pathname;
if(!['/','/index.html','/p4','/p4.html'].includes(path))return;
const windows=[
 ['2026-12-24T00:00:00-03:00','2026-12-26T00:00:00-03:00','natal','🎄 FELIZ NATAL!','A equipe Fusão MRG Exterminador de Sinais e Tio do Aviator deseja a toda a nossa maravilhosa família um Natal de paz, amor e união.'],
 ['2026-12-31T06:00:00-03:00','2027-01-01T00:00:00-03:00','ano','✨ FELIZ ANO NOVO!','Que 2027 chegue com saúde, esperança e muitas alegrias para toda a nossa família. São os votos de toda a equipe Fusão MRG Exterminador de Sinais e Tio do Aviator.']
].map(([a,b,...r])=>[Date.parse(a),Date.parse(b),...r]);
const phase=()=>windows.find(([a,b])=>Date.now()>=a&&Date.now()<b);
if(Date.now()>=windows[1][1])return;
const by=id=>document.getElementById(id),visible=e=>e&&!e.classList.contains('escondido')&&e.getClientRects().length&&getComputedStyle(e).visibility!=='hidden';
const node=(tag,cls)=>{const e=document.createElement(tag);e.className=cls;return e};
const el=node('div','mrg-aviso-overlay'),box=node('div','mrg-aviso-box'),title=node('div','mrg-aviso-titulo'),body=node('div','mrg-aviso-mensagem'),actions=node('div','mrg-aviso-acoes'),ok=node('button','mrg-aviso-btn mrg-aviso-btn-confirmar');
el.id='mrgFestas2026';el.style.zIndex='2147483645';box.setAttribute('role','dialog');box.setAttribute('aria-label','Mensagem da equipe MRG');
ok.type='button';ok.textContent='OK';ok.style.cssText='min-height:64px;font-size:28px;font-weight:900';actions.append(ok);box.append(title,body,actions);el.append(box);
let key='',token='',email='',busy=false,ready=0,timer,sub,rev=0,season=null;
const memory=new Set();
const close=()=>el.remove();
function reset(){rev++;close();key=token=email='';busy=false;season=null}
function eligible(){
 const n=MRG_PAGINA_ATUAL;
 return !document.hidden&&mrgLogado&&mrgSessionToken&&mrgUsuarioEmail&&MRG_ACESSO?.carregado&&MRG_ACESSO.pagina_3===true&&
 (n===3||n===4)&&(!(n===4||path.startsWith('/p4'))||MRG_ACESSO.pagina_4===true)&&
 by('mrgApp')?.classList.contains('mrg-logado')&&by('mrgPagina'+n)?.classList.contains('mrg-pagina-ativa')&&!visible(by('mrgLoginOverlay'));
}
function waiting(){return !!(MRG_AVISO_ATUAL||MRG_AVISOS_BUSCANDO||MRG_AVISOS_FILA.length||visible(by('mrgAvisoOverlay'))||document.querySelector('dialog[open]'))}
function valid(){return season&&phase()===season&&eligible()&&token===mrgSessionToken&&email===mrgUsuarioEmail&&!waiting()}
function seen(){if(memory.has(key))return true;for(const name of ['localStorage','sessionStorage'])try{if(window[name].getItem(key)==='1')return true}catch{}return false}
async function check(){
 clearTimeout(timer);
 const now=Date.now(),w=phase();
 if(!w){reset();const next=windows.find(([a])=>a>now);if(next)timer=setTimeout(check,next[0]-now);else stop();return}
 timer=setTimeout(check,Math.min(500,Math.max(1,w[1]-now)));
 try{
 if(!eligible()){if(token)reset();return}
 if(token!==mrgSessionToken||email!==mrgUsuarioEmail||season!==w){reset();season=w;token=mrgSessionToken;email=mrgUsuarioEmail;ready=now+1250}
 if(waiting()){close();ready=now+300;return}
 if(now<ready||busy)return;
 if(!key){
 const id=rev;busy=true;
 try{
 const {data}=await db.auth.getSession(),user=data?.session?.user;
 if(id!==rev||!valid()||!user?.id||user.email?.toLowerCase()!==email.toLowerCase())return;
 const bytes=new TextEncoder().encode(JSON.stringify([user.id,token]));
 const hash=await crypto.subtle.digest('SHA-256',bytes);
 if(id!==rev||!valid())return;
 key='mrg.festas.2026.'+w[2]+'.'+Array.from(new Uint8Array(hash),b=>b.toString(16).padStart(2,'0')).join('');
 }finally{if(id===rev){busy=false;if(!key)ready=Date.now()+4000}}
 }
 if(seen()){close();return}
 if(!el.isConnected&&valid()){title.textContent=w[3];body.textContent=w[4];document.body.append(el)}
 }catch{close();ready=Date.now()+4000}
}
ok.onclick=()=>{
 if(!key||!valid()){close();return}
 memory.add(key);
 for(const name of ['localStorage','sessionStorage'])try{window[name].setItem(key,'1');break}catch{}
 close()
};
const obs=new MutationObserver(()=>{if(el.isConnected&&!valid())close()});
for(const id of ['mrgAvisoOverlay','mrgApp','mrgLoginOverlay','mrgPagina3','mrgPagina4'])if(by(id))obs.observe(by(id),{attributes:true,attributeFilter:['class','style','hidden']});
function stop(){clearTimeout(timer);reset();obs.disconnect();sub?.unsubscribe();document.removeEventListener('visibilitychange',check);window.removeEventListener('storage',check);window.removeEventListener('pageshow',check)}
try{sub=db.auth.onAuthStateChange((event,s)=>{if(event==='SIGNED_OUT'||(email&&s?.user?.email?.toLowerCase()!==email.toLowerCase()))reset()}).data.subscription}catch{}
document.addEventListener('visibilitychange',check);window.addEventListener('storage',check);window.addEventListener('pageshow',check);window.addEventListener('pagehide',reset);check()
})();