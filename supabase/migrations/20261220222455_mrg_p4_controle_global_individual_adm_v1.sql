-- P4: controles independentes da vigência financeira. A chave geral existente permanece como está.
CREATE TABLE mrg_private.p4_controle_associados_v1 (
 perfil_id uuid PRIMARY KEY REFERENCES public.perfis(id) ON DELETE CASCADE,
 permitido boolean NOT NULL,
 atualizado_em timestamptz NOT NULL DEFAULT now(),
 atualizado_por uuid NOT NULL
);
ALTER TABLE mrg_private.p4_controle_associados_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE mrg_private.p4_controle_associados_v1 FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.mrg_p4_associado_autorizado_v1()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
 SELECT EXISTS(
 SELECT 1 FROM public.perfis p JOIN auth.users u ON u.id=p.id
 LEFT JOIN mrg_private.p4_controle_associados_v1 x ON x.perfil_id=p.id
 JOIN public.configuracao_acesso_mrg c ON c.id=1
 CROSS JOIN LATERAL (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS hoje,
  coalesce(p.pro_ultimo_vencimento,p.validade_fim) AS vencimento) d
 CROSS JOIN LATERAL (SELECT (p.liberado IS TRUE AND d.vencimento IS NOT NULL
  AND (d.hoje <= d.vencimento OR d.hoje <= coalesce(p.carencia_ate,d.vencimento+coalesce(c.carencia_pro_dias,2)))) AS pro_vigente) a
 WHERE p.id=auth.uid() AND u.email_confirmed_at IS NOT NULL
 AND lower(u.email)=lower(coalesce(auth.jwt()->>'email',''))
 AND NOT coalesce(p.bloqueio_administrativo,false)
 AND coalesce(p.nivel_acesso,'')<>'BLOQUEADO'
 AND NOT EXISTS (SELECT 1 FROM mrg_adm_teste_priv.free_teste f WHERE f.perfil_id=p.id)
 AND NOT coalesce((public.mrg_meu_contrato_vigente()->>'pendente')::boolean,false)
 AND CASE WHEN x.permitido IS NOT NULL
     THEN x.permitido AND (a.pro_vigente OR coalesce(mrg_cortesia_priv.ativa(p.id),false))
     ELSE coalesce(c.p4_disponivel,false) AND a.pro_vigente
 END);
$$;
REVOKE ALL ON FUNCTION public.mrg_p4_associado_autorizado_v1() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mrg_p4_associado_autorizado_v1() TO authenticated;

CREATE FUNCTION public.admin_mrg_p4_controle_v1(p_acao text DEFAULT 'estado',p_perfil_id uuid DEFAULT NULL,p_ativo boolean DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_global boolean; v_excecoes jsonb; v_pilotos jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM auth.users WHERE id=auth.uid() AND lower(email)='maiconrodrigoguth@gmail.com') THEN
  RAISE EXCEPTION 'APENAS_ADMINISTRADOR' USING ERRCODE='42501';
 END IF;
 IF p_acao='global' THEN
  IF p_ativo IS NULL THEN RAISE EXCEPTION 'ESTADO_INVALIDO'; END IF;
  UPDATE public.configuracao_acesso_mrg SET p4_disponivel=p_ativo,atualizado_em=now() WHERE id=1;
  IF NOT FOUND THEN RAISE EXCEPTION 'CONFIGURACAO_NAO_ENCONTRADA'; END IF;
 ELSIF p_acao IN ('individual','automatico') THEN
  IF p_perfil_id IS NULL OR NOT EXISTS(SELECT 1 FROM public.perfis WHERE id=p_perfil_id) THEN RAISE EXCEPTION 'PERFIL_NAO_ENCONTRADO'; END IF;
  IF p_perfil_id=auth.uid() THEN RAISE EXCEPTION 'PREVIA_ADM_PRESERVADA'; END IF;
  IF p_acao='automatico' THEN
   DELETE FROM mrg_private.p4_controle_associados_v1 WHERE perfil_id=p_perfil_id;
  ELSE
   IF p_ativo IS NULL THEN RAISE EXCEPTION 'ESTADO_INVALIDO'; END IF;
   INSERT INTO mrg_private.p4_controle_associados_v1(perfil_id,permitido,atualizado_por)
   VALUES(p_perfil_id,p_ativo,auth.uid())
   ON CONFLICT(perfil_id) DO UPDATE SET permitido=excluded.permitido,atualizado_em=now(),atualizado_por=auth.uid();
  END IF;
 ELSIF p_acao IS DISTINCT FROM 'estado' THEN
  RAISE EXCEPTION 'ACAO_INVALIDA';
 END IF;
 SELECT coalesce(p4_disponivel,false) INTO STRICT v_global FROM public.configuracao_acesso_mrg WHERE id=1;
 SELECT coalesce(jsonb_agg(jsonb_build_object('perfil_id',perfil_id,'permitido',permitido)),'[]'::jsonb) INTO v_excecoes FROM mrg_private.p4_controle_associados_v1;
 SELECT coalesce(jsonb_agg(perfil_id),'[]'::jsonb) INTO v_pilotos FROM mrg_private.p4_pilotos_v1 WHERE ativo;
 RETURN jsonb_build_object('global',v_global,'excecoes',v_excecoes,'pilotos',v_pilotos);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_mrg_p4_controle_v1(text,uuid,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mrg_p4_controle_v1(text,uuid,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.mrg_p4_elite_autorizar_nativo_v1()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT (select auth.uid()) IS NOT NULL AND EXISTS (
  SELECT 1 FROM mrg_private.p4_pilotos_v1 x
  JOIN mrg_parceria_v1.acesso a ON a.usuario=x.perfil_id AND a.ativo IS TRUE
  JOIN public.perfis p ON p.id=x.perfil_id
  JOIN auth.users u ON u.id=x.perfil_id
  WHERE x.perfil_id=(select auth.uid()) AND x.ativo
    AND NOT EXISTS(SELECT 1 FROM mrg_private.p4_controle_associados_v1 z WHERE z.perfil_id=x.perfil_id AND z.permitido IS FALSE)
    AND u.email_confirmed_at IS NOT NULL
    AND lower(u.email)=lower(coalesce((select auth.jwt())->>'email',''))
    AND p.liberado IS TRUE
    AND NOT coalesce(p.bloqueio_administrativo,false)
    AND coalesce(p.nivel_acesso,'')<>'BLOQUEADO'
    AND NOT EXISTS(SELECT 1 FROM mrg_adm_teste_priv.free_teste f WHERE f.perfil_id=x.perfil_id)
    AND (p.nivel_acesso IN ('PRO_ATIVO','PRO_CARENCIA') OR mrg_cortesia_priv.ativa(x.perfil_id))
    AND NOT coalesce((public.mrg_meu_contrato_vigente()->>'pendente')::boolean,false)
 );
$function$
;
CREATE OR REPLACE FUNCTION public.obter_acesso_mrg()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_perfil public.perfis%ROWTYPE;
    v_config public.configuracao_acesso_mrg%ROWTYPE;

    v_hoje date;
    v_agora timestamptz;
    v_nivel text;

    v_pagina_1 boolean := false;
    v_pagina_2 boolean := false;
    v_pagina_3 boolean := false;
    v_pagina_4 boolean := false;

    v_regime_free boolean := false;
    v_bloqueado boolean := false;

    v_limite_segundos integer := 7200;
    v_usados integer := 0;
    v_restantes integer := 0;

    v_ciclo_iniciado boolean := false;
    v_ciclo_ativo boolean := false;
    v_reinscricao boolean := false;

    v_contrato jsonb;
    v_contrato_pendente boolean := false;

    v_free_encerrado boolean := false;
    v_cadastro_inativo boolean := false;
    v_whatsapp_adm text;
    v_mostrar_contato boolean := false;
    v_cortesia_inicio timestamptz;
    v_cortesia_fim timestamptz;
    v_cortesia_ativa boolean := false;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'USUARIO_NAO_AUTENTICADO';
    END IF;

    v_agora := now();
    v_hoje := (CURRENT_TIMESTAMP AT TIME ZONE 'America/Sao_Paulo')::date;

    -- Mantém o recálculo financeiro já existente.
    PERFORM public.fn_mrg_recalcular_nivel_acesso(auth.uid());

    -- Aplica as novas regras temporais do FREE.
    PERFORM public.fn_mrg_atualizar_estado_free_perfil(auth.uid());

    SELECT *
      INTO v_config
      FROM public.configuracao_acesso_mrg
     WHERE id = 1;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'CONFIGURACAO_ACESSO_NAO_ENCONTRADA';
    END IF;

    SELECT *
      INTO v_perfil
      FROM public.perfis
     WHERE id = auth.uid();

    IF NOT FOUND THEN
        RAISE EXCEPTION 'PERFIL_NAO_ENCONTRADO';
    END IF;

    SELECT t.inicio_em,t.fim_em INTO v_cortesia_inicio,v_cortesia_fim
      FROM mrg_cortesia_priv.iniciais t WHERE t.perfil_id=auth.uid();
    v_cortesia_ativa := COALESCE(mrg_cortesia_priv.ativa(auth.uid()),false);
    IF EXISTS(SELECT 1 FROM mrg_adm_teste_priv.free_teste WHERE perfil_id=auth.uid()) THEN v_cortesia_ativa:=false; END IF;
    v_nivel := COALESCE(v_perfil.nivel_acesso,'CADASTRADO');
    v_free_encerrado := COALESCE(v_perfil.free_encerrado_definitivo,false);
    v_cadastro_inativo := COALESCE(v_perfil.cadastro_inativo,false);
    v_whatsapp_adm := NULLIF(trim(v_config.whatsapp_adm),'');

    v_bloqueado :=
        COALESCE(v_perfil.bloqueio_administrativo,false)
        OR v_nivel = 'BLOQUEADO';

    IF v_bloqueado THEN
        v_nivel := 'BLOQUEADO';
        v_pagina_1 := false;
        v_pagina_2 := false;
        v_pagina_3 := false;
        v_regime_free := false;

    ELSIF v_cortesia_ativa THEN
        -- Somente o contrato de acesso é PRO; financeiro e perfil-base permanecem FREE.
        v_nivel := 'PRO_ATIVO';
        v_pagina_1 := true;
        v_pagina_2 := true;
        v_pagina_3 := true;
        v_regime_free := false;

    ELSIF v_nivel IN ('PRO_ATIVO','PRO_CARENCIA') THEN
        v_pagina_1 := true;
        v_pagina_2 := true;
        v_pagina_3 := true;
        v_regime_free := false;

    ELSIF v_free_encerrado OR v_cadastro_inativo THEN
        -- Encerramento FREE não é bloqueio disciplinar.
        v_pagina_1 := false;
        v_pagina_2 := false;
        v_pagina_3 := false;
        v_regime_free := false;

    ELSIF v_nivel IN ('FREE','PRO_VENCIDO_FREE','FREE_REINSCRICAO') THEN
        v_pagina_1 := true;
        v_pagina_3 := false;
        v_regime_free := true;
        v_reinscricao := (v_nivel = 'FREE_REINSCRICAO');

        v_limite_segundos := COALESCE(v_config.free_minutos_dia,120) * 60;

        SELECT COALESCE(segundos_consumidos,0)
          INTO v_usados
          FROM public.mrg_free_consumo_diario
         WHERE perfil_id = auth.uid()
           AND data = v_hoje;

        v_usados := COALESCE(v_usados,0);
        v_restantes := GREATEST(v_limite_segundos - v_usados,0);

        IF v_perfil.free_ciclo_inicio IS NULL THEN
            v_ciclo_iniciado := false;
            v_ciclo_ativo := false;
            v_pagina_2 := (v_restantes > 0);
        ELSE
            v_ciclo_iniciado := true;
            v_ciclo_ativo := (
                v_hoje BETWEEN
                    v_perfil.free_ciclo_inicio
                    AND v_perfil.free_ciclo_fim
            );
            v_pagina_2 := (v_ciclo_ativo AND v_restantes > 0);
        END IF;

    ELSE
        v_nivel := 'CADASTRADO';
        v_pagina_1 := false;
        v_pagina_2 := false;
        v_pagina_3 := false;
        v_regime_free := false;
    END IF;

    -- P4 segue P3, com disponibilidade geral e exceções individuais.
    v_pagina_4 := public.mrg_p4_associado_autorizado_v1() OR COALESCE(public.mrg_p4_elite_previa_adm(),false) OR public.mrg_p4_elite_autorizar_nativo_v1();

    -- Contrato obrigatório apenas restringe P2/P3 e também P4.
    v_contrato := public.mrg_meu_contrato_vigente();
    v_contrato_pendente := COALESCE((v_contrato->>'pendente')::boolean,false);

    IF v_contrato_pendente AND v_pagina_1 THEN
        v_pagina_2 := false;
        v_pagina_3 := false;
        v_pagina_4 := false;
    END IF;

    v_pagina_4 := v_pagina_4 AND v_pagina_3;

    v_mostrar_contato :=
        (v_free_encerrado OR v_cadastro_inativo)
        AND NOT v_bloqueado
        AND v_nivel NOT IN ('PRO_ATIVO','PRO_CARENCIA');

    RETURN jsonb_build_object(
        'contrato', 'MRG_ACESSO',
        'versao_contrato', 5,
        'consultado_em', v_agora,
        'data_servidor', v_hoje,
        'nivel_acesso', v_nivel,
        'aguardando_ativacao',
            (
                v_nivel = 'CADASTRADO'
                AND NOT v_free_encerrado
                AND NOT v_cadastro_inativo
            ),
        'bloqueado', v_bloqueado,
        'regime_free', v_regime_free,
        'cortesia_inicial', jsonb_build_object('concedida',v_cortesia_inicio IS NOT NULL,'ativa',v_cortesia_ativa,'inicio_em',v_cortesia_inicio,'fim_em',v_cortesia_fim),
        'aviso_pos_carencia', CASE
            WHEN v_regime_free AND NOT v_cortesia_ativa AND NOT v_bloqueado
             AND v_nivel IN ('PRO_VENCIDO_FREE','FREE_REINSCRICAO')
             AND COALESCE(v_perfil.pro_ultimo_vencimento,v_perfil.validade_fim) IS NOT NULL
             AND v_hoje > COALESCE(v_perfil.carencia_ate,COALESCE(v_perfil.pro_ultimo_vencimento,v_perfil.validade_fim)+COALESCE(v_config.carencia_pro_dias,2))
            THEN jsonb_build_object(
              'referencia',COALESCE(v_perfil.pro_ultimo_vencimento,v_perfil.validade_fim)::text || ':' || COALESCE(v_perfil.carencia_ate,COALESCE(v_perfil.pro_ultimo_vencimento,v_perfil.validade_fim)+COALESCE(v_config.carencia_pro_dias,2))::text,
              'mensagem','Seu período de carência terminou. Você está no acesso FREE (P1 e P2), conforme os limites existentes. Para voltar a acessar a página P3, entre em contato com o administrador e mantenha sua mensalidade em dia.'
            ) ELSE NULL END,
        'pagina_1', v_pagina_1,
        'pagina_2', v_pagina_2,
        'pagina_3', v_pagina_3,
        'pagina_4', v_pagina_4,

        'pro_mais_mercado', jsonb_build_object(
            'ativo', COALESCE(v_perfil.pro_mais_mercado_ativo,false),
            'inicio', v_perfil.pro_mais_mercado_inicio,
            'validade_fim', v_perfil.pro_mais_mercado_fim,
            'sem_carencia', true,
            'acesso_agora', v_pagina_4
        ),

        'free_encerrado_definitivo', v_free_encerrado,
        'cadastro_inativo', v_cadastro_inativo,

        'contato_adm', jsonb_build_object(
            'mostrar', v_mostrar_contato,
            'mensagem',
                CASE WHEN v_mostrar_contato
                    THEN 'Copie esse contato e chame o ADM no WhatsApp.'
                    ELSE NULL
                END,
            'whatsapp',
                CASE WHEN v_mostrar_contato
                    THEN v_whatsapp_adm
                    ELSE NULL
                END
        ),

        'contrato_usuario', v_contrato,
        'contrato_obrigatorio_pendente', v_contrato_pendente,

        'pro', jsonb_build_object(
            'validade_inicio', v_perfil.validade_inicio,
            'validade_fim', v_perfil.validade_fim,
            'carencia_ate', v_perfil.carencia_ate,
            'ultimo_vencimento', v_perfil.pro_ultimo_vencimento,
            'reinscricao_necessaria', v_reinscricao,
            'limite_reinscricao_dias',
                COALESCE(v_config.limite_reinscricao_dias,30)
        ),

        'free', jsonb_build_object(
            'dias_permitidos',
                COALESCE(
                    v_perfil.free_dias_permitidos,
                    v_config.free_dias_ciclo,
                    10
                ),
            'ciclo_iniciado', v_ciclo_iniciado,
            'ciclo_ativo', v_ciclo_ativo,
            'ciclo_inicio', v_perfil.free_ciclo_inicio,
            'ciclo_fim', v_perfil.free_ciclo_fim,
            'primeiro_inicio_em', v_perfil.free_primeiro_inicio_em,
            'ciclos_usados', COALESCE(v_perfil.free_ciclos_usados,0),
            'max_ciclos', COALESCE(v_config.free_max_ciclos,2),
            'prazo_total_dias', COALESCE(v_config.free_prazo_total_dias,60),
            'encerrado_definitivo', v_free_encerrado,
            'encerrado_em', v_perfil.free_encerrado_em,
            'minutos_limite_dia', COALESCE(v_config.free_minutos_dia,120),
            'segundos_usados_hoje',
                CASE WHEN v_regime_free THEN v_usados ELSE 0 END,
            'segundos_restantes_hoje',
                CASE WHEN v_regime_free THEN v_restantes ELSE 0 END,
            'minutos_restantes_hoje',
                CASE
                    WHEN v_regime_free THEN CEIL(v_restantes / 60.0)
                    ELSE 0
                END,
            'mostrar_aviso_2_minutos',
                (
                    v_regime_free
                    AND v_restantes > 0
                    AND v_restantes <= 120
                )
        ),

        'sistema', jsonb_build_object(
            'novos_cadastros_abertos', v_config.novos_cadastros_abertos,
            'novos_pro_automaticos', v_config.novos_pro_automaticos,
            'renovacao_ex_pro_automatica', v_config.renovacao_ex_pro_automatica
        )
    );
END;
$function$
;
CREATE OR REPLACE FUNCTION public.mrg_p4_elite_ler_bloco(p_bloco text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE c jsonb; v_payload jsonb; v_completo boolean; v_piloto boolean; v_previa boolean;
BEGIN
 IF auth.uid() IS NULL OR p_bloco IS NULL OR p_bloco NOT IN ('norte_ultimos10','projecoes_painel','elite_janela','elite_historico','elite_painel') THEN RETURN NULL; END IF;
 v_previa:=coalesce(public.mrg_p4_elite_previa_adm(),false);
 v_piloto:=public.mrg_p4_elite_autorizar_nativo_v1();
 IF NOT (v_previa OR v_piloto) THEN
  c:=public.obter_acesso_mrg();
  IF NOT coalesce((c->>'pagina_3')::boolean,false) OR NOT coalesce((c->>'pagina_4')::boolean,false) THEN RETURN NULL; END IF;
 END IF;
 IF p_bloco IN ('elite_janela','elite_historico') AND NOT (v_previa OR v_piloto) AND NOT coalesce(public.mrg_elite_tem_acesso(auth.uid()),false) THEN RETURN NULL; END IF;
 IF p_bloco='elite_painel' THEN
   IF v_piloto THEN RETURN jsonb_build_object('possui_acesso',true,'tipo','TESTE'); END IF;
   SELECT to_jsonb(p) INTO v_payload FROM public.mrg_elite_meu_painel() p;
   RETURN v_payload;
 END IF;
 IF p_bloco='norte_ultimos10' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(x)-'id' ORDER BY x.fechada_em DESC,x.id DESC),'[]'::jsonb)
   INTO v_payload FROM (
     SELECT id,rodada_base,previsao,resultado,fechada_em FROM mrg_private.p4_previsoes_analista_v1
     WHERE resultado IS NOT NULL ORDER BY fechada_em DESC,id DESC LIMIT 10
   ) x;
   RETURN v_payload;
 END IF;
 IF p_bloco='elite_janela' THEN
  SELECT (to_jsonb(j)-'estimativas')||jsonb_build_object('estimativas',case when jsonb_typeof(j.estimativas->'acompanhamento_v1')='object' and j.estimativas->'acompanhamento_v1'<>'{}'::jsonb
 then j.estimativas
 else coalesce(j.estimativas,'{}'::jsonb)||jsonb_build_object('acompanhamento_v1',
  mrg_private.elite_maiores_observadas_v1(true,j.inicio_restrita,j.fim_restrita,j.inicio_ampliada,j.fim_ampliada,j.inicio_extensa,j.fim_extensa)) end)
  INTO v_payload FROM (
    SELECT inicio_restrita,fim_restrita,inicio_ampliada,fim_ampliada,inicio_extensa,fim_extensa,status,validade_ate,estimativas
    FROM public.mrg_elite_janelas_milionaria_apostaboom
    WHERE status IN ('AGUARDANDO','ATIVA') AND validade_ate>now()
    ORDER BY inicio_restrita ASC LIMIT 1
  ) j;
  RETURN v_payload;
 ELSIF p_bloco='elite_historico' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(h) ORDER BY h.encerrado_em DESC),'[]'::jsonb) INTO v_payload FROM (
    SELECT encerrado_em,inicio_exibido,fim_exibido,situacao,maior_multiplicador,posicao_resultado,faixas_resultados
    FROM public.mrg_elite_historico_milionaria_apostaboom ORDER BY encerrado_em DESC LIMIT 20
  ) h;
  RETURN v_payload;
 END IF;
 SELECT b.payload INTO v_payload FROM public.mrg_p4_blocos_apostaboom b WHERE b.bloco=p_bloco;
 IF p_bloco='projecoes_painel' THEN
  v_completo:=(coalesce(public.mrg_adm_3_admin_ok(),false) AND NOT EXISTS(SELECT 1 FROM mrg_adm_teste_priv.free_teste WHERE perfil_id=auth.uid()))
  OR EXISTS(SELECT 1 FROM mrg_projecoes_priv.autorizacoes WHERE perfil_id=auth.uid());
  IF jsonb_typeof(v_payload) IS DISTINCT FROM 'object' THEN RETURN NULL; END IF;
  v_payload:=v_payload-'permitido'-'completo';
  IF NOT v_completo THEN v_payload:=v_payload-'lista'; END IF;
  RETURN v_payload||jsonb_build_object('permitido',true,'completo',v_completo);
 END IF;
 RETURN v_payload;
END
$function$
;
CREATE POLICY p4_associado_leitura_v1 ON public.controle_envio_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.executor_rosa_resultados_app_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.leituras_ao_vivo_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.mrg_analista_snapshot_app_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.mrg_analista_velas_24h_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.mrg_milionarias_1k_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.mrg_p3_padroes_resumo_v1_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.rosas_detalhes_app_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.rosas_por_hora_app_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.sinais_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.surf_roxo_resultados_app_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.surf_roxo_resultados_v2_app_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
CREATE POLICY p4_associado_leitura_v1 ON public.ultimas_velas_app_apostaboom FOR SELECT TO authenticated USING ((SELECT public.mrg_p4_associado_autorizado_v1()));
