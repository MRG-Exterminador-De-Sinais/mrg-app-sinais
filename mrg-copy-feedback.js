/* MRG: confirmação visual de cópia. Não registra ou transmite o conteúdo copiado. */
(function(){
  'use strict';
  if(window.MRGCopy)return;
  const duration=2300;
  let recent=null, at=0, toast=null, timer=null, closeHost=null, closeListener=null;
  const marks=new WeakMap();
  function capture(ev){
    const el=ev.target instanceof Element?ev.target.closest('button,[role="button"],a'):null;
    const label=el?[el.textContent,el.id,el.getAttribute('aria-label'),el.dataset.fin].filter(Boolean).join(' '):'';
    recent=el&&/copiar|copiado|\bcopy\b/i.test(label)?el:null;
    at=Date.now();
  }
  document.addEventListener('click',capture,true);
  function clicked(){return recent?.isConnected&&Date.now()-at<20000?recent:null}
  function makeToast(){
    if(toast)return toast;
    const st=document.createElement('style');
    st.textContent=`
      #mrgCopyConfirmation{position:fixed;left:50%;bottom:calc(22px + env(safe-area-inset-bottom,0px));transform:translateX(-50%);z-index:2147483647;max-width:calc(100vw - 32px);min-width:112px;padding:10px 15px;border-radius:11px;background:rgba(15,35,28,.94);border:1px solid #76e4a8;color:#ecfff4;font:600 14px/1.35 system-ui,sans-serif;text-align:center;box-shadow:0 5px 18px rgba(0,0,0,.25);pointer-events:none;white-space:normal;overflow-wrap:anywhere}
      #mrgCopyConfirmation[data-falha="1"]{background:rgba(41,30,16,.96);border-color:#ffd18a;color:#fff0cf}
      .mrg-copy-confirmed{box-shadow:0 0 0 2px #8aecb3,0 0 14px rgba(105,231,157,.38)!important;filter:brightness(1.13)}
      #mrgCopyConfirmation[hidden]{display:none!important}
    `;
    (document.head||document.documentElement).append(st);
    toast=document.createElement('div');toast.id='mrgCopyConfirmation';toast.setAttribute('role','status');toast.setAttribute('aria-live','polite');toast.setAttribute('aria-atomic','true');toast.hidden=true;
    (document.body||document.documentElement).append(toast);return toast;
  }
  function show(message,success,button){
    const n=makeToast();
    if(closeHost&&closeListener)closeHost.removeEventListener('close',closeListener);
    const dialogs=document.querySelectorAll('dialog[open]');
    const host=dialogs.length?dialogs[dialogs.length-1]:document.body;
    if(host){host.append(n);closeHost=host;if(host.tagName==='DIALOG'){closeListener=()=>{if(!n.hidden&&document.body)document.body.append(n)};host.addEventListener('close',closeListener,{once:true})}}
    n.dataset.falha=success?'0':'1';n.textContent=(success?'✓ ':'')+message;n.hidden=false;
    clearTimeout(timer);timer=setTimeout(()=>{n.hidden=true;if(closeHost&&closeListener)closeHost.removeEventListener('close',closeListener);closeHost=null;closeListener=null},duration);
    if(!success&&button?.isConnected){clearTimeout(marks.get(button));button.classList.remove('mrg-copy-confirmed');marks.delete(button)}
    if(success&&button?.isConnected){
      clearTimeout(marks.get(button));button.classList.add('mrg-copy-confirmed');
      marks.set(button,setTimeout(()=>{button.classList.remove('mrg-copy-confirmed');marks.delete(button)},duration));
    }
  }
  function textValue(value){const t=String(value??'');if(!t.length)throw Error('Não há texto disponível para copiar.');return t}
  async function nativeWrite(t){if(!navigator.clipboard||typeof navigator.clipboard.writeText!=='function')throw Error('Cópia automática indisponível neste aparelho.');await navigator.clipboard.writeText(t)}
  async function writeText(value,message='Copiado com sucesso'){
    const button=clicked(),text=textValue(value);
    await nativeWrite(text);
    show(message,true,button); // somente após a confirmação do navegador
  }
  function execCopy(message='Copiado com sucesso'){
    const button=clicked();
    const result=document.execCommand('copy');
    if(result===true)show(message,true,button);
    return result;
  }
  function fallbackCopy(text){
    const active=document.activeElement,sel=window.getSelection?.();let ranges=[];
    if(sel)for(let i=0;i<sel.rangeCount;i++)ranges.push(sel.getRangeAt(i).cloneRange());
    let inputSel=null;try{if(active&&typeof active.selectionStart==='number')inputSel=[active.selectionStart,active.selectionEnd,active.selectionDirection]}catch(_){}
    const area=document.createElement('textarea');area.value=text;area.readOnly=true;
    area.setAttribute('aria-label','Texto para copiar');
    area.style.cssText='position:fixed;top:0;left:0;width:1px;height:1px;min-height:0;opacity:0;pointer-events:none;font-size:16px;margin:0;padding:0;border:0;z-index:-1';
    try{
      const dlg=document.querySelectorAll('dialog[open]');(dlg.length?dlg[dlg.length-1]:document.body).append(area);
      area.focus({preventScroll:true});area.select();area.setSelectionRange(0,text.length);
      return document.execCommand('copy')===true;
    }catch(_){return false}
    finally{area.remove();try{active?.focus({preventScroll:true});if(inputSel)active.setSelectionRange(...inputSel);if(sel&&ranges.length){sel.removeAllRanges();for(const r of ranges)sel.addRange(r)}}catch(_){}}
  }
  async function copyText(value,message='Copiado com sucesso'){
    const button=clicked();let t;
    try{t=textValue(value)}catch(e){show(e.message,false,button);throw e}
    try{await nativeWrite(t);show(message,true,button);return}
    catch(nativeError){
      if(fallbackCopy(t)){show(message,true,button);return}
      show('Não foi possível copiar. Selecione o texto e copie manualmente.',false,button);
      throw nativeError;
    }
  }
  window.MRGCopy=Object.freeze({writeText,copyText,execCopy});
})();
