/* Canal opcional: somente multiplicador de rodada encerrada. Nenhuma consulta adicional. */
(function(){
'use strict';
function criar({db,fonte,permitido,aoReceber,aoEstado=()=>{}}){
 if(!['1WIN','BOOM'].includes(fonte))throw Error('Fonte inválida');
 let canal=null,seq=0;
 function parar(){const anterior=canal;canal=null;seq++;if(anterior)try{Promise.resolve(db.removeChannel(anterior)).catch(()=>{})}catch(_){}try{aoEstado(false)}catch(_){}}
 function iniciar(){
  if(canal||!permitido()||document.hidden)return;
  const n=++seq;
  try{
   canal=db.channel('mrg-rodada-fechada-'+fonte+'-'+n).on('postgres_changes',{event:'*',schema:'public',table:'mrg_rodada_fechada_rt_v1',filter:'fonte=eq.'+fonte},payload=>{
    if(n!==seq||!canal||!permitido()||document.hidden)return;
    const r=payload?.new;
    if(!r||r.fonte!==fonte||r.encerrada!==true||!r.numero_rodada||!Number.isFinite(Date.parse(r.data_hora))||!Number.isFinite(Number(r.multiplicador))||Number(r.multiplicador)<=0)return;
    try{aoReceber(r)}catch(e){console.warn('[MRG] atualização histórica opcional:',e)}
   });
   canal.subscribe(status=>{if(n===seq)try{aoEstado(status==='SUBSCRIBED')}catch(_){}});
  }catch(e){parar();console.warn('[MRG] canal histórico opcional indisponível:',e)}
 }
 return {iniciar,parar};
}
window.MRG_RODADA_REALTIME={criar};
})();
