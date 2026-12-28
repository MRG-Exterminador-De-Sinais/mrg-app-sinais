-- R22: corrigir precedência de cortesia histórica antiga sobre validade PRO ativa.
CREATE OR REPLACE VIEW public.vw_estado_financeiro WITH (security_invoker=true) AS
 WITH config AS (
         SELECT configuracao_financeira.id,
            configuracao_financeira.valor_mensalidade,
            configuracao_financeira.valor_inscricao,
            configuracao_financeira.percentual_reinscricao,
            configuracao_financeira.valor_reinscricao,
            configuracao_financeira.dias_ciclo,
            configuracao_financeira.multa_atraso_percentual,
            configuracao_financeira.percentual_uso_pos_vencimento_mensal,
            configuracao_financeira.dias_calculo_uso_mensal,
            configuracao_financeira.dias_maximos_uso_pos_vencimento,
            configuracao_financeira.dia_bloqueio_total,
            configuracao_financeira.dia_inicio_reinscricao,
            configuracao_financeira.avisar_um_dia_antes,
            configuracao_financeira.permitir_ajuste_vencimento,
            configuracao_financeira.permitir_pagamento_manual,
            configuracao_financeira.permitir_pagamento_automatico,
            configuracao_financeira.permitir_desconto,
            configuracao_financeira.permitir_abatimento,
            configuracao_financeira.permitir_cortesia,
            configuracao_financeira.provedor_pagamento_padrao,
            configuracao_financeira.ativo,
            configuracao_financeira.criado_em,
            configuracao_financeira.atualizado_em
           FROM configuracao_financeira
          WHERE configuracao_financeira.id = 1 AND configuracao_financeira.ativo = true
        ), hoje AS (
         SELECT (now() AT TIME ZONE 'America/Sao_Paulo'::text)::date AS data_atual
        ), historico_mais_recente AS (
         SELECT DISTINCT ON (hf.perfil_id) hf.perfil_id,
            hf.acao,
            hf.data_pagamento,
            hf.validade_inicio,
            hf.validade_fim,
            hf.valor,
            hf.valor_total,
            hf.valor_mensalidade,
            hf.valor_inscricao,
            hf.criado_em
           FROM historico_financeiro hf
          WHERE hf.perfil_id IS NOT NULL
          ORDER BY hf.perfil_id, (COALESCE(hf.data_pagamento, hf.criado_em::date)) DESC, hf.id DESC
        ), ajuste_ativo AS (
         SELECT DISTINCT ON (av.perfil_id) av.perfil_id,
            av.vencimento_original,
            av.vencimento_ajustado,
            av.motivo,
            av.tipo_ajuste,
            av.manter_proximos_ciclos,
            av.dia_fixo_vencimento,
            av.ajustado_em
           FROM ajustes_vencimento av
          WHERE av.ativo = true
          ORDER BY av.perfil_id, av.ajustado_em DESC, av.id DESC
        ), base AS (
         SELECT p.id AS perfil_id,
            p.nome,
            p.email,
            p.telefone,
            p.liberado AS liberado_atual,
            upper(TRIM(BOTH FROM COALESCE(p.status_pagamento, 'SEM_STATUS'::text))) AS status_pagamento,
            p.data_ultimo_pagamento,
            p.data_free,
            p.validade_inicio AS perfil_validade_inicio,
            p.validade_fim AS perfil_validade_fim,
            p.validade_free,
            p.carencia_ate,
            p.valor_ultimo_pagamento,
            p.observacao_financeira,
            hm.acao AS ultima_acao_financeira,
            hm.data_pagamento AS historico_data_pagamento,
            hm.validade_inicio AS historico_validade_inicio,
            hm.validade_fim AS historico_validade_fim,
            hm.criado_em AS historico_criado_em,
            aa.vencimento_original,
            aa.vencimento_ajustado,
            aa.motivo AS motivo_ajuste_vencimento,
            aa.tipo_ajuste,
            aa.manter_proximos_ciclos,
            aa.dia_fixo_vencimento,
            aa.ajustado_em,
            c.valor_mensalidade,
            c.valor_inscricao,
            c.percentual_reinscricao,
            c.valor_reinscricao,
            c.dias_ciclo,
            c.multa_atraso_percentual,
            c.percentual_uso_pos_vencimento_mensal,
            c.dias_calculo_uso_mensal,
            c.dias_maximos_uso_pos_vencimento,
            c.dia_bloqueio_total,
            c.dia_inicio_reinscricao,
            c.avisar_um_dia_antes,
            h.data_atual,
                CASE
                    WHEN aa.vencimento_ajustado IS NOT NULL THEN aa.vencimento_ajustado
                    WHEN upper(TRIM(BOTH FROM COALESCE(p.status_pagamento, ''::text))) = 'FREE'::text AND p.validade_free IS NOT NULL THEN p.validade_free
                    WHEN upper(TRIM(BOTH FROM COALESCE(p.status_pagamento, ''::text))) = 'PAGO'::text AND upper(COALESCE(hm.acao,''::text)) = 'CORTESIA'::text AND p.validade_fim > hm.validade_fim THEN p.validade_fim
                    WHEN hm.validade_fim IS NOT NULL THEN hm.validade_fim
                    WHEN p.validade_fim IS NOT NULL THEN p.validade_fim
                    WHEN p.data_ultimo_pagamento IS NOT NULL THEN p.data_ultimo_pagamento + c.dias_ciclo
                    ELSE NULL::date
                END AS vencimento_efetivo,
                CASE
                    WHEN aa.vencimento_ajustado IS NOT NULL THEN 'AJUSTE_ADMINISTRATIVO'::text
                    WHEN upper(TRIM(BOTH FROM COALESCE(p.status_pagamento, ''::text))) = 'FREE'::text AND p.validade_free IS NOT NULL THEN 'VALIDADE_FREE'::text
                    WHEN upper(TRIM(BOTH FROM COALESCE(p.status_pagamento, ''::text))) = 'PAGO'::text AND upper(COALESCE(hm.acao,''::text)) = 'CORTESIA'::text AND p.validade_fim > hm.validade_fim THEN 'PERFIL_VALIDADE_FIM'::text
                    WHEN hm.validade_fim IS NOT NULL THEN 'HISTORICO_FINANCEIRO'::text
                    WHEN p.validade_fim IS NOT NULL THEN 'PERFIL_VALIDADE_FIM'::text
                    WHEN p.data_ultimo_pagamento IS NOT NULL THEN 'ULTIMO_PAGAMENTO_MAIS_CICLO'::text
                    ELSE 'SEM_VENCIMENTO'::text
                END AS origem_vencimento
           FROM perfis p
             CROSS JOIN config c
             CROSS JOIN hoje h
             LEFT JOIN historico_mais_recente hm ON hm.perfil_id = p.id
             LEFT JOIN ajuste_ativo aa ON aa.perfil_id = p.id
        ), calculo_datas AS (
         SELECT b.perfil_id,
            b.nome,
            b.email,
            b.telefone,
            b.liberado_atual,
            b.status_pagamento,
            b.data_ultimo_pagamento,
            b.data_free,
            b.perfil_validade_inicio,
            b.perfil_validade_fim,
            b.validade_free,
            b.carencia_ate,
            b.valor_ultimo_pagamento,
            b.observacao_financeira,
            b.ultima_acao_financeira,
            b.historico_data_pagamento,
            b.historico_validade_inicio,
            b.historico_validade_fim,
            b.historico_criado_em,
            b.vencimento_original,
            b.vencimento_ajustado,
            b.motivo_ajuste_vencimento,
            b.tipo_ajuste,
            b.manter_proximos_ciclos,
            b.dia_fixo_vencimento,
            b.ajustado_em,
            b.valor_mensalidade,
            b.valor_inscricao,
            b.percentual_reinscricao,
            b.valor_reinscricao,
            b.dias_ciclo,
            b.multa_atraso_percentual,
            b.percentual_uso_pos_vencimento_mensal,
            b.dias_calculo_uso_mensal,
            b.dias_maximos_uso_pos_vencimento,
            b.dia_bloqueio_total,
            b.dia_inicio_reinscricao,
            b.avisar_um_dia_antes,
            b.data_atual,
            b.vencimento_efetivo,
            b.origem_vencimento,
                CASE
                    WHEN b.vencimento_efetivo IS NULL THEN NULL::integer
                    ELSE b.vencimento_efetivo - b.data_atual
                END AS dias_para_vencimento,
                CASE
                    WHEN b.vencimento_efetivo IS NULL THEN 0
                    WHEN b.data_atual > b.vencimento_efetivo THEN b.data_atual - b.vencimento_efetivo
                    ELSE 0
                END AS dias_atraso
           FROM base b
        ), calculo_valores AS (
         SELECT d.perfil_id,
            d.nome,
            d.email,
            d.telefone,
            d.liberado_atual,
            d.status_pagamento,
            d.data_ultimo_pagamento,
            d.data_free,
            d.perfil_validade_inicio,
            d.perfil_validade_fim,
            d.validade_free,
            d.carencia_ate,
            d.valor_ultimo_pagamento,
            d.observacao_financeira,
            d.ultima_acao_financeira,
            d.historico_data_pagamento,
            d.historico_validade_inicio,
            d.historico_validade_fim,
            d.historico_criado_em,
            d.vencimento_original,
            d.vencimento_ajustado,
            d.motivo_ajuste_vencimento,
            d.tipo_ajuste,
            d.manter_proximos_ciclos,
            d.dia_fixo_vencimento,
            d.ajustado_em,
            d.valor_mensalidade,
            d.valor_inscricao,
            d.percentual_reinscricao,
            d.valor_reinscricao,
            d.dias_ciclo,
            d.multa_atraso_percentual,
            d.percentual_uso_pos_vencimento_mensal,
            d.dias_calculo_uso_mensal,
            d.dias_maximos_uso_pos_vencimento,
            d.dia_bloqueio_total,
            d.dia_inicio_reinscricao,
            d.avisar_um_dia_antes,
            d.data_atual,
            d.vencimento_efetivo,
            d.origem_vencimento,
            d.dias_para_vencimento,
            d.dias_atraso,
            LEAST(GREATEST(d.dias_atraso, 0), d.dias_maximos_uso_pos_vencimento) AS dias_uso_pos_vencimento_cobrados,
            round(d.valor_mensalidade * d.multa_atraso_percentual / 100.0, 2) AS valor_multa_configurada,
            round(d.valor_mensalidade * d.percentual_uso_pos_vencimento_mensal / 100.0 / d.dias_calculo_uso_mensal::numeric, 4) AS valor_uso_pos_vencimento_por_dia
           FROM calculo_datas d
        ), resultado AS (
         SELECT v.perfil_id,
            v.nome,
            v.email,
            v.telefone,
            v.liberado_atual,
            v.status_pagamento,
            v.data_ultimo_pagamento,
            v.data_free,
            v.perfil_validade_inicio,
            v.perfil_validade_fim,
            v.validade_free,
            v.carencia_ate,
            v.valor_ultimo_pagamento,
            v.observacao_financeira,
            v.ultima_acao_financeira,
            v.historico_data_pagamento,
            v.historico_validade_inicio,
            v.historico_validade_fim,
            v.historico_criado_em,
            v.vencimento_original,
            v.vencimento_ajustado,
            v.motivo_ajuste_vencimento,
            v.tipo_ajuste,
            v.manter_proximos_ciclos,
            v.dia_fixo_vencimento,
            v.ajustado_em,
            v.valor_mensalidade,
            v.valor_inscricao,
            v.percentual_reinscricao,
            v.valor_reinscricao,
            v.dias_ciclo,
            v.multa_atraso_percentual,
            v.percentual_uso_pos_vencimento_mensal,
            v.dias_calculo_uso_mensal,
            v.dias_maximos_uso_pos_vencimento,
            v.dia_bloqueio_total,
            v.dia_inicio_reinscricao,
            v.avisar_um_dia_antes,
            v.data_atual,
            v.vencimento_efetivo,
            v.origem_vencimento,
            v.dias_para_vencimento,
            v.dias_atraso,
            v.dias_uso_pos_vencimento_cobrados,
            v.valor_multa_configurada,
            v.valor_uso_pos_vencimento_por_dia,
                CASE
                    WHEN v.dias_atraso >= 1 THEN v.valor_multa_configurada
                    ELSE 0::numeric
                END AS valor_multa_devida,
            round(v.valor_uso_pos_vencimento_por_dia * v.dias_uso_pos_vencimento_cobrados::numeric, 2) AS valor_uso_pos_vencimento_devido,
                CASE
                    WHEN v.dias_atraso >= v.dia_inicio_reinscricao THEN v.valor_reinscricao
                    ELSE 0::numeric
                END AS valor_reinscricao_devido,
                CASE
                    WHEN v.vencimento_efetivo IS NULL THEN 'SEM_VENCIMENTO'::text
                    WHEN v.status_pagamento = 'FREE'::text AND v.data_atual <= v.vencimento_efetivo THEN 'FREE_ATIVO'::text
                    WHEN v.status_pagamento = 'FREE'::text AND v.data_atual > v.vencimento_efetivo THEN 'FREE_VENCIDO'::text
                    WHEN v.dias_para_vencimento > 1 THEN 'REGULAR'::text
                    WHEN v.dias_para_vencimento = 1 THEN 'VENCE_AMANHA'::text
                    WHEN v.dias_para_vencimento = 0 THEN 'VENCE_HOJE'::text
                    WHEN v.dias_atraso = 1 THEN 'ATRASO_DIA_1'::text
                    WHEN v.dias_atraso = 2 THEN 'ATRASO_DIA_2'::text
                    WHEN v.dias_atraso = 3 THEN 'ATRASO_DIA_3'::text
                    WHEN v.dias_atraso = 4 THEN 'ATRASO_DIA_4'::text
                    WHEN v.dias_atraso >= v.dia_bloqueio_total AND v.dias_atraso < v.dia_inicio_reinscricao THEN 'BLOQUEADO'::text
                    WHEN v.dias_atraso >= v.dia_inicio_reinscricao THEN 'REINSCRICAO'::text
                    ELSE 'REGULAR'::text
                END AS fase_financeira,
                CASE
                    WHEN v.vencimento_efetivo IS NULL THEN false
                    WHEN v.status_pagamento = 'FREE'::text AND v.data_atual > v.vencimento_efetivo THEN true
                    WHEN v.dias_atraso >= v.dia_bloqueio_total THEN true
                    ELSE false
                END AS bloqueio_recomendado,
                CASE
                    WHEN v.vencimento_efetivo IS NULL THEN true
                    WHEN v.status_pagamento = 'FREE'::text AND v.data_atual > v.vencimento_efetivo THEN false
                    WHEN v.dias_atraso >= v.dia_bloqueio_total THEN false
                    ELSE true
                END AS liberar_sinais_recomendado,
                CASE
                    WHEN v.vencimento_efetivo IS NULL THEN true
                    WHEN v.status_pagamento = 'FREE'::text AND v.data_atual > v.vencimento_efetivo THEN false
                    WHEN v.dias_atraso >= v.dia_bloqueio_total THEN false
                    ELSE true
                END AS liberar_login_recomendado
           FROM calculo_valores v
        )
 SELECT perfil_id,
    nome,
    email,
    telefone,
    status_pagamento,
    liberado_atual,
    data_ultimo_pagamento,
    perfil_validade_inicio,
    perfil_validade_fim,
    validade_free,
    carencia_ate,
    historico_data_pagamento,
    historico_validade_inicio,
    historico_validade_fim,
    ultima_acao_financeira,
    vencimento_original,
    vencimento_ajustado,
    vencimento_efetivo,
    origem_vencimento,
    motivo_ajuste_vencimento,
    data_atual,
    dias_para_vencimento,
    dias_atraso,
    fase_financeira,
    valor_mensalidade,
    valor_inscricao,
    valor_reinscricao,
    valor_multa_devida,
    dias_uso_pos_vencimento_cobrados,
    valor_uso_pos_vencimento_por_dia,
    valor_uso_pos_vencimento_devido,
    valor_reinscricao_devido,
    round(valor_mensalidade + valor_multa_devida + valor_uso_pos_vencimento_devido + valor_reinscricao_devido, 2) AS valor_total_regularizacao,
    bloqueio_recomendado,
    liberar_sinais_recomendado,
    liberar_login_recomendado,
        CASE
            WHEN vencimento_efetivo IS NULL THEN 'Cadastro sem vencimento financeiro definido. Procure o administrador.'::text
            WHEN status_pagamento = 'FREE'::text AND data_atual <= vencimento_efetivo THEN ('Seu período gratuito está ativo até '::text || to_char(vencimento_efetivo::timestamp with time zone, 'DD/MM/YYYY'::text)) || '.'::text
            WHEN status_pagamento = 'FREE'::text AND data_atual > vencimento_efetivo THEN ('Seu período gratuito terminou em '::text || to_char(vencimento_efetivo::timestamp with time zone, 'DD/MM/YYYY'::text)) || '. Regularize sua inscrição para continuar utilizando o sistema.'::text
            WHEN dias_para_vencimento > 1 THEN ('Mensalidade regular. Próximo vencimento em '::text || to_char(vencimento_efetivo::timestamp with time zone, 'DD/MM/YYYY'::text)) || '.'::text
            WHEN dias_para_vencimento = 1 THEN ('Sua mensalidade vence amanhã, '::text || to_char(vencimento_efetivo::timestamp with time zone, 'DD/MM/YYYY'::text)) || '.'::text
            WHEN dias_para_vencimento = 0 THEN 'Sua mensalidade vence hoje. Efetue o pagamento para manter o acesso normalmente.'::text
            WHEN dias_atraso = 1 THEN 'Sua mensalidade está atrasada há 1 dia. Regularize para evitar o bloqueio do sistema.'::text
            WHEN dias_atraso = 2 THEN 'Sua mensalidade está atrasada há 2 dias. O acesso será bloqueado no 5º dia de atraso.'::text
            WHEN dias_atraso = 3 THEN 'Atenção: sua mensalidade está atrasada há 3 dias. Regularize o pagamento.'::text
            WHEN dias_atraso = 4 THEN 'Último aviso: seu acesso será bloqueado amanhã caso o pagamento não seja regularizado.'::text
            WHEN dias_atraso >= dia_bloqueio_total AND dias_atraso < dia_inicio_reinscricao THEN 'Acesso bloqueado por atraso. Regularize antes do 11º dia para evitar a taxa de reinscrição.'::text
            WHEN dias_atraso >= dia_inicio_reinscricao THEN 'Acesso bloqueado. Para retornar ao sistema, é necessário regularizar a mensalidade e a taxa de reinscrição.'::text
            ELSE 'Situação financeira em análise.'::text
        END AS mensagem_financeira
   FROM resultado r;
-- Mensagens financeiras automáticas não publicam valores monetários, nem cálculos legados.
CREATE OR REPLACE VIEW public.vw_avisos_financeiros_planejados WITH (security_invoker=true) AS
 SELECT f.perfil_id,
    f.nome,
    f.email,
    f.status_pagamento,
    f.vencimento_efetivo,
    f.dias_para_vencimento,
    f.dias_atraso,
    f.fase_financeira,
    (('FINANCEIRO:'::text || f.perfil_id::text) || ':'::text) || COALESCE(to_char(f.vencimento_efetivo::timestamp with time zone, 'YYYY-MM-DD'::text), 'SEM-DATA'::text) AS referencia,
    CASE WHEN f.fase_financeira='BLOQUEADO' THEN 'ASSINATURA PAGA EM ATRASO'::text WHEN modelo.titulo ~* '(R[[:space:]]*[$]|BRL|\mREAIS\M|[{][[:space:]]*valor|[0-9]+[,.][0-9]{2})' THEN 'AVISO FINANCEIRO'::text ELSE modelo.titulo END AS titulo,
    CASE
 WHEN f.fase_financeira='BLOQUEADO' THEN 'O período de carência da assinatura paga terminou. Consulte o painel financeiro para verificar a situação e regularizar sua assinatura.'::text
 WHEN f.fase_financeira='REINSCRICAO' THEN 'Sua assinatura está pendente de regularização e reinscrição. Consulte o painel financeiro para verificar as condições atuais.'::text
 WHEN COALESCE(modelo.mensagem_template,'') ~* '(R[[:space:]]*[$]|BRL|\mREAIS\M|[{][[:space:]]*valor|[0-9]+[,.][0-9]{2})' THEN 'Consulte o painel financeiro para verificar as condições atuais da sua assinatura.'::text
 WHEN NULLIF(TRIM(BOTH FROM modelo.mensagem_template), ''::text) IS NULL THEN f.mensagem_financeira
 ELSE replace(replace(replace(modelo.mensagem_template, '{vencimento}', COALESCE(to_char(f.vencimento_efetivo::timestamp with time zone, 'DD/MM/YYYY'), '')), '{dias_atraso}', COALESCE(f.dias_atraso::text,'0')), '{nome}', COALESCE(f.nome,''))
 END AS mensagem,
 modelo.prioridade,
    modelo.obrigatorio,
    modelo.descartavel,
    modelo.bloquear_sinais,
    modelo.bloquear_login,
    modelo.tipo_acao,
    modelo.texto_botao_acao,
    modelo.url_acao,
    f.valor_mensalidade,
    f.valor_multa_devida,
    f.valor_uso_pos_vencimento_devido,
    f.valor_reinscricao_devido,
    f.valor_total_regularizacao
   FROM vw_estado_financeiro f
     JOIN modelos_avisos_financeiros modelo ON modelo.fase_financeira = f.fase_financeira AND modelo.ativo = true
  WHERE f.fase_financeira = ANY (ARRAY['VENCE_AMANHA'::text, 'VENCE_HOJE'::text, 'ATRASO_DIA_1'::text, 'ATRASO_DIA_2'::text, 'ATRASO_DIA_3'::text, 'ATRASO_DIA_4'::text, 'BLOQUEADO'::text, 'REINSCRICAO'::text, 'FREE_VENCIDO'::text]);
-- Remover da fila de todos os associados apenas avisos financeiros automáticos vencidos,
-- preservando registro de auditoria e todos os demais avisos e pagamentos.
UPDATE public.avisos a SET ativo=false,fim=now(),atualizado_em=now()
WHERE a.ativo AND a.origem='FINANCEIRO' AND NOT COALESCE(a.override_manual,false)
AND NOT EXISTS (SELECT 1 FROM public.vw_avisos_financeiros_planejados p
  WHERE p.perfil_id=a.usuario_id AND p.referencia=a.referencia AND p.fase_financeira=a.fase_financeira
    AND NOT mrg_cortesia_priv.vigente(p.perfil_id));
-- Atualizar somente o texto de avisos automáticos ainda vigentes, sem reabrir leituras.
UPDATE public.avisos a
SET titulo=p.titulo,mensagem=p.mensagem,atualizado_em=now()
FROM public.vw_avisos_financeiros_planejados p
WHERE a.ativo AND a.origem='FINANCEIRO' AND NOT COALESCE(a.override_manual,false)
  AND p.perfil_id=a.usuario_id AND p.referencia=a.referencia AND p.fase_financeira=a.fase_financeira
  AND NOT mrg_cortesia_priv.vigente(p.perfil_id)
  AND (a.titulo,a.mensagem) IS DISTINCT FROM (p.titulo,p.mensagem);
-- No próximo login, o sincronizador existente cria ou atualiza apenas o aviso devido.
CREATE OR REPLACE FUNCTION public.buscar_avisos_usuario()
 RETURNS TABLE(id bigint, titulo text, mensagem text, prioridade integer, obrigatorio boolean, descartavel boolean)
 LANGUAGE sql
 SECURITY DEFINER
AS $function$

select

a.id,

a.titulo,

a.mensagem,

a.prioridade,

a.obrigatorio,

a.descartavel

from public.avisos a

where

a.ativo=true

and now()>=a.inicio

and (a.fim is null or now()<=a.fim)

and (

a.destino='todos'

or

(a.destino='usuario' and a.usuario_id=auth.uid())

)


-- Avisos automáticos desatualizados deixam de ser exibidos, inclusive antes da sincronização do login.
and (
  a.origem IS DISTINCT FROM 'FINANCEIRO' OR COALESCE(a.override_manual,false)
  OR EXISTS (SELECT 1 FROM public.vw_avisos_financeiros_planejados p
      WHERE p.perfil_id=a.usuario_id AND p.referencia=a.referencia AND p.fase_financeira=a.fase_financeira
        AND NOT mrg_cortesia_priv.vigente(p.perfil_id))
)

and (

a.descartavel=false

or

not exists(

select 1

from public.avisos_lidos l

where

l.aviso_id=a.id

and l.usuario_id=auth.uid()

)

)

order by

a.prioridade desc,

a.created_at desc;

$function$;


-- Revisão diária após a virada do dia de Brasília (UTC-3).
-- Apenas avisos automáticos antigos são desativados; novos avisos são gerados pelo
-- sincronizador existente na consulta de login, conforme a situação real.
SELECT cron.schedule('mrg-limpar-avisos-financeiros-obsoletos-r22','5 3 * * *', $mrgjob$
UPDATE public.avisos a SET ativo=false,fim=now(),atualizado_em=now()
WHERE a.ativo AND a.origem='FINANCEIRO' AND NOT COALESCE(a.override_manual,false)
AND NOT EXISTS (SELECT 1 FROM public.vw_avisos_financeiros_planejados p
  WHERE p.perfil_id=a.usuario_id AND p.referencia=a.referencia AND p.fase_financeira=a.fase_financeira
    AND NOT mrg_cortesia_priv.vigente(p.perfil_id));
$mrgjob$);
