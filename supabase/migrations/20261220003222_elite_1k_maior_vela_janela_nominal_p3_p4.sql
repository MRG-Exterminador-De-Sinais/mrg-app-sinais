-- 1K: leitura da maior vela confirmada da janela nominal. Não avalia acertos, não grava e não muda a margem.
create or replace function mrg_private.elite_maiores_observadas_v1(
  p_boom boolean,
  p_inicio20 timestamptz,p_fim20 timestamptz,
  p_inicio60 timestamptz,p_fim60 timestamptz,
  p_inicio120 timestamptz,p_fim120 timestamptz
) returns jsonb language sql stable security invoker set search_path to ''
as $observadas$
 select coalesce(jsonb_object_agg(w.faixa,jsonb_build_object(
   'inicio',w.ini,'fim',w.fim,'maior',v.multiplicador,'horario',v.data_hora
 )), '{}'::jsonb)
 from (values ('20',p_inicio20,p_fim20,20),('60',p_inicio60,p_fim60,60),('120',p_inicio120,p_fim120,120)) w(faixa,ini,fim,minutos)
 left join lateral (
  select x.multiplicador,x.data_hora,x.id from (
   select a.multiplicador,a.data_hora,a.id from public.mrg_analista_velas_24h a
   where p_boom=false and w.ini<=statement_timestamp() and a.data_hora>=w.ini and a.data_hora<w.fim
     and a.data_hora<=statement_timestamp() and a.multiplicador>=1
   union all
   select a.multiplicador,a.data_hora,a.id from public.mrg_analista_velas_24h_apostaboom a
   where p_boom=true and w.ini<=statement_timestamp() and a.data_hora>=w.ini and a.data_hora<w.fim
     and a.data_hora<=statement_timestamp() and a.multiplicador>=1
  ) x order by x.multiplicador desc,x.data_hora asc,x.id asc limit 1
 ) v on w.fim-w.ini=make_interval(mins=>w.minutos)
 where w.fim-w.ini=make_interval(mins=>w.minutos)
$observadas$;
revoke all on function mrg_private.elite_maiores_observadas_v1(boolean,timestamptz,timestamptz,timestamptz,timestamptz,timestamptz,timestamptz) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.mrg_elite_janela_atual_com_estimativas()
 RETURNS TABLE(inicio_restrita timestamp with time zone, fim_restrita timestamp with time zone, inicio_ampliada timestamp with time zone, fim_ampliada timestamp with time zone, inicio_extensa timestamp with time zone, fim_extensa timestamp with time zone, status text, validade_ate timestamp with time zone, estimativas jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
 with j as materialized (
 select j.inicio_restrita,j.fim_restrita,j.inicio_ampliada,j.fim_ampliada,j.inicio_extensa,j.fim_extensa,j.status,j.validade_ate,j.estimativas from public.mrg_elite_janelas_milionaria j
 where public.mrg_elite_tem_acesso((select auth.uid())) and j.status in ('AGUARDANDO','ATIVA') and j.validade_ate>now()
 order by j.inicio_restrita asc limit 1
 )
 select j.inicio_restrita,j.fim_restrita,j.inicio_ampliada,j.fim_ampliada,j.inicio_extensa,j.fim_extensa,j.status,j.validade_ate,
 case when jsonb_typeof(j.estimativas->'acompanhamento_v1')='object' and j.estimativas->'acompanhamento_v1'<>'{}'::jsonb
 then j.estimativas
 else coalesce(j.estimativas,'{}'::jsonb)||jsonb_build_object('acompanhamento_v1',
  mrg_private.elite_maiores_observadas_v1(false,j.inicio_restrita,j.fim_restrita,j.inicio_ampliada,j.fim_ampliada,j.inicio_extensa,j.fim_extensa)) end as estimativas from j
$function$;
CREATE OR REPLACE FUNCTION public.mrg_p4_elite_ler_bloco(p_bloco text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE c jsonb; v_payload jsonb; v_completo boolean;
BEGIN
 IF auth.uid() IS NULL OR p_bloco IS NULL OR p_bloco NOT IN ('norte_ultimos10','projecoes_painel','elite_janela','elite_historico') THEN RETURN NULL; END IF;
 IF NOT public.mrg_p4_elite_previa_adm() THEN
  IF NOT EXISTS(SELECT 1 FROM public.configuracao_acesso_mrg WHERE id=1 AND p4_disponivel IS TRUE) THEN RETURN NULL; END IF;
  c:=public.obter_acesso_mrg();
  IF NOT coalesce((c->>'pagina_3')::boolean,false) OR NOT coalesce((c->>'pagina_4')::boolean,false) THEN RETURN NULL; END IF;
 END IF;
 IF p_bloco IN ('elite_janela','elite_historico') AND NOT public.mrg_p4_elite_previa_adm() AND NOT coalesce(public.mrg_elite_tem_acesso(auth.uid()),false) THEN RETURN NULL; END IF;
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
