begin;
set local lock_timeout='3s';
alter table mrg_cortesia_priv.iniciais drop constraint iniciais_check,
 add constraint iniciais_check check (fim_em>inicio_em and extract(epoch from (fim_em-inicio_em)) % 3600 = 0);
CREATE FUNCTION public.admin_mrg_conceder_cortesia_horas(p_perfil_id uuid, p_horas numeric, p_observacao text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE p public.perfis%ROWTYPE; i timestamptz; f timestamptz; h bigint;
BEGIN
 IF auth.uid() IS NULL OR public.mrg_adm_3_admin_ok() IS NOT TRUE THEN RAISE EXCEPTION 'APENAS_ADMINISTRADOR' USING ERRCODE='42501'; END IF;
 IF p_horas IS NULL OR p_horas<1 OR p_horas>2147483647 OR trunc(p_horas)<>p_horas THEN RAISE EXCEPTION 'INFORME_HORAS_INTEIRAS_POSITIVAS'; END IF;
 SELECT * INTO p FROM public.perfis WHERE id=p_perfil_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'PERFIL_NAO_ENCONTRADO'; END IF;
 IF COALESCE(p.bloqueio_administrativo,false) OR p.nivel_acesso='BLOQUEADO' THEN RAISE EXCEPTION 'DESBLOQUEIE_O_ASSOCIADO_ANTES'; END IF;
 -- Apenas cadastro novo recebe a preparação FREE já utilizada anteriormente.
 IF COALESCE(p.nivel_acesso,'CADASTRADO')='CADASTRADO' AND NOT COALESCE(p.liberado,false)
 AND NOT COALESCE(p.cadastro_inativo,false) AND NOT COALESCE(p.free_encerrado_definitivo,false)
 AND COALESCE(p.free_ciclos_usados,0)=0 AND p.free_primeiro_inicio_em IS NULL AND p.free_ciclo_inicio IS NULL
 AND p.data_free IS NULL AND p.validade_free IS NULL AND p.data_ultimo_pagamento IS NULL
 AND p.validade_inicio IS NULL AND p.validade_fim IS NULL AND p.pro_ultimo_vencimento IS NULL
 AND p.vencimento IS NULL AND COALESCE(p.valor_ultimo_pagamento,0)=0 THEN
 PERFORM public.admin_mrg_ativar_cadastro_free(p.id,COALESCE((SELECT free_dias_ciclo FROM public.configuracao_acesso_mrg WHERE id=1),10),NULL);
 END IF;
 i:=clock_timestamp(); f:=i+(p_horas::integer * interval '1 hour');
 INSERT INTO mrg_cortesia_priv.iniciais(perfil_id,inicio_em,fim_em,concedido_por,recorrente)
 VALUES(p.id,i,f,auth.uid(),true)
 ON CONFLICT (perfil_id) DO UPDATE SET inicio_em=EXCLUDED.inicio_em,fim_em=EXCLUDED.fim_em,concedido_por=EXCLUDED.concedido_por,recorrente=true;
 INSERT INTO public.historico_financeiro(perfil_id,nome,email,acao,valor,valor_total,valor_mensalidade,valor_inscricao,data_pagamento,validade_inicio,validade_fim,observacao,criado_em)
 VALUES(p.id,p.nome,p.email,'CORTESIA',0,0,0,0,NULL,(i AT TIME ZONE 'America/Sao_Paulo')::date,(f AT TIME ZONE 'America/Sao_Paulo')::date,
 format('PRO+ P1 até P5 | %s hora(s) | Início: %s | Término: %s (Brasília)',p_horas,to_char(i AT TIME ZONE 'America/Sao_Paulo','DD/MM/YYYY HH24:MI:SS'),to_char(f AT TIME ZONE 'America/Sao_Paulo','DD/MM/YYYY HH24:MI:SS')) ||
 CASE WHEN NULLIF(btrim(COALESCE(p_observacao,'')),'') IS NULL THEN '' ELSE ' | '||btrim(p_observacao) END,i)
 RETURNING id INTO h;
 UPDATE public.avisos SET ativo=false,fim=now(),atualizado_em=now() WHERE usuario_id=p.id AND origem='FINANCEIRO' AND ativo=true;
 RETURN jsonb_build_object('sucesso',true,'perfil_id',p.id,'inicio_em',i,'fim_em',f,'horas',p_horas,'historico_id',h);
END; $function$
;
revoke all on function public.admin_mrg_conceder_cortesia_horas(uuid,numeric,text) from public,anon;
grant execute on function public.admin_mrg_conceder_cortesia_horas(uuid,numeric,text) to authenticated;
commit;
-- Rollback: restore admin.html first. Keep the hour-compatible constraint while any hourly record exists.
-- drop function public.admin_mrg_conceder_cortesia_horas(uuid,numeric,text);
-- Only if no row has extract(epoch from (fim_em-inicio_em)) % 86400 <> 0:
-- alter table mrg_cortesia_priv.iniciais drop constraint iniciais_check, add constraint iniciais_check check (fim_em>inicio_em and extract(epoch from (fim_em-inicio_em)) % 86400 = 0);