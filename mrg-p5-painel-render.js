/* P5 renderer: source is only the restricted Boom publication returned by the MRG endpoint.
   No calculations of the Analista are replicated or invented. */
(function(){
'use strict';
const node=(tag,cl,txt)=>{const n=document.createElement(tag);if(cl)n.className=cl;if(txt!=null)n.textContent=String(txt);return n};
const txt=v=>v==null||v===''?'—':String(v);
const pct=v=>{if(v==null||v==='')return '—';const n=Number(String(v).replace('%','').replace(',','.'));return Number.isFinite(n)?Math.round(n>=0&&n<=1?n*100:n)+'%':'—'};
const mult=v=>{if(v==null||v==='')return '—';return /x$/i.test(String(v))?String(v):String(v)+'x'};
function section(title,rows,cls=''){
 const panel=node('section','p2-panel '+cls);panel.append(node('div','p2-panel-title',title));
 for(const [label,value] of rows){const line=node('div','p2-line');line.append(node('span','',label),node('b','',txt(value)));panel.append(line);}
 return panel;
}
function render(targets,leitura){
 const [left,right]=targets;if(!left||!right)return;
 left.replaceChildren();right.replaceChildren();
 if(!leitura){left.append(section('LEITURA PUBLICADA',[['Status','Aguardando publicação do Analista']]));return}
 const s=leitura,c=s.convergencia||{},conv=[c.alvo,pct(c.score)!=='—'?pct(c.score):null,c.total_fontes?txt(c.fontes)+'/'+txt(c.total_fontes)+' FONTES':null,c.nivel].filter(Boolean).join(' · ')||'—';
 left.append(section('LEITURA PUBLICADA DO ANALISTA',[['Classificação',s.tipo_publicado],['Confiança publicada',pct(s.confianca_publicada)]],'p2-mainpred'),
  section('MAPA PUBLICADO',[['Classificação',s.tipo_publicado],['Alternativa',s.alternativa_publicada],['Força da alternativa',pct(s.alternativa_forca)],['Convergência',conv]],'p2-mapa-prospectivo'),
  section('HIPÓTESES PUBLICADAS',Object.entries(s.hipoteses||{}).map(([k,v])=>[k,pct(v)]),'p2-hipoteses-curto-prazo'));
 const time=s.gerado_em||s.atualizado_em;
 right.append(section('LEITURA PUBLICADA',[['Última vela',mult(s.ultima)],['Convicção',pct(s.conviccao)],['Exato · 30',pct(s.exato_pct)],['Família · 30',pct(s.familia_pct)],['Atualização',time?new Date(time).toLocaleTimeString('pt-BR',{timeZone:'America/Sao_Paulo',hour12:false}):'—']],'p2-leitura-publicada'));
}
window.MRG_P5_RENDER={render};
})();
