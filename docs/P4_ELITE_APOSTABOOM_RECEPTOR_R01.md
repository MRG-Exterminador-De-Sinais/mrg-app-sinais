# MRG — P4 ELITE / APOSTABOOM — contrato receptor R01
Base P3 oficial: b089b1897e69a4aa029720f1b8fe89563f24fc19. P4 permanece INATIVA: configuracao_acesso_mrg.p4_disponivel = false. Não habilitar nesta etapa.

## Rotas e proteção
- P3 1WIN permanece em /index.html, sem alterações.
- Clone visual P3: /p4.html (rota oficial existente). Usa os mesmos identificadores internos de layout (P3) isolados em outro documento; rótulo externo P4 ELITE.
- Antigo Mercado preservado apenas no histórico do GitHub, commit f4c5a85. Não existe rota P4 duplicada.
- Login, sessão única, perfil e contratos compartilhados; dados e preferências analíticas por plataforma separados. P4 requer simultaneamente pagina_3 e pagina_4 retornadas pelo servidor.
- O clone exige um shell nativo explicitamente compatível; não há fallback para jogo 1WIN.
- Publicadores usam credencial de servidor, nunca credencial privada no navegador.

## Tabelas de destino
| Tabela 1WIN (intacta) | Receptor APOSTABOOM (estrutura correspondente) |
| --- | --- |
| sinais | sinais_apostaboom |
| leituras_ao_vivo | leituras_ao_vivo_apostaboom |
| ultimas_velas_app | ultimas_velas_app_apostaboom |
| mrg_analista_snapshot_app | mrg_analista_snapshot_app_apostaboom |
| mrg_analista_velas_24h | mrg_analista_velas_24h_apostaboom |
| rosas_por_hora_app | rosas_por_hora_app_apostaboom |
| rosas_detalhes_app | rosas_detalhes_app_apostaboom |
| surf_roxo_resultados_v2_app | surf_roxo_resultados_v2_app_apostaboom |
| surf_roxo_resultados_app | surf_roxo_resultados_app_apostaboom |
| executor_rosa_resultados_app | executor_rosa_resultados_app_apostaboom |
| mrg_milionarias_1k | mrg_milionarias_1k_apostaboom |
| mrg_p3_padroes_resumo_v1 | mrg_p3_padroes_resumo_v1_apostaboom |
| controle_envio | controle_envio_apostaboom |
| RPC de blocos de dados | mrg_p4_blocos_apostaboom |

As 13 tabelas têm os mesmos tipos de colunas, defaults, índices e constraints locais replicados pela operação LIKE INCLUDING ALL. Sequências de identidade são independentes; leituras_ao_vivo tem sequência serial própria. Não foram copiados dados, triggers, foreign keys, jobs de retenção nem publicações Realtime da 1WIN. Para inserir/upsert, manter os contratos atuais por tabela e as chaves de evento ApostaBoom. Não publicar histórico 1WIN, nem usar fallback 1WIN. Usar identificação consistente de rodada APOSTABOOM e deduplicação pela chave existente. Sender só escreve no conjunto escolhido por fonte.

## Blocos de apresentação
Tabela public.mrg_p4_blocos_apostaboom: bloco (PK), payload (jsonb), atualizado_em (timestamptz). Upsert por bloco. 
- norte_ultimos10: array de {rodada_base, previsao, resultado, fechada_em}.
- projecoes_painel: objeto de leitura do Radar, mesmo contrato de apresentação de mrg_projecoes_painel. A autorização (permitido, completo e lista) é controlada pela RPC P4 no servidor, não pelo sender. Não incluir dados de usuários.
- elite_janela: array/objeto de janela com a forma original de mrg_elite_janela_atual_com_estimativas.
- elite_historico: array com a forma original de mrg_elite_historico_faixas_publico.
A RPC mrg_p4_elite_ler_bloco(p_bloco) rejeita acesso enquanto P4 estiver inativa e reaplica autorização individual do Radar e módulo 1K. A RPC existente de entitlement 1K (mrg_elite_meu_painel) permanece compartilhada, não é fonte de sinais 1WIN.

## Contrato nativo a integrar
PC Electron e Android existentes usam window.MRG_APP_SHELL, abrirPagina(n) e mountAviator(...). 
- abrirPagina(3): rota original /; gráfico 1WIN; sem mudança no layout nem na sessão.
- abrirPagina(4): rota /p4.html, somente após permissão do servidor e implementação no shell.
- O novo shell deve anunciar supportsApostaBoom === true SOMENTE após implementar a seleção do gráfico e confirmar URL e origem permitidas.
- mountAviator({page:'P4',slotId:'p3AviatorSlot',shared:true,source:'APOSTABOOM'}): montar jogo ApostaBoom no slot já existente. O shell deve validar page/source/URL por allowlist, não aceitar URL arbitrária do HTML. Nunca reutilizar o contexto de autenticação do site 1WIN. Alternar mantendo dimensões e comportamento da janela; evitar execução simultânea de jogos desnecessária. Lista online não monta jogo.
- URL oficial atual ApostaBoom e fontes nativas aprovadas ainda não verificadas. Não apontar para IQ nem 1WIN na P4. Não ativar compatibilidade por suposição.

## Estado e próximos critérios
14 receptores criados no Supabase com RLS, gravação service_role e leitura restrita à prévia administrativa. Nenhuma leitura anônima ou de associado. A leitura dos blocos usa RPC protegida. Ainda é necessário configurar políticas de leitura P4 para as tabelas, integrar Realtime/retensão e motores privados específicos (padrões/Norte/1K), confirmar contratos do sender, verificar a versão nativa exata de PC/Android, testar integração em isolamento e finalmente habilitar P4. Nenhum job adicional de coleta ou processamento criado nesta fase.
