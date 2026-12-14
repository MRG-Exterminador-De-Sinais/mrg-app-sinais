/* MRG Radar 15: o servidor entrega a lista integral somente a usuários autorizados. */
(function(){
"use strict";
const LOCK="Projeções Futuras disponíveis somente para assinantes com acesso à P3 PRO.";
const css=".mrg-radar15{font:12px/1.35 Arial,sans-serif;color:#e9edf1;white-space:normal;text-align:left;min-width:0;overflow-wrap:anywhere}.mrg-radar15 *{box-sizing:border-box}.mrg-radar15 h4{font-size:12px;margin:0 0 6px;color:#e9cc87}.mrg-radar15 .r15-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(180px,100%),1fr));gap:7px}.mrg-radar15 .r15-card{min-width:0;border:1px solid #3b4148;background:#111820;padding:8px;border-radius:9px;overflow:hidden}.mrg-radar15 .r15-caption{font-size:10px;letter-spacing:.2px;color:#c1c6ce;display:block;margin-bottom:4px}.mrg-radar15 .r15-score{display:block;font-size:22px;font-weight:900;margin:4px 0}.mrg-radar15 .r15-label{font-size:11px;display:block;font-weight:bold;margin:5px 0}.mrg-radar15 .r15-desc{font-size:11px;line-height:1.35;margin:4px 0}.mrg-radar15 .r15-track{position:relative;height:8px;border-radius:10px;background:linear-gradient(90deg,#ff68af 0%,#f19cb0 30%,#f0c65f 55%,#b3d96a 75%,#4bc77c 100%);margin:9px 5px 5px}.mrg-radar15 .r15-marker{position:absolute;top:-3px;transform:translateX(-50%);width:14px;height:14px;border-radius:50%;background:#fff;border:2px solid #181b1e}.mrg-radar15 .r15-small{display:block;font-size:10px;color:#b8c3cc;margin-top:5px}.mrg-radar15 .r15-observado{display:grid;grid-template-columns:1fr 1fr;gap:4px;margin-top:7px}.mrg-radar15 .r15-kpi{background:#212a33;border-radius:5px;padding:5px;min-width:0}.mrg-radar15 .r15-kpi b{display:block;font-size:13px;color:#f3f4f5}.mrg-radar15 .r15-kpi small{font-size:9px;color:#bcc5cd}.mrg-radar15 .r15-note{margin:7px 0 0;font-size:10px;color:#aeb9c5}.mrg-radar15 .r15-lock{padding:9px;border:1px solid #62522e;border-radius:7px;background:#201b11;color:#f2db9e;font-weight:bold}.mrg-radar15 button.r15-button{display:block;width:100%;margin-top:8px;padding:8px 6px;font-size:11px;font-weight:bold;color:#e9e1c9;background:#22271e;border:1px solid #82724b;border-radius:6px;cursor:pointer}.mrg-radar15 pre.r15-list{white-space:pre-wrap;overflow-wrap:anywhere;word-break:break-word;max-width:100%;font:12px/1.45 Consolas,monospace;margin:8px 0 0;color:#eee;background:#0b1015;border:1px solid #3b4148;padding:8px;border-radius:6px;user-select:text}.mrg-radar15 .r15-stale{color:#f0c65f;font-size:11px;margin:5px 0}.mrg-radar15.r15-compact .r15-grid{grid-template-columns:minmax(0,1fr)}.mrg-radar15.r15-compact .r15-score{font-size:19px}";
function style(){if(!document.getElementById("mrg-radar15-css")){const s=document.createElement("style");s.id="mrg-radar15-css";s.textContent=css;document.head.append(s)}}
const node=(tag,cls,t)=>{const n=document.createElement(tag);if(cls)n.className=cls;if(t!=null)n.textContent=t;return n};
const nfmt=(x,d=2)=>x==null||!Number.isFinite(Number(x))?"—":Number(x).toLocaleString("pt-BR",{minimumFractionDigits:d,maximumFractionDigits:d});
const hora=t=>{const d=new Date(t);return t&&Number.isFinite(+d)?d.toLocaleTimeString("pt-BR",{hour:"2-digit",minute:"2-digit",timeZone:"America/Sao_Paulo"}):"—"};
const range=(a,b)=>hora(a)+" – "+hora(b);
function classe(s){
 if(s==null||!Number.isFinite(Number(s))||Number(s)<0||Number(s)>5)return null;
 const x=Number(s);
 if(x<1.5)return ["#ff68af","PAG DE TETO ELEVADO","Hipótese de velas altas, com períodos prolongados de coleta e maior espaçamento entre rosas."];
 if(x<2.5)return ["#f19cb0","PAG DE TETO ALTO","Possibilidade de tetos altos intercalados com bastante coleta intermediária."];
 if(x<3.5)return ["#f0c65f","PAG DE TETO MODERADO","Hipótese de tetos médios ou altos, alternando momentos de coleta e pagamento."];
 if(x<4.3)return ["#b3d96a","PAG EM NORMALIZAÇÃO","Hipótese de tetos médios e rosas mais regulares, com menos coletas intermediárias."];
 return ["#4bc77c","PAG NORMALIZADO","Hipótese de tetos padrões, menor espaçamento entre rosas e maior regularidade."];
}
function card(title,interval,rec,observado){
 const box=node("section","r15-card");
 box.append(node("span","r15-caption",title+" · "+interval));
 const s=rec?.score,c=classe(s);
 const score=node("b","r15-score",c?nfmt(s)+" / 5":"Sem score");if(c)score.style.color=c[0];box.append(score);
 if(c){const bar=node("div","r15-track"),m=node("i","r15-marker");m.style.left=(Number(s)*20)+"%";bar.append(m);box.append(bar);const label=node("b","r15-label",c[1]);label.style.color=c[0];box.append(label,node("p","r15-desc",c[2]),node("small","r15-small","Cobertura da lista: "+(rec.cobertura??0)+"/15 min · média estimada das referências."));}
 else box.append(node("p","r15-desc","Não há score registrado para este intervalo; sem classificação.")); 
 if(rec?.registrado_em)box.append(node("small","r15-small","Leitura registrada às "+hora(rec.registrado_em)+"."));
 if(observado){
  const v=Number(observado.velas)||0;
  if(v>0){const k=node("div","r15-observado");for(const [a,b] of [["Teto real",nfmt(observado.teto)+"x"],["Rosas ≥10x",String(observado.rosas??0)],["Intermediárias <10x",String(observado.intermediarias??0)],["Velas capturadas",String(v)]]){const p=node("div","r15-kpi");p.append(node("small","",a),node("b","",b));k.append(p)}box.append(k,node("small","r15-small","Observado nos registros disponíveis; não indica resultado financeiro."))}
  else box.append(node("small","r15-small","Sem velas observadas disponíveis para o período anterior."));
 }
 return box;
}
function render(host,data,opt={}){
 if(!host)return;style();host.replaceChildren();
 const root=node("div","mrg-radar15"+(opt.compact?" r15-compact":""));host.append(root);
 if(!data){delete host.dataset.r15List;root.append(node("p","r15-note",opt.erro?"Projeções temporariamente indisponíveis.":"Consultando projeções..."));return}
 if(data.permitido!==true){delete host.dataset.r15List;root.append(node("div","r15-lock",LOCK));return}
 const inicio=new Date(data.inicio),fim=new Date(data.fim),prev=new Date(+inicio-900000);
 root.append(node("h4","","MRG · RADAR DE 15 MINUTOS"));
 const grid=node("div","r15-grid");
 grid.append(card("15 MIN ANTERIORES",range(prev,inicio),data.anterior,data.anterior?.observado),card("JANELA ATUAL · PROJEÇÃO",range(inicio,fim),data.atual,null));
 root.append(grid,node("p","r15-note","Classificação experimental de comportamento, não é probabilidade de ganho nem garantia. Scores não divulgam minutos específicos."));
 if(data.fonte_em){const idade=Date.now()-Date.parse(data.fonte_em);root.append(node("p",idade>300000?"r15-stale":"r15-note","Publicador: "+hora(data.fonte_em)+(idade>300000?" · dados desatualizados":"")));}
 if(data.completo!==true||opt.allowList===false){delete host.dataset.r15List;return}
 const btn=node("button","r15-button",host.dataset.r15List==="1"?"RECOLHER LISTA COMPLETA":"ABRIR LISTA COMPLETA · ACESSO AUTORIZADO");btn.type="button";btn.onclick=()=>{if(host.dataset.r15List==="1")delete host.dataset.r15List;else host.dataset.r15List="1";render(host,data,opt)};root.append(btn);
 if(host.dataset.r15List==="1")root.append(node("pre","r15-list",typeof data.lista==="string"&&data.lista?data.lista:"Aguardando publicação da lista completa."));
}
async function ler(db){const {data,error}=await db.from("mrg_p4_blocos_apostaboom").select("payload,atualizado_em").eq("bloco","projecoes_painel").maybeSingle();if(error)throw error;return data?.payload??null}
window.MRGProjecoes15={ler,render,classe,LOCK};
})();