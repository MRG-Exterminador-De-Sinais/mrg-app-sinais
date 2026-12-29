import {resolve4} from 'node:dns/promises'
import http from 'node:http'
import https from 'node:https'
import {isIPv4} from 'node:net'
const cache=new Map(),limits=new Map()
function allowed(ip){
 if(!isIPv4(ip))return false
 const [a,b,c]=ip.split('.').map(Number)
 return a>0&&a<224&&![10,127].includes(a)&&!(a===100&&b>=64&&b<=127)&&
 !(a===169&&b===254)&&!(a===172&&b>=16&&b<=31)&&
 !(a===192&&(b===168||b===0||b===88))&&!(a===198&&(b===18||b===19||b===51))&&
 !(a===203&&b===0&&c===113)&&ip!=='168.63.129.16'
}
function check(u){
 if(!['http:','https:'].includes(u.protocol)||u.port||u.username||u.password||u.href.length>2048||
 !/^[a-z0-9.-]+\.[a-z]{2,63}$/i.test(u.hostname)||/\.(local|localhost|internal|home|lan|onion)$/i.test(u.hostname)||
 /token|signature|password|secret|unsubscribe|logout|magiclink|reset.password|[?&](key|code|auth|sig)=/i.test(decodeURIComponent(u.href)))throw Error()
}
async function read(u,image=false,hops=0,signal=AbortSignal.timeout(4500)){
 check(u)
 const ips=await resolve4(u.hostname)
 if(!ips.length||!ips.every(allowed)||signal.aborted)throw Error()
 const client=u.protocol==='https:'?https:http
 return new Promise((ok,bad)=>{
 const req=client.get(u,{signal,agent:false,family:4,lookup:(_,opt,cb)=>cb(null,ips[0],4),
 headers:{'User-Agent':'MRG-LinkPreview/1.0',Accept:image?'image/jpeg,image/png,image/webp':'text/html','Accept-Encoding':'identity'}},r=>{
 r.on('error',bad)
 try{
 if([301,302,303,307,308].includes(r.statusCode)&&hops<4&&r.headers.location){
 const to=new URL(r.headers.location,u)
 if(u.protocol==='https:'&&to.protocol!=='https:')throw Error()
 ok(read(to,image,hops+1,signal));r.destroy();return
 }
 const type=r.headers['content-type']?.split(';')[0].trim().toLowerCase()
 if(r.statusCode!==200||!(image?['image/png','image/webp','image/jpeg']:['text/html','application/xhtml+xml']).includes(type))throw Error()
 let n=0;const parts=[],max=image?650000:260000
 r.on('data',buf=>{
 n+=buf.length
 if(n>max){if(image)bad(Error());else ok({u,buf:Buffer.concat(parts)});r.destroy();return}
 parts.push(buf)
 })
 r.on('end',()=>ok({u,type,buf:Buffer.concat(parts)}))
 }catch(e){bad(e);r.destroy()}
 })
 req.on('error',bad)
 })
}
function meta(html){
 const fields=new Map()
 const decode=s=>(s||'').replace(/&(amp|quot|apos|lt|gt|nbsp|#\d{1,7}|#x[\da-f]{1,6});/gi,(_,k)=>{
 if(k[0]!=='#')return ({amp:'&',quot:'"',apos:"'",lt:'<',gt:'>',nbsp:' '})[k.toLowerCase()]
 const n=k[1].toLowerCase()==='x'?parseInt(k.slice(2),16):Number(k.slice(1))
 return n>0&&n<=1114111?String.fromCodePoint(n):''
 }).replace(/\s+/g,' ').trim()
 const head=html.split(/<\/head\s*>/i)[0]
 for(const m of head.matchAll(/<meta\b[^>]{1,4096}>/gi)){
 const attrs=new Map()
 for(const a of m[0].matchAll(/\s(property|name|content)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/gi))attrs.set(a[1].toLowerCase(),a[2]??a[3]??a[4])
 const key=(attrs.get('property')||attrs.get('name')||'').toLowerCase()
 if(key&&!fields.has(key))fields.set(key,decode(attrs.get('content')))
 }
 const get=k=>fields.get('og:'+k)||fields.get('twitter:'+k)||''
 return {title:(get('title')||decode(head.match(/<title[^>]*>([^<]+)/i)?.[1])).slice(0,160),
 description:(get('description')||fields.get('description')||'').slice(0,320),image:fields.get('og:image:secure_url')||get('image')||fields.get('og:image:url')}
}
async function preview(u){
 const page=await read(u),m=meta(page.buf.toString('utf8'))
 let image=''
 if(m.image)try{
 const r=await read(new URL(m.image,page.u),true)
 const h=r.buf.subarray(0,12).toString('hex')
 if((r.type==='image/png'&&h.startsWith('89504e470d0a1a0a'))||(r.type==='image/jpeg'&&h.startsWith('ffd8ff'))||(r.type==='image/webp'&&/^52494646.{8}57454250/.test(h)))image='data:'+r.type+';base64,'+r.buf.toString('base64')
 }catch{}
 return {title:m.title,description:m.description,image}
}
export default async function handler(req,res){
 res.setHeader('Cache-Control','private, no-store')
 const key=process.env.SUPABASE_PUBLISHABLE_KEY,auth=req.headers.authorization
 if(req.method!=='POST'||!key||!auth?.startsWith('Bearer ')||!req.headers['content-type']?.startsWith('application/json'))return res.status(403).end()
 try{
 const u=new URL(req.body.url);u.hash='';check(u)
 const user=await fetch('https://bflptqejltvwfjhixwpj.supabase.co/auth/v1/user',{headers:{apikey:key,Authorization:auth},redirect:'error',signal:AbortSignal.timeout(3500)})
 if(!user.ok)return res.status(403).end()
 const {id}=await user.json()
 if(!id)return res.status(403).end()
 const now=Date.now()
 for(const [k,v] of limits)if(v.until<=now)limits.delete(k)
 if(!limits.has(id))limits.set(id,{n:0,until:now+60000})
 if(++limits.get(id).n>30)return res.status(429).end()
 if(!(cache.get(u.href)?.until>now)){
 if(cache.size>=24)cache.delete(cache.keys().next().value)
 cache.set(u.href,{until:now+900000,result:preview(u).catch(()=>({}))})
 }
 return res.status(200).json(await cache.get(u.href).result)
 }catch{return res.status(204).end()}
}
