import { AccessToken, RoomServiceClient, TrackSource } from 'livekit-server-sdk';

const uuid=/^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i;
const viewerSources=[TrackSource.MICROPHONE,TrackSource.CAMERA];
const hostSources=[...viewerSources,TrackSource.SCREEN_SHARE,TrackSource.SCREEN_SHARE_AUDIO];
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
 const {acao,codigo,alvo}=req.body||{};
 if(!uuid.test(codigo)||!['entrar','liberar','silenciar','silenciarTodos','revisar','encerrar'].includes(acao))return fail(400,'Ação inválida');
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
   const rooms=await api.listRooms([room]);
   if(!rooms.length){
    if(!host)return fail(409,'Aguardando o apresentador');
    await api.createRoom({name:room,maxParticipants:max,emptyTimeout:60,departureTimeout:15});
   }else if(rooms[0].maxParticipants!==max)return fail(409,'Limite da sala divergente');
   const token=new AccessToken(key,secret,{identity:s.id,name:String(s.nome||'Associado').slice(0,48),ttl:Math.min(90,Math.max(1,Math.floor((Date.parse(s.fim)-Date.now())/1000)))});
   token.addGrant({room,roomJoin:true,canSubscribe:true,canPublish:host,canPublishData:false,canUpdateOwnMetadata:false,...(host?{canPublishSources:hostSources}:{})});
   return res.status(200).json({url,token:await token.toJwt()});
  }
  if(acao==='encerrar'){
   if((await api.listRooms([room])).length)await api.deleteRoom(room);
   if(!await rpc('encerrar',{codigo}))return fail(409,'Confira o encerramento');
  }else{
   const online=(await api.listParticipants(room)).filter(x=>x.identity!==s.id);
   const allowed=new Map((s.autorizados||[]).map(x=>[x.id,x]));
   if(acao==='revisar'){
    for(const x of online)if(!allowed.has(x.identity))await api.removeParticipant(room,x.identity);
   }else{
    const grant=acao==='liberar';
    const selected=acao==='silenciarTodos'?online:online.filter(x=>x.identity===alvo);
    if(acao!=='silenciarTodos'&&(!selected.length||!uuid.test(alvo)))return fail(400,'Participante indisponível');
    if(grant&&!allowed.get(alvo)?.mao)return fail(403,'Aguarde o pedido de palavra');
    const rights=publish=>({permission:{
     canSubscribe:true,canPublish:publish,canPublishSources:publish?viewerSources:[],canPublishData:false,canUpdateMetadata:false
    }});
    await Promise.all(selected.map(async x=>{
     const result=await api.updateParticipant(room,x.identity,rights(grant));
     const p=result?.permission, sources=p?.canPublishSources||[];
     const valid=result?.identity===x.identity&&p?.canPublish===grant&&(!grant||
      (p.canSubscribe&&!p.canPublishData&&!p.canUpdateMetadata&&sources.length===viewerSources.length&&viewerSources.every(t=>sources.includes(t))));
     if(!valid){
      if(grant)await api.updateParticipant(room,x.identity,rights(false));
      throw Error('Permissão não confirmada');
     }
    }));
    if(grant)await rpc('atender',{codigo,alvo});
   }
  }
  return res.status(200).json({ok:true});
 }catch{return fail(503,'Não foi possível comunicar com a sala');}
}
