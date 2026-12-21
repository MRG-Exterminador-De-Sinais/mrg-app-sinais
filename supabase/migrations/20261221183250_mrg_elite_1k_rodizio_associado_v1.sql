-- 1K: assinatura Elite habilita reserva, não sinais. Rodízio compartilhado P3/P4.
-- Preserva reservas existentes e acessos administrativos; não modifica pagamentos.
CREATE TABLE IF NOT EXISTS mrg_private.elite_1k_legado_v1 (
 perfil_id uuid PRIMARY KEY REFERENCES public.perfis(id) ON DELETE CASCADE,
 historico_id bigint NOT NULL REFERENCES public.historico_financeiro(id) ON DELETE RESTRICT,
 validade_ate date NOT NULL
);
ALTER TABLE mrg_private.elite_1k_legado_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON mrg_private.elite_1k_legado_v1 FROM PUBLIC,anon,authenticated;
-- Transição apenas para fila já aprovada sem classificação de plano, vinculada ao pagamento vigente.
INSERT INTO mrg_private.elite_1k_legado_v1(perfil_id,historico_id,validade_ate)
SELECT p.id,h.id,least(h.validade_fim,coalesce(p.pro_ultimo_vencimento,p.validade_fim))
FROM public.perfis p
JOIN LATERAL (
 SELECT h.id,h.validade_fim,h.data_pagamento FROM public.historico_financeiro h
 WHERE h.perfil_id=p.id AND h.acao='PAGO' AND coalesce(h.valor_mensalidade,0)>0.10
 ORDER BY h.id DESC LIMIT 1
) h ON true
WHERE p.liberado IS TRUE AND p.nivel_acesso='PRO_ATIVO' AND p.status_pagamento='PAGO'
 AND NOT coalesce(p.bloqueio_administrativo,false) AND NOT coalesce(p.cadastro_inativo,false)
 AND h.validade_fim >= (now() AT TIME ZONE 'America/Sao_Paulo')::date
 AND coalesce(p.pro_ultimo_vencimento,p.validade_fim) >= (now() AT TIME ZONE 'America/Sao_Paulo')::date
 AND EXISTS (SELECT 1 FROM public.mrg_elite_fila_milionaria f WHERE f.usuario_id=p.id AND f.status<>'CANCELADO' AND f.fim_em>now())
 AND NOT EXISTS (SELECT 1 FROM mrg_parceria_v1.planos_pagamentos_v1 pp JOIN public.historico_financeiro hh ON hh.id=pp.historico_id WHERE hh.perfil_id=p.id)
ON CONFLICT (perfil_id) DO NOTHING;

-- O plano é determinado pelo último pagamento mensal real (inclusive downgrade).
-- A classificação legada só vale para o pagamento original e sua validade.
CREATE OR REPLACE FUNCTION mrg_private.elite_1k_plano_em_v1(u uuid,t timestamptz)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO '' AS $$
 SELECT coalesce((
  SELECT (coalesce(pp.plano='ELITE',false) OR
          (pp.plano IS NULL AND l.historico_id=h.id AND l.validade_ate >= (t AT TIME ZONE 'America/Sao_Paulo')::date))
     AND h.validade_fim >= (t AT TIME ZONE 'America/Sao_Paulo')::date
  FROM public.historico_financeiro h
  LEFT JOIN mrg_parceria_v1.planos_pagamentos_v1 pp ON pp.historico_id=h.id
  LEFT JOIN mrg_private.elite_1k_legado_v1 l ON l.perfil_id=h.perfil_id
  WHERE h.perfil_id=u AND h.acao='PAGO' AND coalesce(h.valor_mensalidade,0)>0.10
    AND h.data_pagamento <= (t AT TIME ZONE 'America/Sao_Paulo')::date AND h.criado_em <= t
  ORDER BY h.id DESC LIMIT 1
 ),false);
$$;
CREATE OR REPLACE FUNCTION mrg_private.elite_1k_elegivel_v1(u uuid,t timestamptz)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO '' AS $$
 SELECT EXISTS (
  SELECT 1 FROM public.perfis p WHERE p.id=u AND p.liberado IS TRUE
   AND p.nivel_acesso='PRO_ATIVO' AND p.status_pagamento='PAGO'
   AND NOT coalesce(p.bloqueio_administrativo,false) AND NOT coalesce(p.cadastro_inativo,false)
   AND coalesce(p.pro_ultimo_vencimento,p.validade_fim) >= (t AT TIME ZONE 'America/Sao_Paulo')::date
 ) AND mrg_private.elite_1k_plano_em_v1(u,t);
$$;

-- Acesso explícito administrativo permanece independente da elegibilidade comercial.
CREATE OR REPLACE FUNCTION mrg_private.elite_1k_especial_v1(u uuid,t timestamptz)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO '' AS $$
 SELECT public.mrg_elite_usuario_pro_ativo(u) AND EXISTS (
  SELECT 1 FROM public.mrg_elite_acessos_milionaria a WHERE a.usuario_id=u AND a.tipo IN ('DIRETO','TESTE')
   AND a.status<>'REVOGADO' AND a.inicio_em<=t AND (a.fim_em IS NULL OR a.fim_em>t)
 );
$$;

CREATE OR REPLACE FUNCTION mrg_private.elite_1k_acesso_v1(u uuid,t timestamptz)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO '' AS $$
 SELECT mrg_private.elite_1k_especial_v1(u,t) OR (
  mrg_private.elite_1k_elegivel_v1(u,t) AND EXISTS(
   SELECT 1 FROM public.mrg_elite_acessos_milionaria a
   JOIN public.mrg_elite_fila_milionaria f ON f.id=a.fila_id AND f.usuario_id=a.usuario_id
   WHERE a.usuario_id=u AND a.tipo='FILA' AND a.status<>'REVOGADO' AND f.status<>'CANCELADO'
     AND f.inicio_em<=t AND f.fim_em>t AND a.inicio_em<=t AND a.fim_em>t
     -- Exige pagamento Elite vigente na data de início e na consulta atual.
     AND mrg_private.elite_1k_plano_em_v1(u,f.inicio_em)
  )
 );
$$;

CREATE OR REPLACE FUNCTION public.mrg_elite_tem_acesso(p_usuario_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
 SELECT coalesce(p_usuario_id=(SELECT auth.uid()) AND mrg_private.elite_1k_acesso_v1(p_usuario_id,now()),false);
$$;

-- Retorno de estado somente para o titular; funções antigas ficam compatíveis.
CREATE OR REPLACE FUNCTION mrg_private.elite_1k_estado_v1(u uuid,t timestamptz)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path TO '' AS $$
DECLARE f public.mrg_elite_fila_milionaria%ROWTYPE; a public.mrg_elite_acessos_milionaria%ROWTYPE;
 v_elegivel boolean; v_pos bigint; v_ultimo timestamptz; v_pode_em timestamptz;
 v_acesso boolean; v_especial boolean; v_estado text; v_pode boolean; v_plano_atual text;
BEGIN
 SELECT pp.plano INTO v_plano_atual FROM public.historico_financeiro h LEFT JOIN mrg_parceria_v1.planos_pagamentos_v1 pp ON pp.historico_id=h.id WHERE h.perfil_id=u AND h.acao='PAGO' AND coalesce(h.valor_mensalidade,0)>0.10 AND h.criado_em<=t AND h.data_pagamento<=(t AT TIME ZONE 'America/Sao_Paulo')::date ORDER BY h.id DESC LIMIT 1;
 v_elegivel:=mrg_private.elite_1k_elegivel_v1(u,t);
 v_especial:=mrg_private.elite_1k_especial_v1(u,t);
 v_acesso:=mrg_private.elite_1k_acesso_v1(u,t);
 SELECT ff.* INTO f FROM public.mrg_elite_fila_milionaria ff
 JOIN public.mrg_elite_acessos_milionaria aa ON aa.fila_id=ff.id AND aa.usuario_id=ff.usuario_id AND aa.tipo='FILA' AND aa.status<>'REVOGADO'
 WHERE ff.usuario_id=u AND ff.status<>'CANCELADO' AND ff.fim_em>t
 ORDER BY ff.inicio_em,ff.id LIMIT 1;
 SELECT max(ff.fim_em) INTO v_ultimo FROM public.mrg_elite_fila_milionaria ff
 WHERE ff.usuario_id=u AND ff.status<>'CANCELADO' AND ff.fim_em<=t;
 IF f.id IS NOT NULL THEN
  v_pode_em:=((f.fim_em AT TIME ZONE 'America/Sao_Paulo')::date+1)::timestamp AT TIME ZONE 'America/Sao_Paulo';
 ELSE
  v_pode_em:=CASE WHEN v_ultimo IS NOT NULL THEN ((v_ultimo AT TIME ZONE 'America/Sao_Paulo')::date+1)::timestamp AT TIME ZONE 'America/Sao_Paulo' END;
 END IF;
 IF f.id IS NOT NULL AND f.inicio_em>t THEN
  SELECT count(*)+1 INTO v_pos FROM public.mrg_elite_fila_milionaria z
  JOIN public.mrg_elite_acessos_milionaria aa ON aa.fila_id=z.id AND aa.status<>'REVOGADO'
  WHERE z.status<>'CANCELADO' AND z.inicio_em>t AND (z.inicio_em,z.id)<(f.inicio_em,f.id);
 END IF;
 IF v_especial THEN
   SELECT aa.* INTO a FROM public.mrg_elite_acessos_milionaria aa
    WHERE aa.usuario_id=u AND aa.tipo IN ('DIRETO','TESTE') AND aa.status<>'REVOGADO'
     AND aa.inicio_em<=t AND (aa.fim_em IS NULL OR aa.fim_em>t)
    ORDER BY CASE aa.tipo WHEN 'DIRETO' THEN 0 ELSE 1 END,aa.inicio_em DESC LIMIT 1;
 ELSIF v_acesso AND f.id IS NOT NULL THEN
   SELECT aa.* INTO a FROM public.mrg_elite_acessos_milionaria aa WHERE aa.fila_id=f.id;
 END IF;
 v_pode:=v_elegivel AND NOT v_especial AND f.id IS NULL AND (v_pode_em IS NULL OR t>=v_pode_em);
 v_estado:=CASE WHEN v_acesso THEN 'ATIVO'
   WHEN v_plano_atual='PRO' THEN 'INFO'
   WHEN f.id IS NOT NULL AND f.inicio_em>t THEN 'AGENDADO'
   WHEN f.id IS NOT NULL THEN 'BLOQUEADO'
   WHEN NOT v_elegivel THEN 'INFO'
   WHEN v_pode THEN 'DISPONIVEL' ELSE 'AGUARDAR_DIA_SEGUINTE' END;
 RETURN jsonb_build_object('possui_acesso',v_acesso,'elegivel',v_elegivel,'pode_reservar',v_pode,
   'estado',v_estado,'tipo',a.tipo,'inicio_em',a.inicio_em,'fim_em',a.fim_em,'fila_posicao',v_pos,
   'fila_inicio_em',f.inicio_em,'fila_fim_em',f.fim_em,'nova_reserva_em',v_pode_em,'servidor_em',t);
END;
$$;
CREATE OR REPLACE FUNCTION public.mrg_elite_rodizio_estado_v1()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
 SELECT CASE WHEN auth.uid() IS NOT NULL THEN mrg_private.elite_1k_estado_v1(auth.uid(),now()) ELSE NULL END;
$$;

CREATE OR REPLACE FUNCTION public.mrg_elite_meu_painel()
RETURNS TABLE(possui_acesso boolean,tipo text,inicio_em timestamptz,fim_em timestamptz,status_acesso text,fila_posicao bigint,fila_inicio_em timestamptz,fila_fim_em timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
 SELECT coalesce((e->>'possui_acesso')::boolean,false),e->>'tipo',(e->>'inicio_em')::timestamptz,
 (e->>'fim_em')::timestamptz,CASE WHEN (e->>'possui_acesso')::boolean THEN 'ATIVO' ELSE e->>'estado' END,
 (e->>'fila_posicao')::bigint,(e->>'fila_inicio_em')::timestamptz,(e->>'fila_fim_em')::timestamptz
 FROM (SELECT CASE WHEN auth.uid() IS NOT NULL THEN mrg_private.elite_1k_estado_v1(auth.uid(),now()) ELSE '{}'::jsonb END e)x;
$$;

-- Única rotina de reserva, usada tanto pelo associado quanto pelo ADM.
CREATE OR REPLACE FUNCTION mrg_private.elite_1k_reservar_v1(u uuid,ator uuid,obs text)
RETURNS public.mrg_elite_fila_milionaria LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE v_inicio timestamptz; v_fim timestamptz; v_capacidade integer; v_linha public.mrg_elite_fila_milionaria%ROWTYPE; e jsonb;
BEGIN
 IF u IS NULL OR ator IS NULL THEN RAISE EXCEPTION 'Usuário não autenticado' USING ERRCODE='42501'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('mrg_elite_fila_milionaria'));
 e:=mrg_private.elite_1k_estado_v1(u,now());
 IF NOT coalesce((e->>'pode_reservar')::boolean,false) THEN
  RAISE EXCEPTION 'Reserva indisponível: mantenha o Elite em dia e aguarde o dia seguinte ao término do período anterior.' USING ERRCODE='P0001';
 END IF;
 SELECT capacidade_simultanea INTO v_capacidade FROM public.mrg_elite_configuracao_milionaria WHERE id=true FOR SHARE;
 v_capacidade:=coalesce(v_capacidade,1);
 WITH ocupados AS (
  SELECT f.inicio_em,f.fim_em FROM public.mrg_elite_fila_milionaria f
  JOIN public.mrg_elite_acessos_milionaria a ON a.fila_id=f.id AND a.status<>'REVOGADO'
  WHERE f.status<>'CANCELADO' AND f.fim_em>now()
 ), candidatos AS (SELECT now() AS inicio UNION SELECT fim_em FROM ocupados)
 SELECT c.inicio INTO v_inicio FROM candidatos c
 WHERE (SELECT count(*) FROM ocupados f WHERE f.inicio_em<c.inicio+interval '15 days' AND f.fim_em>c.inicio)<v_capacidade
 ORDER BY c.inicio LIMIT 1;
 IF v_inicio IS NULL THEN RAISE EXCEPTION 'Não foi possível calcular a próxima vaga'; END IF;
 v_fim:=v_inicio+interval '15 days';
 INSERT INTO public.mrg_elite_fila_milionaria(usuario_id,confirmado_em,inicio_em,fim_em,dias_contratados,status,observacao_admin)
 VALUES(u,now(),v_inicio,v_fim,15,CASE WHEN v_inicio<=now() THEN 'ATIVO' ELSE 'PAGO_AGENDADO' END,obs) RETURNING * INTO v_linha;
 INSERT INTO public.mrg_elite_acessos_milionaria(usuario_id,fila_id,tipo,inicio_em,fim_em,status,observacao_admin,criado_por)
 VALUES(u,v_linha.id,'FILA',v_inicio,v_fim,CASE WHEN v_inicio<=now() THEN 'ATIVO' ELSE 'AGENDADO' END,obs,ator);
 UPDATE public.perfis SET elite_milionaria_inicio=v_inicio,elite_milionaria_fim=v_fim,elite_milionaria_tipo='FILA',
 elite_milionaria_liberado_por=ator,elite_milionaria_observacao=obs,acesso_atualizado_em=now() WHERE id=u;
 RETURN v_linha;
END;
$$;

CREATE OR REPLACE FUNCTION public.mrg_elite_rodizio_reservar_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE u uuid:=auth.uid(); f public.mrg_elite_fila_milionaria%ROWTYPE;
BEGIN
 IF u IS NULL THEN RAISE EXCEPTION 'Usuário não autenticado' USING ERRCODE='42501'; END IF;
 f:=mrg_private.elite_1k_reservar_v1(u,u,'Reserva pelo associado Elite — rodízio 15 dias');
 RETURN mrg_private.elite_1k_estado_v1(u,now());
END;
$$;
CREATE OR REPLACE FUNCTION public.mrg_elite_confirmar_pagamento(p_usuario_id uuid,p_confirmado_em timestamptz DEFAULT now(),p_observacao_admin text DEFAULT NULL)
RETURNS public.mrg_elite_fila_milionaria LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT public.mrg_elite_eh_admin() THEN RAISE EXCEPTION 'Ação administrativa não autorizada' USING ERRCODE='42501'; END IF;
 RETURN mrg_private.elite_1k_reservar_v1(p_usuario_id,auth.uid(),coalesce(p_observacao_admin,'Reserva administrativa — rodízio 15 dias'));
END;
$$;

REVOKE ALL ON FUNCTION mrg_private.elite_1k_plano_em_v1(uuid,timestamptz),mrg_private.elite_1k_elegivel_v1(uuid,timestamptz),mrg_private.elite_1k_especial_v1(uuid,timestamptz),mrg_private.elite_1k_acesso_v1(uuid,timestamptz),mrg_private.elite_1k_estado_v1(uuid,timestamptz),mrg_private.elite_1k_reservar_v1(uuid,uuid,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.mrg_elite_rodizio_estado_v1(),public.mrg_elite_rodizio_reservar_v1(),public.mrg_elite_confirmar_pagamento(uuid,timestamptz,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.mrg_elite_rodizio_estado_v1(),public.mrg_elite_rodizio_reservar_v1(),public.mrg_elite_confirmar_pagamento(uuid,timestamptz,text) TO authenticated;
