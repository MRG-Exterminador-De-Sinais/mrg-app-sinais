(()=>{
'use strict';
const zona=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Sao_Paulo',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23'});
function dataBR(now=new Date()){
 const {year,month,day,hour,minute,second}=Object.fromEntries(zona.formatToParts(now).map(p=>[p.type,p.value]));
 const y=Number(year),a=y%19,b=Math.floor(y/100),c=y%100,d=Math.floor(b/4),e=b%4;
 const f=Math.floor((b+8)/25),g=Math.floor((b-f+1)/3),h=(19*a+b-d-g+15)%30;
 const l=(32+2*e+2*Math.floor(c/4)-h-c%4)%7;
 const n=h+l-7*Math.floor((a+11*h+22*l)/451)+114;
 const pascoa=Date.UTC(y,Math.floor(n/31)-1,n%31+1);
 const delta=(Date.UTC(y,Number(month)-1,Number(day))-pascoa)/86400000;
 const data=year+'-'+month+'-'+day,md=month+'-'+day;
 const evento={
 '01-01':['✨','Ano Novo',false],
 '04-21':['🇧🇷','Tiradentes','Hoje lembramos a história de Tiradentes e o valor da liberdade.'],
 '05-01':['⚙️','Dia do Trabalho','Nossa homenagem a quem trabalha e constrói um futuro melhor a cada dia.'],
 '09-07':['🇧🇷','Independência do Brasil','Que a união e o respeito façam parte do nosso Brasil.'],
 '10-12':['🌟','12 de outubro','Neste dia de Nossa Senhora Aparecida e das crianças, desejamos paz e alegria à família MRG.'],
 '11-02':['🕯️','Finados','Um momento de carinho e memória por quem deixou saudade.'],
 '11-15':['🇧🇷','Proclamação da República','Hoje celebramos a cidadania e o respeito às diferenças.'],
 '11-20':['🤝','Dia Nacional de Zumbi e da Consciência Negra','Que o respeito e a igualdade sejam compromisso de todos, todos os dias.'],
 '12-25':['🎄','FELIZ NATAL!','A equipe Fusão MRG Exterminador de Sinais e Tio do Aviator deseja a toda a nossa maravilhosa família um Natal de paz, amor e união.'],
 '12-31':['✨','FELIZ ANO NOVO!',Number(hour)>=6&&('Que '+(y+1)+' chegue com saúde, esperança e muitas alegrias para toda a nossa família. São os votos de toda a equipe Fusão MRG Exterminador de Sinais e Tio do Aviator.')]
 }[md]||({'0':['🐣','Feliz Páscoa!','Que esta Páscoa renove a esperança e a união da família MRG.'],'-2':['🕊️','Sexta-feira da Paixão','Desejamos um dia de paz e reflexão.'],'-48':['🎭','Carnaval',false],'-47':['🎭','Carnaval',false],'60':['🕊️','Corpus Christi',false]})[delta];
 return {data,evento,proxima:1000*((md==='12-31'&&+hour<6?6:24)*3600-hour*3600-minute*60-second)-now.getMilliseconds()+50};
}
if(document.getElementById('mrgGeralRIntegrantes')){
 let timer;
 function arte(){
  clearTimeout(timer);const {evento,proxima}=dataBR(),root=document.documentElement;
  if(evento){
   const svg='<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><text x="20" y="32" font-size="30" text-anchor="middle" fill="white">'+evento[0]+'</text></svg>';
   root.style.setProperty('--mrg-arte','url("data:image/svg+xml,'+encodeURIComponent(svg)+'")');
  }else root.style.removeProperty('--mrg-arte');
  timer=setTimeout(arte,proxima);
 }
 document.addEventListener('visibilitychange',arte);window.addEventListener('pageshow',arte);arte();return;
}
const path=location.pathname;
if(!['/','/index.html','/p4','/p4.html'].includes(path))return;
const by=id=>document.getElementById(id),visible=e=>e&&!e.classList.contains('escondido')&&e.getClientRects().length&&getComputedStyle(e).visibility!=='hidden';
const node=(tag,cls)=>{const e=document.createElement(tag);e.className=cls;return e};
const el=node('div','mrg-aviso-overlay'),box=node('div','mrg-aviso-box'),title=node('div','mrg-aviso-titulo'),body=node('div','mrg-aviso-mensagem'),actions=node('div','mrg-aviso-acoes'),ok=node('button','mrg-aviso-btn mrg-aviso-btn-confirmar');
el.id='mrgFestas2026';el.style.zIndex='2147483645';box.setAttribute('role','dialog');box.setAttribute('aria-label','Mensagem da equipe MRG');
ok.type='button';ok.textContent='OK';ok.style.cssText='min-height:64px;font-size:28px;font-weight:900';actions.append(ok);box.append(title,body,actions);el.append(box);

let token='',email='',uid='',dia='',busy=false,ready=0,timer,rev=0,done=false,checking=0;
function reset(){rev++;el.remove();token=email=uid=dia='';busy=done=false;checking=0;ok.disabled=false}
function eligible(){
 const n=MRG_PAGINA_ATUAL;
 return !document.hidden&&mrgLogado&&mrgSessionToken&&mrgUsuarioEmail&&MRG_ACESSO?.carregado&&MRG_ACESSO.pagina_3===true&&
 (n===3||n===4)&&(!(n===4||path.startsWith('/p4'))||MRG_ACESSO.pagina_4===true)&&
 by('mrgApp')?.classList.contains('mrg-logado')&&by('mrgPagina'+n)?.classList.contains('mrg-pagina-ativa')&&!visible(by('mrgLoginOverlay'));
}
function waiting(){return !!(MRG_AVISO_ATUAL||MRG_AVISOS_BUSCANDO||MRG_AVISOS_FILA.length||visible(by('mrgAvisoOverlay'))||document.querySelector('dialog[open]'))}

function valid(){return eligible()&&token===mrgSessionToken&&email===mrgUsuarioEmail&&!waiting()&&dataBR().data===dia;}
async function rpcFesta(confirmar,id){
 const {data,error}=await db.rpc('mrg_festa_v1',{p_perfil:id,p_dia:dia,p_ok:confirmar});
 if(error||typeof data!=='boolean')throw Error('Confirmação indisponível');
 return data;
}
async function check(){
 clearTimeout(timer);
 const {evento,data,proxima}=dataBR(),now=Date.now();
 if(!evento?.[2]){reset();timer=setTimeout(check,proxima);return;}
 timer=setTimeout(check,Math.min(proxima,done?30000:700));
 try{
  if(!eligible()){if(token)reset();return;}
  if(token!==mrgSessionToken||email!==mrgUsuarioEmail||dia!==data){reset();token=mrgSessionToken;email=mrgUsuarioEmail;dia=data;ready=now+1250;}
  if(waiting()){el.remove();ready=now+300;return;}
  if(done||busy||now<ready||el.isConnected&&now<checking)return;
  const gen=rev;busy=true;
  try{
   const {data:s}=await db.auth.getSession(),user=s?.session?.user;
   if(gen!==rev||!valid()||!user?.id||user.email?.toLowerCase()!==email.toLowerCase())return;
   const visto=await rpcFesta(false,user.id);
   if(gen!==rev||!valid())return;
   uid=user.id;done=visto;checking=Date.now()+30000;
   if(done){el.remove();return;}
   if(!el.isConnected){title.textContent=evento[0]+' '+evento[1];body.textContent=evento[2];document.body.append(el);}
  }finally{if(gen===rev)busy=false;}
 }catch{el.remove();ready=Date.now()+30000;}
}
ok.onclick=async()=>{
 if(!uid||!valid()){el.remove();return;}
 if(ok.disabled)return;
 const gen=++rev;busy=true;ok.disabled=true;
 try{
  const salvo=await rpcFesta(true,uid);
  if(gen!==rev)return;
  if(!salvo)throw Error();
  done=true;el.remove();
 }catch{if(gen===rev){el.remove();ready=Date.now()+60000;}}
 finally{if(gen===rev){busy=false;ok.disabled=false;}}
};
const obs=new MutationObserver(()=>{if(el.isConnected&&!valid())el.remove()});
for(const id of ['mrgAvisoOverlay','mrgApp','mrgLoginOverlay','mrgPagina3','mrgPagina4'])if(by(id))obs.observe(by(id),{attributes:true,attributeFilter:['class','style','hidden']});
try{db.auth.onAuthStateChange(event=>{if(event==='SIGNED_OUT'||event==='SIGNED_IN'){reset();setTimeout(check,0);}})}catch{}
document.addEventListener('visibilitychange',check);window.addEventListener('pageshow',check);window.addEventListener('pagehide',reset);check();
})();
