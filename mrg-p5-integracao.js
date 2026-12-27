/* Candidato de integração visual no DOM da P4; somente ambiente isolado.
   O adaptador não modifica login, URLs, autorização do provedor ou montagem nativa. */
function criarContornoP4P5({root=document, plataforma, montarEstudos, verificarPainel, pararPro, iniciarPro, limparPro}){
  const q=s=>root.querySelector(s);
  const slot=q('#p3AviatorSlot');
  if(!slot)throw Error('Slot original da P4 não encontrado');
  const elemento=plataforma==='ANDROID'?q('#mrgA5Panel .a5-analyst-frame'):q('#mrgPagina3 .p3-center-real');
  if(!elemento)throw Error('Contorno original indisponível');
  const areas=plataforma==='ANDROID'?[elemento,q('#mrgA5Panel .a5-signals'),q('#mrgA5Panel .a5-stats')]:
    [q('#mrgPagina3 .p3-left-real'),q('#mrgPagina3 .p3-norte-horizontal'),q('#mrgPagina3 .p3-right-real'),q('#mrgPagina3 .p3-history')];
  if(areas.some(a=>!a||a.contains(slot)))throw Error('Área inválida ou contém o slot');
  let modo='P4',rev=0, abort=null, estados=[];
  function restaurar(){
    for(const e of estados){e.layer.remove();for(const item of e.children){item.node.style.visibility=item.visibility;item.node.style.display=item.display;item.node.inert=item.inert;item.aria===null?item.node.removeAttribute('aria-hidden'):item.node.setAttribute('aria-hidden',item.aria)}e.node.style.position=e.position;e.node.style.overflow=e.overflow;e.node.style.display=e.display;}
    estados=[];
  }
  function esconder(){
    for(const [i,node] of areas.entries()){
      const children=[...node.children].map(node=>({node,visibility:node.style.visibility,display:node.style.display,inert:node.inert,aria:node.getAttribute('aria-hidden')}));
      const layer=root.createElement('div');layer.className='mrg-p5-estudo-local';layer.style.cssText='position:relative;min-width:0;overflow:visible;';layer.setAttribute('aria-label','P5 Free — Estudos Aposta Boom');
      estados.push({node,children,layer,position:node.style.position,overflow:node.style.overflow,display:node.style.display});
      if(root.defaultView.getComputedStyle(node).position==='static')node.style.position='relative';
      for(const e of children){e.node.style.visibility='hidden';e.node.style.display='none';e.node.inert=true;e.node.setAttribute('aria-hidden','true')}
      if(plataforma!=='ANDROID'&&i===3){const lay=q('#mrgPagina3 .p3-layout-real');if(lay?.parentNode)lay.parentNode.insertBefore(layer,lay.nextSibling);else node.append(layer);node.style.display='none';layer.classList.add('p5-history-host')}else{node.append(layer);if((plataforma!=='ANDROID'&&i===1)||(plataforma==='ANDROID'&&i>0))node.style.display='none';}
    }
  }
  async function alternar(destino){
    if(!['P4','P5'].includes(destino))return false;
    const r=++rev;abort?.abort();abort=new AbortController();const signal=abort.signal;
    // Não iniciar conteúdo PRO até que o servidor confirme o plano. Não remonta o slot.
    await pararPro();if(signal.aborted||r!==rev)return false;limparPro();restaurar();modo=null;
    esconder();
    try{
      const contrato=await verificarPainel(signal);
      if(signal.aborted||r!==rev)return false;
      if(contrato?.bloqueado!==false||contrato.pagina_1!==true||contrato[destino==='P5'?'pagina_2':'pagina_4']!==true)return false;
      if(destino==='P4'&&contrato.pagina_3!==true)return false;
      if(destino==='P5'){
        const render=await montarEstudos(signal);
        if(signal.aborted||r!==rev)return false;
        if(typeof render!=='function')throw Error('Estudos não disponíveis');
        render(estados.map(e=>e.layer));
      }else{
        await iniciarPro(signal);
        if(signal.aborted||r!==rev)return false;
        restaurar();
      }
      modo=destino;return true;
    }catch(e){if(r===rev){limparPro();if(!estados.length)esconder()}return false;}
  }
  return {alternar,get modo(){return modo;}};
}

/* Controller de sessão P5 para encaixe no contorno nativo existente.
   Não concede acesso ao jogo, não chama o provedor, nem monta/reabre WebViews.
   Usa a mesma conta/sessão do MRG e o contrato P2, com autenticação do servidor. */
function criarSessaoP5Nativa({db, storage, plataforma, agora=()=>Date.now(), prazoHeartbeat=30000,admissaoInterna=false}){
 let sessaoFree=null,dono=null,rev=0,heartbeat=0,active=false,fila=Promise.resolve();
 const chave='mrg_session_token_unica';
 const rpc=async(n,args={})=>{const {data,error}=await db.rpc(n,args);if(error)throw error;return Array.isArray(data)?data[0]:data;};
 function serializar(fn){const result=fila.then(fn,fn);fila=result.catch(()=>{});return result;}
 async function encerrarFree(){if(admissaoInterna)try{await rpc('mrg_p5_sessao_painel_encerrar_v1')}catch(e){}const id=sessaoFree;sessaoFree=null;heartbeat=0;if(id)await rpc('mrg_encerrar_sessao_free',{p_sessao_id:id});}
 function negado(){return Object.assign(Error('Acesso P5 indisponível'),{code:'42501'});}
 async function validar(){
  const [{data:auth,error:e1},{data:user,error:e2}]=await Promise.all([db.auth.getSession(),db.auth.getUser()]);
  const email=user?.user?.email,token=storage.getItem(chave);
  if(e1||e2||!email||!token||auth?.session?.user?.email!==email)throw negado();
  const {data:r,error}=await db.from('sessoes_ativas').select('session_token,ativo').eq('email',email).maybeSingle();
  if(error||r?.ativo!==true||r.session_token!==token)throw negado();
  if(dono&&(dono.email!==email||dono.token!==token))throw negado();
  const c=await rpc('obter_acesso_mrg');
  if(c?.pagina_1!==true||c?.pagina_2!==true||c?.bloqueado!==false)throw negado();
  return {email,token,contrato:c};
 }
 async function lerInterno(g,filtro,limite){
  try{
   const p=await validar();if(g!==rev)throw negado();
   dono={email:p.email,token:p.token};
   const cortesia=p.contrato.regime_free===true&&p.contrato.cortesia_inicial?.concedida===true;
   if(!cortesia&&sessaoFree)await encerrarFree();
   if(cortesia&&!sessaoFree){
    const d=await rpc('mrg_iniciar_sessao_free',{p_plataforma:plataforma});
    if(!d?.permitido||!d?.sessao_id)throw negado();
    sessaoFree=d.sessao_id;heartbeat=agora();
   }
   if(g!==rev)throw negado();
   if(cortesia&&agora()-heartbeat>=prazoHeartbeat){
    const d=await rpc('mrg_heartbeat_sessao_free',{p_sessao_id:sessaoFree});
    if(!d?.permitido)throw negado();
    heartbeat=agora();
   }
   const dados=await rpc('mrg_p5_painel_v2',{p_filtro:filtro,p_limite:limite,p_sessao:sessaoFree,p_token:p.token});
   if(g!==rev)throw negado();
   if(admissaoInterna&&await rpc('mrg_p5_sessao_painel_v1',{p_token:p.token,p_sessao:sessaoFree})!==true)throw negado();
   if(g!==rev)throw negado();
   active=true;return {contrato:p.contrato,dados};
  }catch(e){active=false;try{await encerrarFree()}finally{dono=null}throw e;}
 }
 function ler(filtro='TODAS',limite=50){
  const g=rev;
  return serializar(()=>{if(g!==rev)throw negado();return lerInterno(g,filtro,limite)});
 }
 function sair(){rev++;active=false;return serializar(async()=>{try{await encerrarFree()}finally{dono=null}});}
 return {ler,sair,get ativa(){return active;}};
}

window.MRG_P5_LAB={criarContornoP4P5,criarSessaoP5Nativa};
