import { AccessToken, RoomServiceClient, TrackSource } from 'livekit-server-sdk';

const uuid=/^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i;
const viewerSources=[TrackSource.MICROPHONE,TrackSource.CAMERA];
const hostSources=[...viewerSources,TrackSource.SCREEN_SHARE,TrackSource.SCREEN_SHARE_AUDIO];
export default async function handler(req,res){
 res.setHeader('Cache-Control','private, no-store');
 const fail=(status,error)=>res.status(status).json({error});
 const env=process.env;
 if(req.method!=='POST')return fail(405,'Use POST');
 if(env.MRG_LAB_ENABLED!=='1')return fail(404,'Piloto desativado');
 const origin=req.headers.origin;
 if(!env.MRG_LAB_PROJECT||env.MRG_LAB_PROJECT!==env.VERCEL_PROJECT_ID||env.VERCEL_ENV!=='preview'||env.VERCEL_GIT_COMMIT_REF!=='lab-live-7421af98'||!env.VERCEL_URL||
    origin!=='https://'+env.VERCEL_URL)return fail(403,'Fora da prévia');
 const {MRG_LAB_LIVEKIT_URL:url,MRG_LAB_LIVEKIT_API_KEY:key,MRG_LAB_LIVEKIT_API_SECRET:secret}=env;
 const max=3,end=Date.parse(env.MRG_LAB_END),now=Date.now();
 const codes=(env.MRG_LAB_CODES||'').split(',');
 if(!/^wss:\/\/[a-z0-9-]+\.livekit\.cloud$/.test(url)||!key||!secret||!Number.isFinite(end)||end<=now||
   end-now>1800000||codes.length!==3||new Set(codes).size!==3||codes.some(c=>!/^[A-Za-z0-9_-]{43}$/.test(c)))return fail(503,'Teste indisponível');
 const i=codes.findIndex(c=>'Bearer '+c===req.headers.authorization);
 if(i<0)return fail(401,'Convite necessário');
 const {acao,codigo,alvo,pedir}=req.body||{};
 const id=n=>'7421af98-0000-4000-8000-00000000000'+n;
 const host=i===0,room='lab-'+env.VERCEL_URL+'-'+end;
 const api=new RoomServiceClient(url.replace('wss:','https:'),key,secret);
 const s={id:id(i),codigo:id(9),apresentador:host,gestor:host,nome:['PC teste','Celular A','Celular B'][i],
  aberta:true,chat:false,publico:'livre',titulo:'Teste de mídia',inicio:new Date(end-1800000).toISOString(),
  fim:new Date(end).toISOString(),agora:new Date(now).toISOString()};
 try{
  if(acao!=='ler'&&codigo!==s.codigo)return fail(403,'Sala inválida');
  if(acao==='mao'&&!host&&typeof pedir==='boolean'){
   await api.updateParticipant(room,s.id,{metadata:pedir?'mao':'baixada'});
   return res.status(200).json({ok:true});
  }
  if(host&&['ler','revisar','liberar'].includes(acao)){
   const users=(await api.listRooms([room])).length?await api.listParticipants(room):[];
   s.autorizados=[1,2].map(n=>({id:id(n),mao:users.some(x=>x.identity===id(n)&&x.metadata==='mao')}));
  }
  if(acao==='ler')return res.status(200).json(s);
  if(!['entrar','liberar','silenciar','silenciarTodos','revisar','encerrar'].includes(acao))return fail(400,'Ação inválida');
  if(acao!=='entrar'&&!host)return fail(403,'Apenas o apresentador');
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
    await Promise.all(selected.map(x=>api.updateParticipant(room,x.identity,{permission:{
     canSubscribe:true,canPublish:grant,canPublishSources:grant?viewerSources:[],canPublishData:false,canUpdateMetadata:false
    }})));
    if(grant)await api.updateParticipant(room,alvo,{metadata:'baixada'});
   }
  }
  return res.status(200).json({ok:true});
 }catch{return fail(503,'Não foi possível comunicar com a sala');}
}
