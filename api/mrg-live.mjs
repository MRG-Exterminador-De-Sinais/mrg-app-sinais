import { AccessToken, RoomServiceClient, TrackSource } from 'livekit-server-sdk';

const uuid=/^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i;
const viewerSources=[TrackSource.MICROPHONE,TrackSource.CAMERA];
const hostSources=[...viewerSources,TrackSource.SCREEN_SHARE,TrackSource.SCREEN_SHARE_AUDIO];
const policyKey='mrgMediaV1';
const policyFor=(mic=false,cam=false)=>({mic,cam,individual:{}});
function metadataOf(room){try{const v=JSON.parse(room?.metadata||'{}');return v&&typeof v==='object'&&!Array.isArray(v)?v:{}}catch{return {}}}
function policyOf(room){
 const p=metadataOf(room)[policyKey];
 return p&&typeof p.mic==='boolean'&&typeof p.cam==='boolean'&&p.individual&&typeof p.individual==='object'?p:null;
}
const sourcesFor=(p,id)=>{
 const i=p.individual[id]||{};
 return [((i.mic??p.mic)===true)?TrackSource.MICROPHONE:null,((i.cam??p.cam)===true)?TrackSource.CAMERA:null].filter(x=>x!==null);
};
const rights=sources=>({permission:{canSubscribe:true,canPublish:sources.length>0,canPublishSources:sources,canPublishData:false,canUpdateMetadata:false}});
const matches=(p,sources)=>!!p&&p.canPublish===(sources.length>0)&&p.canSubscribe&&!p.canPublishData&&!p.canUpdateMetadata&&
 (!sources.length||(p.canPublishSources?.length===sources.length&&sources.every(t=>p.canPublishSources.includes(t))));
const currentSources=x=>x.permission?.canPublish?viewerSources.filter(t=>x.permission.canPublishSources?.includes(t)):[];
async function applyRights(api,room,x,sources){
 const result=matches(x.permission,sources)?x:await api.updateParticipant(room,x.identity,rights(sources));
 if(result?.identity!==x.identity||!matches(result.permission,sources)){
  await api.updateParticipant(room,x.identity,rights([]));
  throw Error('Permissão não confirmada');
 }
 // Também interrompe uma faixa já publicada se o servidor ainda a apresentar.
 for(const t of result.tracks||[]){
  if(viewerSources.includes(t.source)&&!sources.includes(t.source)&&!t.muted&&t.sid){
   try{
    const muted=await api.mutePublishedTrack(room,x.identity,t.sid,true);
    if(!muted?.muted)throw Error('Faixa ainda ativa');
   }catch(err){
    const current=await api.getParticipant(room,x.identity);
    if(current.tracks?.some(track=>track.sid===t.sid&&!track.muted))throw err;
   }
  }
 }
}
async function batch(items,fn){
 for(let i=0;i<items.length;i+=8)await Promise.all(items.slice(i,i+8).map(fn));
}
export default async function handler(req,res){
 res.setHeader('Cache-Control','private, no-store');
 const fail=(status,error)=>res.status(status).json({error});
 const env=process.env;
 if(req.method!=='POST')return fail(405,'Use POST');
 if(env.MRG_LIVE_ENABLED!=='1')return fail(404,'Piloto desativado');
 const origin=req.headers.origin;
 const expected=env.MRG_LIVE_ORIGIN;
 const rejectOrigin=()=>fail(403,'Origem indisponível');
 if(!expected||!/^https:\/\//.test(expected))return rejectOrigin();
 if(origin!==expected){
  // Só para ausência real. Nunca aceitar null, vazio ou outro domínio.
  if(origin!==undefined||req.headers['sec-fetch-site']!=='same-origin'||
     req.headers['sec-fetch-mode']!=='cors'||req.headers['x-mrg-live']!=='1')return rejectOrigin();
  try{
   const site=new URL(expected),ref=new URL(req.headers.referer);
   if(site.origin!==expected||ref.origin!==expected||ref.protocol!=='https:'||
      req.headers.host!==site.host||ref.username||ref.password)return rejectOrigin();
  }catch{return rejectOrigin()}
 }
 const bearer=req.headers.authorization||'';
 if(!/^Bearer [a-zA-Z0-9._-]{20,6000}$/.test(bearer))return fail(401,'Entre no MRG');
 const {acao,codigo,alvo,midia,permitir}=req.body||{};
 if(!uuid.test(codigo)||!['entrar','liberar','silenciar','silenciarTodos','midia','revisar','encerrar'].includes(acao))return fail(400,'Ação inválida');
 const {LIVEKIT_URL:url,LIVEKIT_API_KEY:key,LIVEKIT_API_SECRET:secret,SUPABASE_PUBLISHABLE_KEY:apikey}=env;
 const max=Number(env.MRG_LIVE_MAX||3);
 if(!/^wss:\/\/[a-z0-9-]+\.livekit\.cloud$/.test(url)||!key||!secret||!apikey||!Number.isInteger(max)||max<2||max>100)return fail(503,'Piloto ainda não configurado');
 try{
  const rpc=async(a,dados={})=>{
   const response=await fetch('https://bflptqejltvwfjhixwpj.supabase.co/rest/v1/rpc/mrg_live_v1',{
    method:'POST',headers:{Authorization:bearer,apikey,'Content-Type':'application/json'},
    body:JSON.stringify({acao:a,dados}),cache:'no-store',signal:AbortSignal.timeout(5500)
   });
   return response.ok?response.json():null;
  };
  const s=await rpc('ler');
  if(!s?.aberta||s.codigo!==codigo||!uuid.test(s.id)||!(Date.parse(s.fim)>Date.now()))return fail(403,'Live indisponível');
  const host=s.apresentador===true;
  if(acao!=='entrar'&&!host)return fail(403,'Apenas o apresentador');
  const room='mrg-'+codigo;
  const api=new RoomServiceClient(url.replace('wss:','https:'),key,secret);
  if(acao==='entrar'){
   let rooms=await api.listRooms([room]);
   if(!rooms.length){
    if(!host)return fail(409,'Aguardando o apresentador');
    rooms=[await api.createRoom({name:room,maxParticipants:max,emptyTimeout:60,departureTimeout:15,metadata:JSON.stringify({[policyKey]:policyFor(true,true)})})];
   }else if(rooms[0].maxParticipants!==max)return fail(409,'Limite da sala divergente');
   const token=new AccessToken(key,secret,{identity:s.id,name:String(s.nome||'Associado').slice(0,48),ttl:Math.min(90,Math.max(1,Math.floor((Date.parse(s.fim)-Date.now())/1000)))});
   const sources=host?hostSources:sourcesFor(policyOf(rooms[0])||policyFor(),s.id);
   token.addGrant({room,roomJoin:true,canSubscribe:true,canPublish:sources.length>0,canPublishData:false,canUpdateOwnMetadata:false,canPublishSources:sources});
   return res.status(200).json({url,token:await token.toJwt()});
  }
  if(acao==='encerrar'){
   if((await api.listRooms([room])).length)await api.deleteRoom(room);
   if(!await rpc('encerrar',{codigo}))return fail(409,'Confira o encerramento');
  }else{
   const online=(await api.listParticipants(room)).filter(x=>x.identity!==s.id);
   const allowed=new Map((s.autorizados||[]).map(x=>[x.id,x]));
   const authorized=online.filter(x=>allowed.has(x.identity));
   const rooms=await api.listRooms([room]);
   if(!rooms.length)return fail(409,'Sala indisponível');
   const actual=rooms[0],existing=policyOf(actual);
   if(acao==='revisar'){
    for(const x of online)if(!allowed.has(x.identity))await api.removeParticipant(room,x.identity);
    // Reaplica as permissões após reconexões e tokens emitidos antes da moderação.
    if(existing)await batch(authorized,x=>applyRights(api,room,x,sourcesFor(existing,x.identity)));
   }else{
    const legacy=acao!=='midia';
    const all=legacy?acao==='silenciarTodos':alvo==='todos';
    const fields=legacy?['mic','cam']:[midia];
    const grant=legacy?acao==='liberar':permitir;
    if(fields.some(f=>f!=='mic'&&f!=='cam')||typeof grant!=='boolean')return fail(400,'Controle inválido');
    if(!all&&(!uuid.test(alvo)||alvo===s.id||!authorized.some(x=>x.identity===alvo)))return fail(400,'Participante indisponível');
    const p=existing||policyFor();
    if(!existing){
     for(const x of authorized){const src=currentSources(x);p.individual[x.identity]={mic:src.includes(TrackSource.MICROPHONE),cam:src.includes(TrackSource.CAMERA)}}
    }
    // A configuração dura somente nesta sala, inclusive para quem entrar novamente.
    for(const f of fields){
     if(all){
      p[f]=grant;
      for(const [id,v] of Object.entries(p.individual)){delete v[f];if(!Object.keys(v).length)delete p.individual[id]}
     }else{
      const v=p.individual[alvo]||{};
      if(p[f]===grant)delete v[f];else v[f]=grant;
      if(Object.keys(v).length)p.individual[alvo]=v;else delete p.individual[alvo];
     }
    }
    const metadata=JSON.stringify({...metadataOf(actual),[policyKey]:p});
    if(metadata.length>16000)return fail(409,'Limite de controles da sala');
    const updated=await api.updateRoomMetadata(room,metadata);
    if(updated?.metadata!==metadata)return fail(503,'Controle não confirmado');
    const selected=all?authorized:authorized.filter(x=>x.identity===alvo);
    await batch(selected,x=>applyRights(api,room,x,sourcesFor(p,x.identity)));
    if(grant&&fields.includes('mic')){
     await batch(selected.filter(x=>allowed.get(x.identity)?.mao),x=>rpc('atender',{codigo,alvo:x.identity}));
    }
   }
  }
  return res.status(200).json({ok:true});
 }catch{return fail(503,'Não foi possível comunicar com a sala');}
}
