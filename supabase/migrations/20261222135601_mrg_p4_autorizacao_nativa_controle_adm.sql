-- P4: unifica autorização nativa com a regra existente do painel ADM.
-- Mantém o tratamento nominal de piloto exclusivamente no painel 1K.
-- Não altera P1/P2/P3, financeiro, RLS, links oficiais ou permissões de edição.
set local lock_timeout = '5s';
set local statement_timeout = '30s';

CREATE OR REPLACE FUNCTION mrg_private.p4_piloto_autorizado_interno_v1()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY INVOKER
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
$function$;
REVOKE ALL ON FUNCTION mrg_private.p4_piloto_autorizado_interno_v1() FROM PUBLIC, anon, authenticated, service_role;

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
 v_piloto:=mrg_private.p4_piloto_autorizado_interno_v1();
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
$function$;

CREATE OR REPLACE FUNCTION public.mrg_p4_elite_autorizar_nativo_v1()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
 SELECT auth.uid() IS NOT NULL AND (
   coalesce(public.mrg_p4_elite_previa_adm(),false)
   OR coalesce(public.mrg_p4_associado_autorizado_v1(),false)
   OR coalesce(mrg_private.p4_piloto_autorizado_interno_v1(),false)
 );
$function$;
REVOKE ALL ON FUNCTION public.mrg_p4_elite_autorizar_nativo_v1() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.mrg_p4_elite_autorizar_nativo_v1() TO authenticated;
