package com.maicon.mrgexterminadordesinais

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.ActivityInfo
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.webkit.*
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.FrameLayout
import android.net.http.SslError
import kotlin.math.roundToInt
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import org.json.JSONObject
import org.json.JSONArray
import java.net.URL
import java.net.HttpURLConnection

class MainActivity : Activity() {
    private val base = "https://mrg-app-sinais.vercel.app"
    private val origem = setOf(base)
    private val jogo1WinUrl = "https://1wxbwl.com/casino/play/v_spribe:aviator"
    private val jogoApostaBoomUrl = "https://apostaboom.bet/spribe/aviator-elite"
    private val supabase = "https://bflptqejltvwfjhixwpj.supabase.co"
    private val chave = "sb_publishable_b2JbHd6f4drsWQIFgKEyRQ_QEDi4ODO"
    private lateinit var raiz: FrameLayout
    private lateinit var painel: WebView
    private lateinit var jogo1Win: WebView
    private lateinit var jogoApostaBoom: WebView
    private lateinit var area: FrameLayout
    private var pagina = 1
    private var montado = false
    private var sobreposto = false
    private val alturaJogoTopoDp = 229
    private val recorteSuperiorDp = 44
    private val alturaPainelDp = alturaJogoTopoDp + recorteSuperiorDp
    private val zoomInicial = 65
    private var jogo1WinCarregado = false
    private var jogoApostaBoomCarregado = false
    private var bloqueado = false
    private var iniciada = false
    // V6: IQ é uma WebView de primeiro nível, separada da ponte MRG.
    private val iqUrl = "https://iqoption.com/traderoom"
    private var iqArea: LinearLayout? = null
    private var iq: WebView? = null
    private var iqModalOpen = false
    private var iqAutorizada = false
    private var iqFailed = false
    private fun dp(n:Int) = (n * resources.displayMetrics.density).toInt()
    private fun rota(u:Uri):Int? {
        if(u.scheme != "https" || u.host != "mrg-app-sinais.vercel.app" || (u.port != -1 && u.port != 443)) return null
        return when(u.path){"/p1.html"->1;"/p2.html"->2;"/", "/index.html"->3;"/p4.html"->4;else->null}
    }
    private fun web(operacional:Boolean)=WebView(this).apply {
        setBackgroundColor(Color.BLACK)
        CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
        settings.apply {
            javaScriptEnabled=true; domStorageEnabled=true; databaseEnabled=true
            cacheMode=WebSettings.LOAD_DEFAULT; textZoom=100
            loadWithOverviewMode=false; useWideViewPort=!operacional
            setSupportZoom(false); builtInZoomControls=false; displayZoomControls=false
            javaScriptCanOpenWindowsAutomatically=true; mediaPlaybackRequiresUserGesture=false
            allowFileAccess=false; allowContentAccess=false
            mixedContentMode=WebSettings.MIXED_CONTENT_NEVER_ALLOW
        }
        webChromeClient=WebChromeClient()
    }
    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        requestedOrientation=ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        window.setFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN,WindowManager.LayoutParams.FLAG_FULLSCREEN)
        window.navigationBarColor=Color.BLACK
        CookieManager.getInstance().setAcceptCookie(true)
        raiz=FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        painel=web(false)
        jogo1Win=criarJogo()
        jogoApostaBoom=criarJogo()
        area=FrameLayout(this).apply {
            addView(jogo1Win,FrameLayout.LayoutParams(-1,-1))
            addView(jogoApostaBoom,FrameLayout.LayoutParams(-1,-1))
            visibility=View.GONE
        }
        raiz.addView(area,FrameLayout.LayoutParams(-1,-1).apply{topMargin=dp(alturaJogoTopoDp)})
        raiz.addView(painel,FrameLayout.LayoutParams(-1,-1)); setContentView(raiz)
        raiz.addOnLayoutChangeListener { _,l,t,r,b,ol,ot,orr,ob ->
            if(r-l!=orr-ol || b-t!=ob-ot) informarDimensoes()
        }
        if(!WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER) || !WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            AlertDialog.Builder(this).setMessage("Atualize o Android System WebView para testar o MRG.").setPositiveButton("Fechar"){_,_->finish()}.setCancelable(false).show();return
        }
        WebViewCompat.addWebMessageListener(painel,"MRGAndroid",origem){ _,message,source,isMainFrame,_ ->
            // source is the security origin, not the full document URL.
            val origemValida = source.scheme == "https" && source.host == "mrg-app-sinais.vercel.app" && (source.port == -1 || source.port == 443)
            val paginaAtual = rota(Uri.parse(painel.url ?: ""))
            if(isMainFrame && origemValida && paginaAtual != null && !bloqueado) {
                try {
                    val obj=JSONObject(message.data ?: "{}")
                    when(obj.optString("type")) {
                        "navigate" -> abrir(obj.optInt("page"))
                        "metrics" -> informarDimensoes()
                        "iqLayout" -> if(pagina == 4 && paginaAtual == 4) atualizarIQ(obj)
                        "mount" -> if(obj.optInt("page")==pagina && pagina in 2..4 && rota(Uri.parse(painel.url ?: ""))==pagina){montado=true;mostrarJogo(true);informarDimensoes()}
                        "hide" -> if(obj.optInt("page")==pagina){montado=false;sobreposto=false;mostrarJogo(false)}
                        "overlay" -> if(montado && pagina in 2..4 && obj.optInt("page")==pagina){sobreposto=obj.optBoolean("open");mostrarJogo(true);informarDimensoes()}
                    }
                } catch (_:Exception) {}
            }
        }
        WebViewCompat.addDocumentStartJavaScript(painel,
            assets.open("mrg_android_bridge.js").bufferedReader().use{it.readText()},origem)
        painel.webViewClient=object:WebViewClient(){
            override fun shouldOverrideUrlLoading(view:WebView,request:WebResourceRequest):Boolean {
                if(!request.isForMainFrame)return false
                val n=rota(request.url)
                if(n!=null){if(n!=pagina){pagina=n;montado=false;sobreposto=false;mostrarJogo(false)};return false}
                // Terceiros não recebem a ponte MRG. Links externos vão ao navegador.
                if(request.url.scheme=="https") abrirExterno(request.url.toString())
                return true
            }
            override fun onPageStarted(view:WebView,url:String,favicon:android.graphics.Bitmap?){
                fecharIQ();pagina=rota(Uri.parse(url))?:1;montado=false;sobreposto=false;mostrarJogo(false)
            }
            override fun onPageFinished(view:WebView,url:String){
                if(rota(Uri.parse(url))!=null){informarDimensoes();view.evaluateJavascript("window.dispatchEvent(new Event('mrg-app-ready'));",null)}
            }
        }
        iniciada=true; conferirControle(true)
    }
    private fun abrir(n:Int){
        if(n !in 1..4 || bloqueado)return
        if(n==pagina && painel.url!=null)return
        pagina=n;montado=false;sobreposto=false;mostrarJogo(false)
        painel.loadUrl(base+when(n){1->"/p1.html";2->"/p2.html";3->"/";else->"/p4.html"})
    }
    private fun criarJogo()=web(true).apply {
        settings.useWideViewPort = true
        settings.loadWithOverviewMode = false
        settings.setSupportZoom(true)
        setInitialScale(zoomInicial)
        webViewClient=WebViewClient()
        visibility=View.INVISIBLE
    }
    private fun mostrarJogo(visivel:Boolean){
        fecharIQ()
        val show=visivel && montado && pagina in 2..4 && !bloqueado
        // The game keeps exactly the same bounds even behind a full-screen panel.
        area.visibility=if(show)View.VISIBLE else View.INVISIBLE
        painel.layoutParams=FrameLayout.LayoutParams(-1,if(show && !sobreposto)dp(alturaPainelDp) else -1)
        if(!show)return
        val apostaBoom=pagina==4
        jogo1Win.visibility=if(apostaBoom)View.INVISIBLE else View.VISIBLE
        jogoApostaBoom.visibility=if(apostaBoom)View.VISIBLE else View.INVISIBLE
        if(apostaBoom && !jogoApostaBoomCarregado){
            jogoApostaBoomCarregado=true
            jogoApostaBoom.loadUrl(jogoApostaBoomUrl)
        } else if(!apostaBoom && !jogo1WinCarregado) {
            jogo1WinCarregado=true
            jogo1Win.loadUrl(jogo1WinUrl)
        }
    }
    private fun fecharIQ(){
        iqAutorizada=false;iqModalOpen=false
        val old=iq;iq=null
        old?.let { w -> (w.parent as? android.view.ViewGroup)?.removeView(w);w.stopLoading();w.onPause();w.destroy() }
        iqArea?.let { raiz.removeView(it) };iqArea=null
    }
    private fun estadoIQ(texto:String){android.util.Log.d("MRG-IQ",texto)}
    private fun iniciarIQ(){
        val box=iqArea ?: return
        if(!iqAutorizada || pagina!=4 || bloqueado)return
        iq?.let { (it.parent as? android.view.ViewGroup)?.removeView(it);it.stopLoading();it.destroy() }
        iqFailed=false
        val w=web(false).apply {
            settings.useWideViewPort=true
            settings.loadWithOverviewMode=true
            settings.setSupportMultipleWindows(false)
            // Sem ponte MRG, sem user-agent falsificado, sem exceções TLS.
            webViewClient=object:WebViewClient(){
                override fun shouldOverrideUrlLoading(view:WebView,request:WebResourceRequest):Boolean {
                    return request.isForMainFrame && request.url.scheme!="https"
                }
                override fun onPageStarted(view:WebView,url:String,favicon:android.graphics.Bitmap?){
                    if(iq===view){iqFailed=false;estadoIQ("IQ carregando…")}
                }
                override fun onPageFinished(view:WebView,url:String){
                    if(iq===view && !iqFailed)estadoIQ("Recarregar IQ")
                }
                override fun onReceivedError(view:WebView,request:WebResourceRequest,error:WebResourceError){
                    if(iq===view && request.isForMainFrame){iqFailed=true;estadoIQ("Falha IQ · tentar")}
                }
                override fun onReceivedHttpError(view:WebView,request:WebResourceRequest,errorResponse:WebResourceResponse){
                    if(iq===view && request.isForMainFrame && errorResponse.statusCode>=400){iqFailed=true;estadoIQ("Falha IQ · tentar")}
                }
                override fun onReceivedSslError(view:WebView,handler:SslErrorHandler,error:SslError){
                    handler.cancel();if(iq===view){iqFailed=true;estadoIQ("Erro de segurança IQ")}
                }
                override fun onRenderProcessGone(view:WebView,detail:RenderProcessGoneDetail):Boolean {
                    if(iq===view){iq=null;(view.parent as? android.view.ViewGroup)?.removeView(view);view.destroy();iqFailed=true;estadoIQ("IQ interrompida · tentar");return true}
                    return false
                }
            }
        }
        iq=w;box.addView(w,LinearLayout.LayoutParams(-1,0,1f));estadoIQ("IQ carregando…");w.loadUrl(iqUrl)
    }
    private fun criarAreaIQ():LinearLayout {
        val box=LinearLayout(this).apply { orientation=LinearLayout.VERTICAL;setBackgroundColor(Color.BLACK);visibility=View.INVISIBLE }
        raiz.addView(box,FrameLayout.LayoutParams(1,1));iqArea=box
        return box
    }
    private fun atualizarIQ(obj:JSONObject){
        if(pagina!=4 || bloqueado || rota(Uri.parse(painel.url ?: ""))!=4)return
        if(!obj.optBoolean("authorized")){fecharIQ();return}
        iqAutorizada=true;iqModalOpen=obj.optBoolean("modal")
        val visible=obj.optBoolean("visible") && !iqModalOpen
        if(!visible){iqArea?.visibility=View.INVISIBLE;iq?.onPause();return}
        val vw=obj.optDouble("vw");val vh=obj.optDouble("vh")
        val l=obj.optDouble("left");val t=obj.optDouble("top");val r=obj.optDouble("right");val b=obj.optDouble("bottom")
        if(listOf(vw,vh,l,t,r,b).any{!it.isFinite()} || vw<=0 || vh<=0 || painel.width<=0 || painel.height<=0)return
        val sx=painel.width/vw;val sy=painel.height/vh
        val x=(l.coerceIn(0.0,vw)*sx).roundToInt();val y=(t.coerceIn(0.0,vh)*sy).roundToInt()
        val right=(r.coerceIn(0.0,vw)*sx).roundToInt();val bottom=(b.coerceIn(0.0,vh)*sy).roundToInt()
        val w=right-x;val h=bottom-y
        if(w<dp(80) || h<dp(80)){iqArea?.visibility=View.INVISIBLE;iq?.onPause();return}
        val first=iqArea==null
        val box=iqArea ?: criarAreaIQ()
        val current=box.layoutParams as FrameLayout.LayoutParams
        if(current.width!=w || current.height!=h || current.leftMargin!=x || current.topMargin!=y){
            box.layoutParams=FrameLayout.LayoutParams(w,h).apply{leftMargin=x;topMargin=y}
        }
        val wasHidden=box.visibility!=View.VISIBLE
        box.visibility=View.VISIBLE
        if(first){box.post{if(iqArea===box && iqAutorizada && pagina==4 && !bloqueado)iniciarIQ()}}else if(wasHidden)iq?.onResume()
    }
    private fun informarDimensoes(){
        if(!::painel.isInitialized || raiz.width<=0 || raiz.height<=0 || rota(Uri.parse(painel.url ?: ""))==null)return
        val d=resources.displayMetrics.density
        val topo=dp(alturaPainelDp)
        val topoJogo=dp(alturaJogoTopoDp)
        val m=JSONObject().put("platform","ANDROID").put("contractVersion",4)
            .put("screenWidthDp",raiz.width/d).put("screenHeightDp",raiz.height/d)
            .put("panelHeightDp",topo/d).put("gameHeightDp",(raiz.height-topoJogo).coerceAtLeast(0)/d)
            .put("gameVisibleHeightDp",(raiz.height-topo).coerceAtLeast(0)/d)
            .put("gameTopOccludedDp",(topo-topoJogo)/d)
            .put("overlayOpen",sobreposto).put("gameMounted",montado).put("gameZoomPercent",zoomInicial)
            .put("page",pagina)
        painel.evaluateJavascript("window.MRG_APP_SHELL?.receiveMetrics($m)",null)
    }
    private fun abrirExterno(url:String){
        try{val u=Uri.parse(url);if(u.scheme=="https")startActivity(Intent(Intent.ACTION_VIEW,u))}catch(_:Exception){}
    }
    private fun req(path:String,post:Boolean=false):String {
        val c=URL(supabase+path).openConnection() as HttpURLConnection
        try{c.connectTimeout=5000;c.readTimeout=5000;c.setRequestProperty("apikey",chave);c.setRequestProperty("Authorization","Bearer $chave");c.setRequestProperty("Accept","application/json")
            if(post){c.requestMethod="POST";c.doOutput=true;c.setRequestProperty("Content-Type","application/json");c.outputStream.use{it.write("{}".toByteArray())}}
            if(c.responseCode !in 200..299)throw IllegalStateException("HTTP ${c.responseCode}")
            return c.inputStream.bufferedReader().use{it.readText()}
        }finally{c.disconnect()}
    }
    private fun obj(raw:String):JSONObject=if(raw.trim().startsWith("[")) JSONArray(raw).optJSONObject(0)?:JSONObject() else JSONObject(raw)
    private fun inferior(a:String,b:String):Boolean {
        val x=a.split('.');val y=b.split('.')
        for(i in 0 until maxOf(x.size,y.size)){val d=(x.getOrNull(i)?.toIntOrNull()?:0).compareTo(y.getOrNull(i)?.toIntOrNull()?:0);if(d!=0)return d<0};return false
    }
    private var checando=false
    private fun conferirControle(primeira:Boolean){
        if(checando)return;checando=true
        Thread {
            var erro=false;var estado:JSONObject?=null;var config:JSONObject?=null
            try{estado=obj(req("/rest/v1/rpc/mrg_estado_plataformas",true))}catch(_:Exception){erro=true}
            try{config=obj(req("/rest/v1/controle_envio?select=atualizacao_android,versao_minima_android,link_android,mensagem_atualizacao&id=eq.1&limit=1"))}catch(_:Exception){erro=true}
            runOnUiThread {
                checando=false;if(isFinishing||isDestroyed)return@runOnUiThread
                val off=estado?.optBoolean("android_ativo",true)==false
                val instalada=packageManager.getPackageInfo(packageName,0).versionName?:"6.4"
                val update=config?.optBoolean("atualizacao_android",false)==true && inferior(instalada,config?.optString("versao_minima_android","1.0.1")?:"1.0.1")
                if(off||update){bloqueado=true;montado=false;sobreposto=false;mostrarJogo(false);painel.loadUrl("about:blank")
                    val d=AlertDialog.Builder(this).setCancelable(false).setMessage(if(off)estado?.optString("mensagem_android_bloqueado","Android indisponível") else config?.optString("mensagem_atualizacao","Atualização obrigatória"))
                    if(update&&!off)d.setPositiveButton("Atualizar"){_,_->abrirExterno(config?.optString("link_android","")?:"");finish()} else d.setPositiveButton("Fechar"){_,_->finish()};d.show()
                } else if(primeira){
                    if(erro)AlertDialog.Builder(this).setMessage("Não foi possível confirmar todos os controles de versão. Teste isolado: confira a conexão.").setPositiveButton("Tentar novamente"){_,_->conferirControle(true)}.setNegativeButton("Continuar teste"){_,_->painel.loadUrl(base+"/p1.html")}.show()
                    else painel.loadUrl(base+"/p1.html")
                }
            }
        }.start()
    }
    override fun onResume(){super.onResume();if(iqArea?.visibility==View.VISIBLE)iq?.onResume();if(iniciada && painel.url!=null && !bloqueado)conferirControle(false)}
    override fun onPause(){iq?.onPause();super.onPause()}
    @Deprecated("Deprecated in Android") override fun onBackPressed(){
        if(pagina==4 && iqModalOpen){painel.evaluateJavascript("window.MRG_APP_SHELL?.requestBack()",null);return}
        if(sobreposto){painel.evaluateJavascript("window.MRG_APP_SHELL?.requestBack()",null);return}
        if(pagina!=1)abrir(1) else super.onBackPressed()
    }
    override fun onDestroy(){
        if(::raiz.isInitialized)fecharIQ()
        if(::painel.isInitialized)painel.destroy()
        if(::jogo1Win.isInitialized)jogo1Win.destroy()
        if(::jogoApostaBoom.isInitialized)jogoApostaBoom.destroy()
        super.onDestroy()
    }
}
