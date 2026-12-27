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
// Historical P4 records only, already limited by the existing P5 session RPC.
function renderPro(fechados){
 const wrap=node('div','p5-pro-historical');
 const status=r=>{const t=(String(r.status||'')+' '+String(r.resultado||'')).normalize('NFD').replace(/[\u0300-\u036f]/g,'').toUpperCase();if(t.includes('PROTECAO')||t.includes('PARCIAL'))return 'PROTECAO';if(t.includes('ACERTO'))return 'ACERTO';if(t.includes('ERRO'))return 'ERRO';if(t.includes('RETIDO')||t.includes('PRESSAO'))return 'RETIDO';if(t.includes('CANCEL'))return 'CANCELADO';return ''};
 const map={ACERTO:['ACERTO','ok'],PROTECAO:['PROTEÇÃO','prot'],ERRO:['ERRO','bad'],RETIDO:['RETIDO','hold'],CANCELADO:['CANCELADO','hold']};
 const rows=(Array.isArray(fechados)?fechados:[]).filter(r=>['SNARPY','HYPER100','HYPER1000'].includes(r.categoria)&&status(r)).slice(0,5);
 const summary=node('section','b5-pro-detail b5-info');summary.append(node('h3','','HYPER / SNARPY · ÚLTIMOS 5 SINAIS ENCERRADOS'));
 if(!rows.length){summary.append(node('p','b5-note',Array.isArray(fechados)?'Nenhum resultado encerrado disponível.':'Resumo temporariamente indisponível.'));wrap.append(summary);return wrap}
 const counts=[rows.filter(r=>status(r)==='ACERTO').length,rows.filter(r=>status(r)==='PROTECAO').length,rows.filter(r=>status(r)==='ERRO').length,rows.filter(r=>['RETIDO','CANCELADO'].includes(status(r))).length];
 for(const [i,label] of ['✅ Acertos','🟡 Proteções','❌ Erros','🟠 Retidos/Cancel.'].entries()){const l=node('div','stat-line'+(i===3?' b5-retidos':''));l.append(node('span','',label),node('b',['','warn','err','warn'][i],counts[i]));summary.append(l)}
 const taxas=node('div','taxas');for(const [t,n] of [['TAXA CHEIA',counts[0]],['OPERACIONAL',counts[0]+counts[1]]]){const box=node('div','taxa-box',t);box.append(node('b','',Math.round(n/rows.length*100)+'%'));taxas.append(box)}summary.append(taxas);
 const hist=node('section','b5-pro-detail b5-info b5-pro-history');hist.append(node('h3','','HISTÓRICO · ÚLTIMOS 5 ENCERRADOS'));
 for(const r of rows){const [label,cls]=map[status(r)],card=node('div','b5-pro-hist-item'),icon=node('div','b5-pro-hist-icon',r.categoria.slice(0,1)),main=node('div','b5-pro-hist-main'),line=node('b','');line.append(document.createTextNode(txt(r.alvo)+' '),node('span',cls,label));main.append(line,node('small','',r.categoria+' · '+txt(r.horario)),node('small','','Vela: '+txt(r.multiplicador_real)+(r.horario_real?' às '+r.horario_real:'')));card.append(icon,main,node('b','b5-pro-hist-result '+cls,txt(r.multiplicador_real)));hist.append(card)}
 const note=node('section','b5-pro-description');note.append(node('b','','Conheça os recursos da P4 PRO'),node('p','b5-note','Resultados encerrados HYPER/SNARPY da Aposta Boom. Proteções são classificações históricas, não indicam lucro.'),node('small','','Resultados históricos não garantem resultados futuros.'));
 wrap.append(summary,hist,note);return wrap;
}
let proExpanded=false;
function render(targets,leitura,resultado,fechados){
 const [left,right]=targets;if(!left||!right)return;
 left.classList.add('p5-p2-col');right.classList.add('p5-p2-col');
 left.replaceChildren();right.replaceChildren();
 const s=leitura||{},c=s.convergencia||{},conv=[c.alvo,pct(c.score)!=='—'?pct(c.score):null,c.total_fontes?txt(c.fontes)+'/'+txt(c.total_fontes)+' FONTES':null,c.nivel].filter(Boolean).join(' · ')||'—';
 const asof=time(s.gerado_em||s.atualizado_em);
 const main=panel('AO VIVO · LEITURA PUBLICADA','p2-mainpred'),row=node('div','p2-pred-row');row.append(node('div','p2-pred-tipo',txt(s.tipo_publicado)),node('div','p2-pred-pct',pct(s.confianca_publicada)));
 const st=node('div','p2-status','ÚLTIMA VELA · '),last=node('b','p5-ultima',mult(s.ultima));last.dataset.p5Rodada='ultima';st.append(last);main.append(row,st);
 const mapa=panel('MAPA PROSPECTIVO','p2-mapa-prospectivo');
 line(mapa,'Melhor previsão',[txt(s.tipo_publicado),pct(s.confianca_publicada)].join(' · '));line(mapa,'Alternativa',[txt(s.alternativa_publicada),pct(s.alternativa_forca)].join(' · '));line(mapa,'Convergência',conv);line(mapa,'Leitura publicada',asof);
 const hip=panel('HIPÓTESES DE CURTO PRAZO','p2-hipoteses-curto-prazo'),h=node('div','p2-hip');hip.append(node('div','p2-hip-ajuda','Força de cada hipótese na leitura publicada · percentuais independentes'),h);
 for(const k of ['ROSA ALTA','ROXA ALTA','SURF ROXO','VALA AZUL','ROSA MEDIANA'])if(s.hipoteses?.[k]!=null){const item=node('div','p2-hip-item');item.append(node('span','p2-hip-nome',k),node('span','p2-hip-valor',pct(s.hipoteses[k])));h.append(item)}
 if(!h.children.length)h.append(node('div','p2-empty','Aguardando hipóteses publicadas...'));
 const leituraBox=panel('LEITURA PUBLICADA','p2-leitura-publicada'),kpis=node('div','p2-kpis');
 const ultimaKpi=kpi('Última vela',mult(s.ultima));ultimaKpi.querySelector('b').dataset.p5Rodada='ultima';kpis.append(ultimaKpi,kpi('Convicção',pct(s.conviccao)),kpi('Exato 30',pct(s.exato_pct)),kpi('Família 30',pct(s.familia_pct)));leituraBox.append(kpis);
 const obs=panel('OBSERVAÇÃO');obs.append(node('div','p2-status','A leitura permanece estática até a publicação de uma nova vela fechada.'));
 const d=sourceDate(s.gerado_em||s.atualizado_em);if(Number.isFinite(d.getTime())&&Date.now()-d.getTime()>5*60000)obs.append(node('div','p2-status p5-fonte-atrasada','Última publicação: '+asof+' · fonte sem atualização recente.'));
 left.append(main,mapa,hip);right.append(leituraBox,norte(resultado),obs);
 if(arguments.length>=4){
   const details=node('details','p2-panel p5-pro-details');details.append(node('summary','p2-panel-title','P4 · APOSTA BOOM PRO — ÚLTIMOS 5 ENCERRADOS'),renderPro(fechados));details.open=proExpanded;details.addEventListener('toggle',()=>{if(details.isConnected)proExpanded=details.open});right.append(details);
 }

}
function sincronizarRodada(dados,filtro,evento){
 const d=dados||{},s={...(d.leitura||{})};
 // Apenas TODAS pode fornecer a última rodada real; uma lista filtrada não é a última rodada.
 let t=-Infinity;
 if(filtro==='TODAS'){const row=d.historico?.[0],v=row?.multiplicador,n=Number(v);if(v!=null&&Number.isFinite(n)&&n>0){s.ultima=v;t=Date.parse(row.data_hora)||-Infinity}}
 if(evento?.fonte==='BOOM'&&evento.encerrada===true&&Date.parse(evento.data_hora)>=t&&Number(evento.multiplicador)>0)s.ultima=evento.multiplicador;
 return {...d,leitura:s};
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
// Styles limited to the new historical card, including the Android modal.
if(!document.getElementById('mrgP5ProHistoricoStyle')){
 const style=node('style','');style.id='mrgP5ProHistoricoStyle';style.textContent=`.p5-pro-historical{display:flex;flex-direction:column;gap:7px;font:13px/1.3 Arial,sans-serif;color:#eee;min-width:0}.p5-pro-details>summary{cursor:pointer}.p5-pro-historical .b5-info,.p5-pro-historical .b5-pro-description{border:1px solid #394a59;border-radius:8px;background:#080808;padding:10px;min-width:0}.p5-pro-historical h3{font-size:12px;margin:0 0 8px;color:#eee}.p5-pro-historical .stat-line{display:flex;justify-content:space-between;gap:8px;padding:5px;border-bottom:1px solid #252525}.p5-pro-historical .stat-line b,.p5-pro-historical .taxa-box b,.p5-pro-historical .ok{color:#19ff19}.p5-pro-historical .warn,.p5-pro-historical .prot{color:#ffc400}.p5-pro-historical .err,.p5-pro-historical .bad{color:#ff5555}.p5-pro-historical .b5-retidos b,.p5-pro-historical .hold{color:#ff9d00}.p5-pro-historical .taxas{display:grid;grid-template-columns:1fr 1fr;gap:6px;margin-top:7px}.p5-pro-historical .taxa-box{border:1px solid #333;border-radius:7px;padding:6px;text-align:center;font-size:10px;color:#aaa}.p5-pro-historical .taxa-box b{display:block;font-size:19px}.p5-pro-historical .b5-note{color:#ccc;font-size:12px;line-height:1.5}.p5-pro-historical .b5-pro-hist-item{display:grid;grid-template-columns:32px minmax(0,1fr) auto;align-items:center;gap:7px;margin:6px 0;padding:7px;background:#080808;border:1px solid #333;border-radius:9px;color:#fff;text-shadow:none!important}.p5-pro-historical .b5-pro-hist-icon{display:grid;place-items:center;width:30px;height:30px;border:1px solid #333;border-radius:50%;color:#19ff19;font-weight:900}.p5-pro-historical .b5-pro-hist-main{display:flex;flex-direction:column;min-width:0;gap:2px;overflow-wrap:anywhere}.p5-pro-historical .b5-pro-hist-main>b,.p5-pro-historical .b5-pro-hist-result{font-size:13px}.p5-pro-historical .b5-pro-hist-main>small,.p5-pro-historical .b5-pro-description small{font-size:10px;color:#aaa}.p5-pro-historical .b5-pro-hist-result{white-space:nowrap;text-align:right}`;document.head.append(style);
}
function atualizarCamposRodada(root,v){if(!root||!Number.isFinite(Number(v))||Number(v)<=0)return;for(const n of root.querySelectorAll('[data-p5-rodada="ultima"]'))n.textContent=mult(v)}
window.MRG_P5_RENDER={render,renderHistorico,renderPro,sincronizarRodada,atualizarCamposRodada};
})();
