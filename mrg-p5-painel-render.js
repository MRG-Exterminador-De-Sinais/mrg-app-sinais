/* P5: renderiza somente dados já publicados da Aposta Boom. */
(function(){
'use strict';
const node=(tag,cl,txt)=>{const n=document.createElement(tag);if(cl)n.className=cl;if(txt!=null)n.textContent=String(txt);return n};
const txt=v=>v==null||v===''?'—':String(v);
const pct=v=>{if(v==null||v==='')return '—';const n=Number(String(v).replace('%','').replace(',','.'));return Number.isFinite(n)?Math.round(n>=0&&n<=1?n*100:n)+'%':'—'};
const mult=v=>{if(v==null||v==='')return '—';return /x$/i.test(String(v))?String(v):String(v)+'x'};
function sourceDate(v){const s=String(v||'');return new Date(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?$/.test(s)?s+'-03:00':s)}
function time(v){if(!v)return '—';const d=sourceDate(v);return Number.isFinite(d.getTime())?d.toLocaleTimeString('pt-BR',{timeZone:'America/Sao_Paulo',hour12:false}):'—'}
function panel(title,cls=''){const p=node('section','p2-panel '+cls);p.append(node('div','p2-panel-title',title));return p}
function line(p,label,value){const l=node('div','p2-line');l.append(node('span','',label),node('b','',txt(value)));p.append(l)}
function kpi(label,value){const p=node('div','p2-kpi');p.append(node('span','',label),node('b','',txt(value)));return p}
function norte(dados){
 const p=panel('NORTE DO ANALISTA · ASSERTIVIDADE (ÚLTIMAS 10)','p5-norte-card');
 const u=(Array.isArray(dados)?dados:[]).filter(x=>['ACERTO','PROTECAO','ERRO'].includes(x.resultado)).slice(0,10);
 const a=u.filter(x=>x.resultado==='ACERTO').length,b=u.filter(x=>x.resultado==='PROTECAO').length,e=u.filter(x=>x.resultado==='ERRO').length;
 const n=u.length?Math.round(100*(a+b)/u.length):null;
 const row=node('div','p2-estatistica-linha'),num=node('b','',n==null?'—':n+'%'),last=u[0]?.resultado;
 num.style.color=n==null?'#adbfbd':n<40?'#f0b4bd':n<60?'#f3e27a':n<86?'#a8ea83':'#63dc6f';
 row.append(num,node('span',last==='ERRO'?'p2-resultado-erro':'p2-resultado-acerto',last==='ERRO'?'↓ último ERRO':last==='PROTECAO'?'↑ última PROTEÇÃO':last==='ACERTO'?'↑ último ACERTO':'SEM RESULTADOS CONFERIDOS'));
 const track=node('div','p2-barra-assertividade'),fill=node('i');fill.style.width=(n??0)+'%';fill.style.backgroundSize=(n>0?(10000/n).toFixed(3):100)+'% 100%';track.append(fill);
 p.append(row,track,node('div','p2-nota-estatistica',u.length?a+' acertos · '+b+' proteções · '+e+' erros · '+u.length+'/10 resultados do Analista':'Aguardando resultados históricos.'),node('div','p2-nota-estatistica',u.length===10?'ÚLTIMOS 10 RESULTADOS DO ANALISTA':'RESULTADOS CONCLUÍDOS: '+u.length+'/10'));
 return p;
}
function render(targets,leitura,resultado){
 const [left,right]=targets;if(!left||!right)return;
 left.classList.add('p5-p2-col');right.classList.add('p5-p2-col');
 left.replaceChildren();right.replaceChildren();
 const s=leitura||{},c=s.convergencia||{},conv=[c.alvo,pct(c.score)!=='—'?pct(c.score):null,c.total_fontes?txt(c.fontes)+'/'+txt(c.total_fontes)+' FONTES':null,c.nivel].filter(Boolean).join(' · ')||'—';
 const asof=time(s.gerado_em||s.atualizado_em);
 const main=panel('AO VIVO · LEITURA PUBLICADA','p2-mainpred'),row=node('div','p2-pred-row');row.append(node('div','p2-pred-tipo',txt(s.tipo_publicado)),node('div','p2-pred-pct',pct(s.confianca_publicada)));
 const st=node('div','p2-status','ÚLTIMA VELA · '),last=node('b','p5-ultima',mult(s.ultima));st.append(last);main.append(row,st);
 const mapa=panel('MAPA PROSPECTIVO','p2-mapa-prospectivo');
 line(mapa,'Melhor previsão',[txt(s.tipo_publicado),pct(s.confianca_publicada)].join(' · '));line(mapa,'Alternativa',[txt(s.alternativa_publicada),pct(s.alternativa_forca)].join(' · '));line(mapa,'Convergência',conv);line(mapa,'Leitura publicada',asof);
 const hip=panel('HIPÓTESES DE CURTO PRAZO','p2-hipoteses-curto-prazo'),h=node('div','p2-hip');hip.append(node('div','p2-hip-ajuda','Força de cada hipótese na leitura publicada · percentuais independentes'),h);
 for(const k of ['ROSA ALTA','ROXA ALTA','SURF ROXO','VALA AZUL','ROSA MEDIANA'])if(s.hipoteses?.[k]!=null){const item=node('div','p2-hip-item');item.append(node('span','p2-hip-nome',k),node('span','p2-hip-valor',pct(s.hipoteses[k])));h.append(item)}
 if(!h.children.length)h.append(node('div','p2-empty','Aguardando hipóteses publicadas...'));
 const leituraBox=panel('LEITURA PUBLICADA','p2-leitura-publicada'),kpis=node('div','p2-kpis');
 kpis.append(kpi('Última vela',mult(s.ultima)),kpi('Convicção',pct(s.conviccao)),kpi('Exato 30',pct(s.exato_pct)),kpi('Família 30',pct(s.familia_pct)));leituraBox.append(kpis);
 const obs=panel('OBSERVAÇÃO');obs.append(node('div','p2-status','A leitura permanece estática até a publicação de uma nova vela fechada.'));
 const d=sourceDate(s.gerado_em||s.atualizado_em);if(Number.isFinite(d.getTime())&&Date.now()-d.getTime()>5*60000)obs.append(node('div','p2-status p5-fonte-atrasada','Última publicação: '+asof+' · fonte sem atualização recente.'));
 left.append(main,mapa,hip);right.append(leituraBox,norte(resultado),obs);
}
function renderHistorico(grid,dados){
 const frag=document.createDocumentFragment();
 for(const v of dados||[]){
  const n=Number(v.multiplicador);if(!Number.isFinite(n))continue;
  const c=String(v.cor||'').toUpperCase(),card=node('div','mrg-vela-card '+(c==='ROXO'||c==='ROXA'?'ROXO':c==='ROSA'?'ROSA':c==='AZUL'?'AZUL':n>=10?'ROSA':n>=2?'ROXO':'AZUL'));
  card.append(node('div','mrg-vela-mult',n.toFixed(2)+'x'),node('div','mrg-vela-hora',String(v.hora||time(v.data_hora)).slice(-8)));frag.append(card);
 }
 grid.replaceChildren(frag);
}
window.MRG_P5_RENDER={render,renderHistorico};
})();
