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
type Job = {id:string;lease:string;endpoint:string;chave:string;codigo:string;contagem:number};
Deno.serve(async (req) => {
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
          JSON.stringify({unread:Math.min(99,Math.max(1,Number(job.contagem)||1))}),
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
