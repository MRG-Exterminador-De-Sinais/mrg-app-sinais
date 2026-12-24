CREATE TABLE mrg_comunidade_priv.cadastros_entrada (
 perfil uuid PRIMARY KEY REFERENCES public.perfis(id) ON DELETE CASCADE,
 criado_em timestamptz NOT NULL DEFAULT now(),
 ativado_em timestamptz
);
ALTER TABLE mrg_comunidade_priv.cadastros_entrada ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON mrg_comunidade_priv.cadastros_entrada FROM PUBLIC, anon, authenticated;

CREATE FUNCTION mrg_comunidade_priv.registrar_entrada_comunidade()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_nome text; v_fone text; v_liberado uuid;
BEGIN
 IF TG_OP='INSERT' THEN
   -- A origem é capturada exclusivamente na criação da conta, nunca a partir de metadados atualizados ou JWT.
   IF coalesce(NEW.raw_user_meta_data->>'origem_cadastro','') <> 'mrg_pre_cadastro_v1' THEN RETURN NEW; END IF;
   IF NOT coalesce((SELECT novos_cadastros_abertos FROM public.configuracao_acesso_mrg WHERE id=1),false) THEN
     RAISE EXCEPTION 'CADASTRO_MRG_FECHADO';
   END IF;
   v_nome:=btrim(coalesce(NEW.raw_user_meta_data->>'nome',''));
   v_fone:=coalesce(NEW.raw_user_meta_data->>'telefone','');
   IF char_length(v_nome)>120 OR v_nome !~ '^[[:alpha:]][[:alpha:]''’-]*( [[:alpha:]][[:alpha:]''’-]*)+$' THEN
     RAISE EXCEPTION 'NOME_MRG_INVALIDO';
   END IF;
   IF v_fone !~ '^[1-9][0-9]9[0-9]{8}$' OR NEW.email IS NULL OR NEW.email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' THEN
     RAISE EXCEPTION 'CONTATO_MRG_INVALIDO';
   END IF;
   INSERT INTO mrg_comunidade_priv.cadastros_entrada(perfil) VALUES(NEW.id);
 END IF;
 -- Com autoconfirmação atual, ativa quando Auth marca a conta confirmada.
 -- Se futuramente Confirm Email for habilitado, espera a verificação normal.
 IF NEW.email_confirmed_at IS NOT NULL THEN
   UPDATE mrg_comunidade_priv.cadastros_entrada
     SET ativado_em=now()
     WHERE perfil=NEW.id AND ativado_em IS NULL
     RETURNING perfil INTO v_liberado;
   IF v_liberado IS NOT NULL THEN
     INSERT INTO mrg_comunidade_priv.piloto(perfil,ativo)
       SELECT p.id,true FROM public.perfis p WHERE p.id=NEW.id
       AND NOT coalesce(p.bloqueio_administrativo,false) AND NOT coalesce(p.cadastro_inativo,false)
       AND upper(coalesce(p.nivel_acesso,''))='CADASTRADO'
       ON CONFLICT(perfil) DO NOTHING;
   END IF;
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION mrg_comunidade_priv.registrar_entrada_comunidade() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER zz_mrg_cadastro_comunidade_v1
 AFTER INSERT OR UPDATE OF email_confirmed_at ON auth.users
 FOR EACH ROW EXECUTE FUNCTION mrg_comunidade_priv.registrar_entrada_comunidade();
-- Única alteração na função de contrato: P1 para cadastro integrado ativo. Todas as outras branches permanecem idênticas.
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
        -- Abertura exclusiva de P1 para novas contas do formulário integrado, sem plano FREE.
        v_pagina_1 := EXISTS (
          SELECT 1 FROM mrg_comunidade_priv.cadastros_entrada c
          JOIN mrg_comunidade_priv.piloto m ON m.perfil=c.perfil AND m.ativo
          WHERE c.perfil=auth.uid() AND c.ativado_em IS NOT NULL
        );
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
$function$;
