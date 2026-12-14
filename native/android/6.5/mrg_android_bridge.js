(() => {
  if(window.top!==window || location.origin!=="https://mrg-app-sinais.vercel.app")return;
  const send=(type,data={})=>window.MRGAndroid.postMessage(JSON.stringify({type,...data}));
  const page=location.pathname==='/p2.html'?2:location.pathname==='/p4.html'?4:location.pathname==='/p1.html'?1:3;
  let mounted=0, metrics=null, last=null;
  window.MRG_APP_SHELL={platform:'ANDROID',isNative:true,isApp:true,contractVersion:5,supportsApostaBoom:true,
    abrirPagina(n){send('navigate',{page:Number(n)})},
    mountAviator(o){const n=o?.page==='P2'?2:o?.page==='P3'?3:o?.page==='P4'?4:0;if(n!==page||!n)return;mounted=n;check()},
    setOverlay(open){if(mounted)send('overlay',{page:mounted,open:!!open})},
    getMetrics(){send('metrics');return metrics},
    receiveMetrics(m){metrics=Object.freeze({...m});window.dispatchEvent(new CustomEvent('mrg-native-metrics',{detail:metrics}))},
    requestBack(){window.dispatchEvent(new Event('mrg-native-back'))}
  };
  function check(){
    if(!mounted)return;
    const panel=document.getElementById('mrgPagina'+(mounted===4?3:mounted));
    const allowed=!!panel && panel.getClientRects().length>0 &&
      (mounted!==3&&mounted!==4||document.documentElement.classList.contains('mrg-p3-autorizada'));
    if(last!==allowed){last=allowed;send(allowed?'mount':'hide',{page:mounted})}
  }
  document.addEventListener('DOMContentLoaded',()=>{new MutationObserver(check).observe(document.documentElement,{attributes:true,subtree:true,attributeFilter:['class','hidden','style']});check();send('metrics');window.dispatchEvent(new Event('mrg-app-ready'))},{once:true});
  window.addEventListener('pagehide',()=>{if(mounted)send('hide',{page:mounted})});
})();
