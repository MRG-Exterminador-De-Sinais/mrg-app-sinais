'use strict';
const ativo=true,grupo=true,entradaSuporte=false;
let chat;
document.querySelector('#gate').onsubmit=async ev=>{
 ev.preventDefault();
 const field=document.querySelector('#invite'),out=document.querySelector('#status');
 const token=field.value.trim();field.value='';
 const call=async(acao,dados={})=>{
  const r=await fetch('/api/mrg-live',{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify({acao,...dados})});
  if(!r.ok)throw Error();
  return r.json();
 };
 try{
  const s=await call('ler');
  chat={auth:{getSession:async()=>({data:{session:{user:{id:s.id},access_token:token}}}),onAuthStateChange(){}},
   rpc:async(name,{acao,dados})=>{
    if(name!=='mrg_live_v1'||!['ler','mao'].includes(acao))throw Error();
    return {data:await call(acao,dados)};
   }};
  ev.target.hidden=true;out.textContent=s.nome+' · '+(s.apresentador?'Entre primeiro.':'Aguarde o apresentador e entre.');
  const script=document.createElement('script');script.src='/mrg-live.js';document.body.append(script);
 }catch{out.textContent='Convite ou janela indisponível.'}
};
