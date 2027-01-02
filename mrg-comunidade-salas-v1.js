
'use strict';
(() => {
 const host=$('novosGrupos'), sala=$('mrgSala'), lista=$('mrgSalasLista'), fluxo=$('mrgSalaMensagens');
 const form=$('mrgSalaEnviar'), campo=$('mrgSalaTexto'), titulo=$('mrgSalaNome');
 const status=$('mrgSalaAviso'), gestao=$('mrgSalaMembros'), anterior=$('mrgSalaMais');
 let salas=[], atual=null, chefe=false, contexto=-1, tocado=0, resposta=0, ocupada=false;
 let pagina=[], antigas=[], exibido='', editando=null;

 const atApi=async(acao,p={})=>{
  const {data,error}=await chat.rpc('mrg_comunidade_atendimento_v1',{p_acao:acao,p});
  if(error){voltarParaLoginMobile(error);throw error;}return data;
 };
 const atReady=!!$('mrgAtendimentoAbrir');
 const compartilhado=typeof window.mrgSalasRender==='function';
 let atGen=0, atLast=0;
 function atMode(g){
  if(!atReady)return;
  const at=g?.tipo==='atendimento', inicio=at&&g.caixa;
  $('mrgAtendimentoAviso').hidden=!at;
  $('mrgAtendimentoVoltar').hidden=!(at&&!inicio&&g.equipe);
  $('mrgAtendimentoCaixa').hidden=!inicio;
  $('mrgSalaRIntegrantes').hidden=!!at;
  fluxo.hidden=compartilhado||!!inicio;
  if(inicio){anterior.hidden=true;form.hidden=true;$('mrgSalaSomente').hidden=true;}
 }
 async function atCaixa(){
  if(!atual?.caixa||atual.tipo!=='atendimento'||Date.now()-atLast<5000)return;
  atLast=Date.now();const g=atual,v=scope,box=$('mrgAtendimentoCaixa');
  try{
   const filas=await atApi('caixa');if(atual!==g||v!==scope)return;
   box.replaceChildren();if(!filas.length)box.append(markup('p','Nenhum atendimento iniciado.'));
   for(const c of filas){
    const b=markup('button');b.type='button';b.className='conv-linha linhaConversa';
    const av=markup('span','AT');av.className='conv-avatar';
    const rs=markup('span');rs.className='conv-resumo';rs.append(markup('strong',c.nome||'Associado'));
    if(c.login)rs.append(markup('small',c.login));
    b.dataset.alerta='at:'+c.id;b.append(av,rs,markup('span','›'));
    b.onclick=()=>atEntrar({tipo:'atendimento',id:c.id,nome:c.nome||'Atendimento e Orientação',equipe:true});
    box.append(b);
   }
   window.mrgAlertasPintar?.();diz('');
  }catch(e){if(atual===g){box.replaceChildren();diz(error(e));}}
 }
 function atEntrar(g){
  apagarTela();atual=g;titulo.textContent=g.nome;
  atuaForm();switchTo('privado-grupo',false);gestao.hidden=true;
  atMode(g);diz('Carregando…');
  if(g.caixa){atLast=0;atCaixa()}else le(false);
 }
 async function atAbrir(){
  if(!ativo||canal!=='lista')return;
  const b=$('mrgAtendimentoAbrir'),v=scope,ver=++atGen;b.disabled=true;
  const ok=()=>ativo&&scope===v&&canal==='lista'&&ver===atGen;
  try{
   const st=await atApi('status');if(!ok())return;
   if(st.equipe){atEntrar({tipo:'atendimento',id:'caixa',nome:'Atendimento e Orientação',caixa:true,equipe:true});return;}
   if(!st.aberta){
    if(!podeEnviar){say('Abra pelo ícone da Comunidade no celular para iniciar o atendimento.');return;}
    if(!confirm('Este atendimento é compartilhado. Maicon e Leandro podem acompanhar todo o histórico. Deseja iniciar?'))return;
    await atApi('abrir',{confirmado:true});if(!ok())return;
   }
   atEntrar({tipo:'atendimento',id:null,nome:'Atendimento e Orientação',equipe:false});
  }catch(e){if(ok())say(error(e));}finally{b.disabled=false;}
 }
 if(atReady){$('mrgAtendimentoAbrir').onclick=atAbrir;
 $('mrgAtendimentoVoltar').onclick=()=>atEntrar({tipo:'atendimento',id:'caixa',nome:'Atendimento e Orientação',caixa:true,equipe:true});}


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
    (p==='mrgSalaR'?canal==='privado-grupo'&&!!atual&&atual.tipo!=='atendimento':$('dialogInfoGrupo').open&&grupo);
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
    const avatar=markup('span');avatar.className='avatar-foto';
    desenharAvatar(avatar,pessoa.foto,pessoa.nome||'Associado');
    row.append(avatar,markup('strong',pessoa.nome||'Associado'));
    if(pessoa.nome_real)row.append(markup('small',pessoa.nome_real));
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
 const painel=$('equipe'),equipeForm=$('equipeGruposForm'),equipeLista=$('equipeGruposLista'),equipeEstado=$('equipeGruposEstado');
 let pedido=0;
 function limparEquipe(){
  pedido++;equipeLista.replaceChildren();equipeForm.reset();equipeEstado.textContent='';
  equipeForm.querySelector('button').disabled=false;
 }
 async function gerir(acao,p={}){
  if(!ativo||painel.hidden||!painel.open)return;
  const gen=++pedido,ss=scope;
  const valido=()=>gen===pedido&&ss===scope&&ativo&&!painel.hidden&&painel.open;
  const botoes=[equipeForm.querySelector('button'),...equipeLista.querySelectorAll('button')];
  botoes.forEach(b=>b.disabled=true);equipeEstado.textContent='Aguarde…';
  try{
   const rows=await ops(acao,p);
   if(!valido())return;
   equipeLista.replaceChildren();equipeForm.reset();
   for(const r of rows){
    const row=markup('p');row.style.overflowWrap='anywhere';
    row.append(markup('strong',r.nome+(r.titular?' · Titular':'')+(r.ativo?'':' · Inativo')),markup('br'),markup('small',r.email));
    if(!r.titular){
     const b=markup('button','Retirar função');b.type='button';
     b.onclick=()=>{if(valido()&&confirm('Retirar a administração dos grupos de '+r.email+'? O acesso pelo plano continua válido.'))gerir('retirar_grupos',{perfil:r.perfil});};
     row.append(markup('br'),b);
    }
    equipeLista.append(row);
   }
   equipeEstado.textContent=rows.length+' na equipe dos grupos';
  }catch(e){if(valido()){equipeLista.replaceChildren();equipeEstado.textContent=e?.message||'Não foi possível atualizar a equipe.';}}
  finally{if(valido())botoes.forEach(b=>b.disabled=false);}
 }
 painel.addEventListener('toggle',()=>{limparEquipe();if(painel.open)gerir('equipe_grupos');});
 equipeForm.onsubmit=e=>{
  e.preventDefault();const email=$('equipeGruposEmail').value.trim();
  if(equipeForm.reportValidity()&&confirm('Dar a '+email+' acesso ao histórico e à moderação do Livre, PRO e ELITE?'))return gerir('nomear_grupos',{email});
 };
 const busca=$('mrgBuscaSalas'),descricao=$('mrgSalaDescricao'),editarGrupo=$('mrgGrupoEditar');
 const normaliza=v=>String(v||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLocaleLowerCase('pt-BR').trim();
 function filtrar(){
  const termo=normaliza(busca.value);
  for(const b of lista.children)b.hidden=!normaliza(b.querySelector('.conv-resumo').textContent).includes(termo);
 }
 busca.oninput=filtrar;
 function detalhes(g){
  titulo.textContent=g.nome;
  descricao.textContent=g.descricao||'';descricao.hidden=!g.descricao;
  $('mrgGrupoTitulo').value=g.nome;$('mrgGrupoDescricao').value=g.descricao||'';
 }
 editarGrupo.onsubmit=async e=>{
  e.preventDefault();
  const g=atual,b=editarGrupo.querySelector('button');
  if(!chefe||g?.tipo!=='convite'||b.disabled)return;
  b.disabled=true;
  try{
   const r=await ops('detalhes',{sala:g.id,nome:$('mrgGrupoTitulo').value.trim(),descricao:$('mrgGrupoDescricao').value.trim()});
   if(g!==atual)return;
   Object.assign(g,{nome:r.nome,descricao:r.descricao});detalhes(g);mostraLista();tocado=0;diz('Dados do grupo salvos.');
  }catch(err){if(g===atual)diz(error(err));}finally{b.disabled=false;}
 };
 function apagarTela(){
  descricao.hidden=true;descricao.textContent='';editarGrupo.reset();
  rosterClear("mrgSalaR",true);atGen++;atLast=0;$('mrgAtendimentoCaixa')?.replaceChildren();atMode(null);
  atual=null; pagina=[]; antigas=[]; exibido=''; editando=null; resposta++;
  fluxo.replaceChildren(); campo.value=''; titulo.textContent=''; diz('');
  gestao.open=false; gestao.hidden=true;
 }
 function atualizaNav(){
  if(contexto!==scope||!ativo){
   limparEquipe();painel.open=false;busca.value='';busca.hidden=true;contexto=scope; salas=[]; chefe=false; tocado=0;
   apagarTela(); lista.replaceChildren(); $('mrgCriarSala').hidden=true;
  }
  host.hidden=canal!=='lista'||!ativo;
  sala.hidden=canal!=='privado-grupo'||!ativo||!atual;
  if(sala.hidden&&atual)apagarTela();
 }
 function mostraLista(){
  lista.replaceChildren();
  window.mrgTools?.sort(salas,'sala');for(const g of salas){
   const b=markup('button');b.type='button'; b.className='conv-linha linhaConversa';
   const av=markup('span',g.tipo==='elite'?'★':g.tipo==='pro'?'P':g.tipo==='livre'?'L':'GP');av.className='conv-avatar';av.setAttribute('aria-hidden','true');
   const rs=markup('span');rs.className='conv-resumo';rs.append(markup('strong',g.nome),markup('small',g.descricao||(g.tipo==='livre'?'Todos os associados ativos':g.tipo==='pro'?'PRO ou ELITE vigente':g.tipo==='elite'?'Acesso conforme o plano ou mentoria':'Grupo privado por convite')));
   b.dataset.alerta='sala:'+g.id;b.append(av,rs,markup('span','›'));b.onclick=()=>abre(g);window.mrgTools?.label(b,g.nome);lista.append(b);
  }
  busca.hidden=salas.length<2;if(busca.hidden)busca.value='';filtrar();
  $('mrgCriarSala').hidden=!chefe;window.mrgAlertasPintar?.();
 }
 async function descobre(forcar=false){
  if(!ativo||canal!=='lista'||document.visibilityState!=='visible'||!forcar&&Date.now()-tocado<15000)return;
  tocado=Date.now();const etapa=scope;
  try{const r=await ops('listar');if(etapa!==scope||!ativo||canal!=='lista')return;
   salas=r.grupos||[];chefe=!!r.administrar;mostraLista();
  }catch(e){if(etapa===scope){salas=[];chefe=false;mostraLista();}}
 }
 function abre(g){
  apagarTela();atual=g;detalhes(g);atuaForm();
  switchTo('privado-grupo',false);gestao.hidden=!(chefe&&g.tipo==='convite'&&g.id!=='df902bbc-2fdf-4938-b598-c8785f51c5bc');diz('Carregando…');le(false);
 }
 function atuaForm(){
  if(compartilhado){form.hidden=true;$('mrgSalaSomente').hidden=true;anterior.hidden=true;fluxo.hidden=true;return;}
  form.hidden=!podeEnviar;
  $('mrgSalaSomente').hidden=podeEnviar;
  $('mrgSalaCancela').hidden=editando===null;
  $('mrgSalaPublicar').textContent=editando===null?'Enviar':'Salvar';window.mrgChatComposer?.refresh();
 }
 async function leAntigo(mais=false){
  if(!atual||!ativo)return;
  if(atual.tipo==='atendimento'&&atual.caixa){await atCaixa();return;}
  const g=atual, etapa=scope, num=++resposta, args={sala:g.id};
  if(mais){const id=(antigas[0]||pagina[0])?.id;if(!id)return;args.antes=id;}
  try{
   const rows=g.tipo==='atendimento'?await atApi('ler',{associado:g.id,antes:args.antes}):await ops('ler',args);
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
     if(g.tipo!=='atendimento'&&!m.apagada&&(chefe||podeEnviar&&m.minha)){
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
 let leituraOcupada=false;
 async function le(){
  if(!compartilhado)return leAntigo();
  if(!atual||!ativo||leituraOcupada)return;
  if(atual.tipo==='atendimento'&&atual.caixa){await atCaixa();return;}
  const g=atual,v=version, s=scope;
  leituraOcupada=true;
  try{
   const data=await rpc('ler',scopeData());
   if(atual!==g||v!==version||s!==scope||!ativo)return;
   window.mrgSalasRender(data);
   if(status.textContent==='Carregando…'||status.textContent==='Não foi possível atualizar a conversa. Tentando novamente.')diz('');
  }catch(e){
   if(atual!==g||v!==version||s!==scope)return;
   window.mrgSalasClear();
   if(e?.code==='42501'){apagarTela();switchTo('lista',false);say(error(e));tocado=0;descobre(true);}
   else diz('Não foi possível atualizar a conversa. Tentando novamente.');
  }finally{leituraOcupada=false;}
 }
 $('mrgSalaCancela').onclick=()=>{editando=null;campo.value='';atuaForm();};
 anterior.onclick=()=>compartilhado?undefined:leAntigo(true);
 form.onsubmit=async(e)=>{
  e.preventDefault();const g=atual, msg=campo.value.trim(), id=editando;
  if(!g||!msg||ocupada||!podeEnviar)return;
  const b=$('mrgSalaPublicar');ocupada=true;b.disabled=true;
  try{
   if(g.tipo==='atendimento'){await atApi('enviar',{associado:g.id,texto:msg});}
   else await ops(id===null?'enviar':'editar',{sala:g.id,id,texto:msg});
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
 window.mrgSalasContext=()=>atual&&!(atual.tipo==='atendimento'&&atual.caixa)?atual.tipo==='atendimento'?{sala_tipo:'atendimento',associado:atual.id}:{sala_tipo:'sala',sala:atual.id}:{};
 window.mrgSalasUsaFio=()=>compartilhado&&!!atual&&!(atual.tipo==='atendimento'&&atual.caixa);
 window.mrgSalasEditavel=()=>compartilhado&&!!atual&&atual.tipo!=='atendimento'&&atual.id!=='df902bbc-2fdf-4938-b598-c8785f51c5bc';
 window.mrgDestinoConvite=id=>salas.some(g=>g.id===id&&g.tipo==='convite');
 window.mrgSalasGerente=()=>atual?.id!=='df902bbc-2fdf-4938-b598-c8785f51c5bc'&&(chefe||!!atual?.moderador);
 window.mrgSalasNav=atualizaNav;
 window.mrgSalasReset=()=>{limparEquipe();painel.open=false;busca.value='';busca.hidden=true;rosterClear('mrgGeralR',true);salas=[];chefe=false;tocado=0;apagarTela();lista.replaceChildren();sala.hidden=true;};
 window.mrgSalasTick=(forcar)=>{
  if(canal==='privado-grupo')return !ocupada&&document.visibilityState==='visible'?le(false):undefined;
  if(canal==='lista')return descobre(false);
 };
 atualizaNav();
 if(ativo)descobre(true);
})();

