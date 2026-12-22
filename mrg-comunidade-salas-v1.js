
'use strict';
(() => {
 const host=$('novosGrupos'), sala=$('mrgSala'), lista=$('mrgSalasLista'), fluxo=$('mrgSalaMensagens');
 const form=$('mrgSalaEnviar'), campo=$('mrgSalaTexto'), titulo=$('mrgSalaNome');
 const status=$('mrgSalaAviso'), gestao=$('mrgSalaMembros'), anterior=$('mrgSalaMais');
 let salas=[], atual=null, chefe=false, contexto=-1, tocado=0, resposta=0, ocupada=false;
 let pagina=[], antigas=[], exibido='', editando=null;

 const rosters=['mrgSalaR','mrgGeralR'];
 const rosterSeq={mrgSalaR:0,mrgGeralR:0}, rosterLast={mrgSalaR:0,mrgGeralR:0};
 function rosterClear(p,close=false){
  rosterSeq[p]++;rosterLast[p]=0;$(p+'Lista')?.replaceChildren();
  if($(p+'Estado'))$(p+'Estado').textContent='';
  if($(p+'Total'))$(p+'Total').textContent='';
  if(close&&$(p+'Integrantes'))$(p+'Integrantes').open=false;
 }
 function rosterValid(p){
  return ativo&&document.visibilityState==='visible'&&$(p+'Integrantes')?.open&&
    (p==='mrgSalaR'?canal==='privado-grupo'&&!!atual:$('dialogInfoGrupo').open&&grupo);
 }
 async function rosterRefresh(p,force=false){
  if(!rosterValid(p)||!force&&Date.now()-rosterLast[p]<15000)return;
  rosterLast[p]=Date.now();const gen=++rosterSeq[p], v=scope, u=who, g=p==='mrgSalaR'?atual?.id:null;
  const ok=()=>gen===rosterSeq[p]&&v===scope&&u===who&&rosterValid(p)&&(p!=='mrgSalaR'||atual?.id===g);
  const list=$(p+'Lista'), total=$(p+'Total'), estado=$(p+'Estado');
  if(force)estado.textContent='Carregando…';
  try{
   const {data,error}=await chat.rpc('mrg_comunidade_integrantes_v1',{p_sala:g});
   if(error)throw error;
   if(!ok())return;
   list.replaceChildren();total.textContent='('+Number(data.total||0)+')';estado.textContent='';
   for(const pessoa of data.integrantes||[]){
    const row=markup('div');row.setAttribute('role','listitem');
    row.append(markup('strong',pessoa.nome||'Associado'));
    if(pessoa.administrador)row.append(markup('small','Administrador'));
    if(typeof pessoa.login==='string'&&pessoa.login)row.append(markup('small',pessoa.login));
    list.append(row);
   }
   if(!data.total)estado.textContent='Nenhum integrante disponível.';
  }catch(e){
   if(!ok())return;list.replaceChildren();total.textContent='';
   estado.textContent=e?.code==='42501'?'Acesso ao grupo não disponível.':'Não foi possível carregar os integrantes.';
  }
 }
 for(const p of rosters){
  $(p+'Integrantes')?.addEventListener('toggle',()=>{if($(p+'Integrantes').open)rosterRefresh(p,true);else rosterClear(p);});
 }
 $('dialogInfoGrupo').addEventListener('close',()=>rosterClear('mrgGeralR',true));
 document.addEventListener('visibilitychange',()=>{
  if(document.visibilityState==='visible')for(const p of rosters)rosterRefresh(p,true);
  else for(const p of rosters)rosterClear(p);
 });
 setInterval(()=>{for(const p of rosters)rosterRefresh(p);},15000);

 const diz=(v)=>{status.textContent=v||''};
 const ops=async(acao,p={})=>{
  const {data,error}=await chat.rpc('mrg_comunidade_salas_v1',{p_acao:acao,p});
  if(error){voltarParaLoginMobile(error);throw error;}
  return data;
 };
 function apagarTela(){
  rosterClear("mrgSalaR",true);
  atual=null; pagina=[]; antigas=[]; exibido=''; editando=null; resposta++;
  fluxo.replaceChildren(); campo.value=''; titulo.textContent=''; diz('');
  gestao.open=false; gestao.hidden=true;
 }
 function atualizaNav(){
  if(contexto!==scope||!ativo){
   contexto=scope; salas=[]; chefe=false; tocado=0;
   apagarTela(); lista.replaceChildren(); $('mrgCriarSala').hidden=true;
  }
  host.hidden=canal!=='lista'||!ativo;
  sala.hidden=canal!=='privado-grupo'||!ativo||!atual;
  if(sala.hidden&&atual)apagarTela();
 }
 function mostraLista(){
  lista.replaceChildren();
  for(const g of salas){
   const b=markup('button');b.type='button'; b.className='conv-linha linhaConversa';
   const av=markup('span',g.tipo==='elite'?'★':'GP');av.className='conv-avatar';av.setAttribute('aria-hidden','true');
   const rs=markup('span');rs.className='conv-resumo';rs.append(markup('strong',g.nome),markup('small',g.tipo==='elite'?'Acesso conforme o plano ou mentoria':'Grupo privado por convite'));
   b.append(av,rs,markup('span','›'));b.onclick=()=>abre(g);lista.append(b);
  }
  $('mrgCriarSala').hidden=!chefe;
 }
 async function descobre(forcar=false){
  if(!ativo||canal!=='lista'||document.visibilityState!=='visible'||!forcar&&Date.now()-tocado<15000)return;
  tocado=Date.now();const etapa=scope;
  try{const r=await ops('listar');if(etapa!==scope||!ativo||canal!=='lista')return;
   salas=r.grupos||[];chefe=!!r.administrar;mostraLista();
  }catch(e){if(etapa===scope){salas=[];chefe=false;mostraLista();}}
 }
 function abre(g){
  apagarTela();atual=g;titulo.textContent=g.nome;atuaForm();
  switchTo('privado-grupo',false);gestao.hidden=!(chefe&&g.tipo==='convite');diz('Carregando…');le(false);
 }
 function atuaForm(){
  form.hidden=!podeEnviar;
  $('mrgSalaSomente').hidden=podeEnviar;
  $('mrgSalaCancela').hidden=editando===null;
  $('mrgSalaPublicar').textContent=editando===null?'Enviar':'Salvar';
 }
 async function le(mais=false){
  if(!atual||!ativo)return;
  const g=atual, etapa=scope, num=++resposta, args={sala:g.id};
  if(mais){const id=(antigas[0]||pagina[0])?.id;if(!id)return;args.antes=id;}
  try{
   const rows=await ops('ler',args);
   if(num!==resposta||etapa!==scope||atual!==g)return;
   if(mais){antigas=rows.concat(antigas);anterior.hidden=rows.length<40;}
   else {
    const primeira=pagina.length===0;pagina=rows;
    if(primeira)anterior.hidden=rows.length<40;
    if(rows.length)antigas=antigas.filter(x=>x.id<rows[0].id);
   }
   const combined=antigas.concat(pagina);
   const sig=JSON.stringify(combined);
   if(sig!==exibido){
    const fim=fluxo.scrollHeight-fluxo.clientHeight-fluxo.scrollTop<55;
    const altura=fluxo.scrollHeight;
    fluxo.replaceChildren();
    if(!combined.length)fluxo.append(markup('p','Nenhuma mensagem neste grupo.'));
    for(const m of combined){
     const block=markup('article');block.className='mrg-sala-msg'+(m.minha?' minha':'');
     const top=markup('small',m.nome+' · '+new Intl.DateTimeFormat('pt-BR',{hour:'2-digit',minute:'2-digit'}).format(new Date(m.hora))+(m.editada?' · editada':''));
     block.append(top,markup('p',m.apagada?'Mensagem apagada':m.texto));
     if(!m.apagada&&(chefe||podeEnviar&&m.minha)){
      const actions=markup('details'),label=markup('summary','⋮');label.setAttribute('aria-label','Opções da mensagem');actions.append(label);
      if(podeEnviar&&m.minha){
       const b=markup('button','Editar');b.type='button';b.onclick=()=>{editando=m.id;campo.value=m.texto;atuaForm();campo.focus();actions.open=false;};actions.append(b);
      }
      const b=markup('button','Apagar');b.type='button';b.onclick=async()=>{
       if(atual!==g||!confirm('Apagar esta mensagem para todos do grupo?'))return;
       try{await ops('apagar',{sala:g.id,id:m.id});if(atual===g){antigas=[];await le(false);}}catch(e){if(atual===g)diz(error(e));}
      };actions.append(b);block.append(actions);
     }
     fluxo.append(block);
    }
    if(mais)fluxo.scrollTop+=fluxo.scrollHeight-altura;
    else if(fim||!exibido)fluxo.scrollTop=fluxo.scrollHeight;
    exibido=sig;
   }
   if(status.textContent==='Carregando…')diz('');
  }catch(e){
   if(num!==resposta||etapa!==scope||atual!==g)return;
   if(e?.code==='42501'){apagarTela();switchTo('lista',false);diz('');say(error(e));tocado=0;descobre(true);}
   else {
    fluxo.replaceChildren();exibido='';diz('Não foi possível atualizar o grupo. Vamos tentar novamente.');
   }
  }
 }
 $('mrgSalaCancela').onclick=()=>{editando=null;campo.value='';atuaForm();};
 anterior.onclick=()=>le(true);
 form.onsubmit=async(e)=>{
  e.preventDefault();const g=atual, msg=campo.value.trim(), id=editando;
  if(!g||!msg||ocupada||!podeEnviar)return;
  const b=$('mrgSalaPublicar');ocupada=true;b.disabled=true;
  try{
   await ops(id===null?'enviar':'editar',{sala:g.id,id,texto:msg});
   if(atual===g){campo.value='';editando=null;atuaForm();antigas=[];diz('');await le(false);}
  }catch(e){if(atual===g){diz(error(e));if(e?.code==='42501')await le(false);}}
  finally{ocupada=false;b.disabled=false;}
 };
 $('mrgSalaCriarForm').onsubmit=async(e)=>{
  e.preventDefault();const b=e.target.querySelector('button');b.disabled=true;
  try{const g=await ops('criar',{nome:$('mrgNovaSalaNome').value});$('mrgNovaSalaNome').value='';$('mrgCriarSala').open=false;abre(g);}
  catch(e){say(error(e));}finally{b.disabled=false;}
 };
 function membro(acao){return async()=>{
  const g=atual,email=$('mrgSalaEmail').value.trim(), b=$('mrgSalaMembroForm').querySelectorAll('button');
  if(!g||g.tipo!=='convite'||!$('mrgSalaEmail').reportValidity())return;
  if(acao==='adicionar'&&!confirm('Adicionar este cadastro ao grupo? Ele poderá ler o histórico.'))return;
  for(const x of b)x.disabled=true;
  try{await ops(acao,{sala:g.id,email});if(atual===g){$('mrgSalaEmail').value='';diz(acao==='adicionar'?'Associado adicionado ao grupo.':'Acesso ao grupo retirado.');rosterRefresh('mrgSalaR',true);}}
  catch(e){if(atual===g)diz(error(e));}finally{for(const x of b)x.disabled=false;}
 };}
 $('mrgSalaMembroForm').onsubmit=e=>{e.preventDefault();membro('adicionar')()};
 $('mrgSalaTirar').onclick=membro('retirar');
 window.mrgSalasNav=atualizaNav;
 window.mrgSalasReset=()=>{rosterClear('mrgGeralR',true);salas=[];chefe=false;tocado=0;apagarTela();lista.replaceChildren();sala.hidden=true;};
 window.mrgSalasTick=(forcar)=>{
  if(canal==='privado-grupo')return !ocupada&&document.visibilityState==='visible'?le(false):undefined;
  if(canal==='lista')return descobre(false);
 };
 atualizaNav();
 if(ativo)descobre(true);
})();
