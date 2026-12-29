// Deno/Supabase Edge Runtime. Deploy with verify_jwt=false: dispatch uses a short one-time wake token checked by a service-role-only RPC.
import webpush from "npm:web-push@3.6.7";
const url = Deno.env.get("SUPABASE_URL") || "";
const role = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const headers = {"Content-Type":"application/json", apikey: role, Authorization: "Bearer " + role};
const endpointAllowed = (value: string) => {
  try {
    const u = new URL(value);
    return u.protocol === "https:" && !u.username && !u.password && !u.port && u.pathname !== "/" && (
      u.hostname === "fcm.googleapis.com" || u.hostname === "updates.push.services.mozilla.com" ||
      u.hostname === "push.apple.com" || u.hostname.endsWith(".push.apple.com"));
  } catch { return false; }
};
async function rpc(acao: string, segredo: string, p: object = {}) {
  const r = await fetch(url + "/rest/v1/rpc/mrg_comunidade_push_worker",{
    method:"POST",headers,body:JSON.stringify({p_acao:acao,p_segredo:segredo,p})
  });
  if (!r.ok) throw Error("RPC " + r.status);
  return r.json();
}
type Job = {id:string;lease:string;endpoint:string;chave:string;codigo:string;contagem:number;recibo_perfil?:string;recibo_sessao?:string;recibo_ids?:string[]};
// Delivery receipts are capabilities scoped to the exact recipient, session and unread queue snapshot.
// They cannot acknowledge reading, forge an unrelated message, or contain a service key.
const ackHeaders = {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"content-type","Cache-Control":"no-store"};
const enc = new TextEncoder();
const b64url = (b: Uint8Array) => btoa(String.fromCharCode(...b)).replace(/\+/g,"-").replace(/\//g,"_").replace(/=+$/,"");
function unb64(s:string) { return Uint8Array.from(atob(s.replace(/-/g,"+").replace(/_/g,"/")),c=>c.charCodeAt(0)); }
const uuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;
const validIds = (ids:unknown):ids is string[] => Array.isArray(ids)&&ids.length>0&&ids.length<=99&&ids.every(id=>typeof id==="string"&&/^[1-9][0-9]{0,18}$/.test(id));
let receiptKey:Promise<CryptoKey>|undefined;
function key(){return receiptKey??=(async()=>crypto.subtle.importKey("raw",await crypto.subtle.digest("SHA-256",enc.encode("mrg-entrega-r27:"+role)),{name:"HMAC",hash:"SHA-256"},false,["sign","verify"]))();}
async function receiptToken(job:Job){
  if(!uuid.test(job.recibo_perfil||"")||!uuid.test(job.recibo_sessao||"")||!validIds(job.recibo_ids))return undefined;
  const body=b64url(enc.encode(JSON.stringify({p:job.recibo_perfil,s:job.recibo_sessao,q:job.recibo_ids,e:Date.now()+15*60*1000})));
  const sig=await crypto.subtle.sign("HMAC",await key(),enc.encode("mrg-entrega-r27."+body));
  return body+"."+b64url(new Uint8Array(sig));
}
async function handleAck(req:Request){
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:ackHeaders});
  if(req.method!=="POST")return new Response(null,{status:405,headers:ackHeaders});
  if(!url||!role)return new Response(null,{status:503,headers:ackHeaders});
  try{
    if(Number(req.headers.get("content-length")||0)>8192)return new Response(null,{status:413,headers:ackHeaders});
    const token=(await req.text()).trim();
    if(token.length>8192||!(/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]{43}$/).test(token))return new Response(null,{status:401,headers:ackHeaders});
    const [body,sig]=token.split(".");
    if(!await crypto.subtle.verify("HMAC",await key(),unb64(sig),enc.encode("mrg-entrega-r27."+body)))return new Response(null,{status:401,headers:ackHeaders});
    const ack=JSON.parse(new TextDecoder().decode(unb64(body)));
    if(!uuid.test(ack.p)||!uuid.test(ack.s)||!validIds(ack.q)||!Number.isSafeInteger(ack.e)||ack.e<Date.now()||ack.e>Date.now()+16*60*1000)return new Response(null,{status:401,headers:ackHeaders});
    const r=await fetch(url+"/rest/v1/rpc/mrg_comunidade_entrega_push_r27",{method:"POST",headers,body:JSON.stringify({p_perfil:ack.p,p_sessao:ack.s,p_ids:ack.q})});
    return new Response(null,{status:r.ok?204:503,headers:ackHeaders});
  }catch{return new Response(null,{status:503,headers:ackHeaders});}
}

Deno.serve(async (req) => {
  if(new URL(req.url).searchParams.get("entrega")==="1")return handleAck(req);
  if (req.method !== "POST") return new Response(null,{status:405,headers:{Allow:"POST"}});
  const segredo = req.headers.get("x-mrg-dispatch") || "";
  if (!/^[a-f0-9]{64}$/.test(segredo)) return new Response(null,{status:401});
  if (!url || !role) return new Response(null,{status:503});
  let cfg;
  try { cfg = await rpc("obter",segredo); }
  catch (e) { return new Response(null,{status:e instanceof Error&&e.message==="RPC 400"?401:503}); }
  if (!cfg.publicKey || !cfg.privateKey || !Array.isArray(cfg.lotes)) return new Response(null,{status:204});
  const vapidDetails = {subject:"https://mrg-app-sinais.vercel.app/comunidade.html",publicKey:cfg.publicKey,privateKey:cfg.privateKey};
  const jobs = (cfg.lotes as Job[]).slice(0,16);
  const results = await Promise.allSettled(jobs.map(async job => {
    let status = "tentar";
    if (!endpointAllowed(job.endpoint)) status = "remover";
    else {
      try {
        await webpush.sendNotification(
          {endpoint:job.endpoint,keys:{p256dh:job.chave,auth:job.codigo}},
          JSON.stringify({unread:Math.min(99,Math.max(1,Number(job.contagem)||1)),entrega:await receiptToken(job).catch(()=>undefined)}),
          {vapidDetails,TTL:new URL(job.endpoint).hostname==="fcm.googleapis.com"?600:120,urgency:(new URL(job.endpoint).hostname==="fcm.googleapis.com"||new URL(job.endpoint).hostname.endsWith("push.apple.com"))?"high":"normal",...(new URL(job.endpoint).hostname.endsWith("push.apple.com")?{}:{topic:"MRGComunidade"}),timeout:7000});
        status = "sucesso";
      } catch(e) {
        const code = Number((e as {statusCode?:number})?.statusCode);
        const host = new URL(job.endpoint).hostname;
        let reason = "unknown";
        try {
          const parsed = JSON.parse(String((e as {body?:string})?.body || "{}"));
          const raw = String(parsed.reason || "");
          if (/^[A-Za-z][A-Za-z0-9_-]{1,60}$/.test(raw)) reason = raw;
        } catch {}
        console.warn("[MRG push] provider="+(host.endsWith("push.apple.com")?"apple":host==="fcm.googleapis.com"?"google":"mozilla")+" status="+(Number.isFinite(code)?code:"network")+" reason="+reason);
        if (code===404 || code===410) status="remover";
      }
    }
    await rpc("finalizar","",{id:job.id,lease:job.lease,endpoint:job.endpoint,status});
  }));
  return new Response(null,{status:results.some(r=>r.status==="rejected")?503:204});
});
