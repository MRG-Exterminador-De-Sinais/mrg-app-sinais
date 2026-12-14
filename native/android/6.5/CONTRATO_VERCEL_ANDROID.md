# Contrato Android V7

- A ponte `window.MRG_APP_SHELL` anuncia `platform: ANDROID`, `contractVersion: 5` e `supportsApostaBoom: true`. Não injeta CSS, não cria botões, não replica sinais.
- `getMetrics()` retorna o último objeto disponível (ou null) e solicita atualização. Evento `mrg-native-metrics` entrega `detail` com largura/altura da área útil, painel reservado (273dp), altura do jogo, estado da sobreposição e página. Não chamar getMetrics dentro de cada evento (evitar ciclo).
- `mountAviator({page:'P2'|'P3',shared:true,source:'1WIN'})` monta o Aviator 1Win. `mountAviator({page:'P4',shared:true,source:'APOSTABOOM'})` monta o Aviator ApostaBoom.
- `setOverlay(true)` expande a WebView MRG, sem alterar a geometria do jogo; `setOverlay(false)` restaura 273dp. A página online deve manter a pilha de janelas: só restaurar quando a última fechar.
- Evento `mrg-native-back`: página deve fechar a última janela e chamar setOverlay(false) quando a pilha estiver vazia.
- `abrirPagina(1..4)`: navegação já validada na V2.
- Zoom inicial solicitado 65 via setInitialScale e viewport amplo; depende da implementação do provedor. Nenhuma faixa do provedor é removida por este chassi.

## Referência visual do código Android 6.3 original
`criarPagina3`: navegação 22dp; sinais detalhados 44dp; resumo 14dp; Analista + grade 75dp (31/69%, 6x3 velas); entradas Roxa/Rosa 34dp; relógio, rosas e minuto bom 16dp; ações Resultados/Projeções/Mais dados 24dp. Total 229dp. Nova apresentação Vercel deverá acomodar 20 velas e as novas personalizações sem perder essa identidade.

## Validação pendente
Compilar Kotlin no Android Studio; testar zoom e toque; implementar layout Vercel exclusivo Android e conectar eventos; abrir/fechar histórico e subjanela; alternar P2/P3 sem recarregar; verificar acesso e atualização; demonstrar alteração online sem recompilar. Nenhuma publicação realizada.

## V5 — geometria
A WebView do jogo conserva o topo de 229dp e as dimensões originais da V4. O painel opaco, acima do jogo na pilha de views, passa a 273dp, cobrindo os 44dp superiores do provedor. Não altera zoom, viewport, URL ou sessão. A faixa coberta não recebe toque. As métricas gameHeightDp representam a altura integral; gameVisibleHeightDp representa a altura descoberta; gameTopOccludedDp indica o recorte. O contrato de ponte permanece 4 por compatibilidade. Validar no aparelho se a faixa coberta é exclusivamente vazia; o recorte é fixo e não acompanha mudanças do provedor.

## V7 — P4 Aviator ApostaBoom
A P4 usa uma WebView exclusiva com o endereço oficial `https://apostaboom.bet/spribe/aviator-elite`. A 1Win permanece em WebView separada para P2 e P3, com perfil de cookies próprio. A P4 não abre mais IQ, não injeta a ponte antiga de IQ e não compartilha autenticação, cache ou cookies com a 1Win. Ao alternar de página, só a WebView correspondente ocupa o slot nativo aprovado.
