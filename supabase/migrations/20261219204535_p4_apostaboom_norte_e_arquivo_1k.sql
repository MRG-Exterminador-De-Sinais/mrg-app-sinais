-- P4: Norte e arquivo factual de 1K separados. Não cria previsões retroativas.
-- Reversão: desabilitar os 3 gatilhos P4 abaixo e restaurar a RPC anterior (comentário).
set local lock_timeout='3s';
set local statement_timeout='30s';

create table mrg_private.p4_previsoes_analista_v1 (like public.mrg_p2_previsoes_analista including all);
alter table mrg_private.p4_previsoes_analista_v1 enable row level security;
revoke all on mrg_private.p4_previsoes_analista_v1 from public, anon, authenticated, service_role;
create index p4_previsoes_abertas_alvo_v1 on mrg_private.p4_previsoes_analista_v1(rodada_seguinte) where resultado is null;
create index p4_previsoes_fechadas_v1 on mrg_private.p4_previsoes_analista_v1(fechada_em desc,id desc) where resultado is not null;

CREATE OR REPLACE FUNCTION mrg_private.mrg_p4_capturar_previsao_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  j jsonb;
  base text;
  tip text;
  sufixo text;
  prefixo text;
  alvo text;
  normalizado text;
  novo_id bigint;
BEGIN
  j := NEW.snapshot_json;
  IF j IS NULL THEN RETURN NEW; END IF;
  base := btrim(coalesce(j->>'numero_rodada',''));
  tip := upper(coalesce(j->>'proxima_tipo',''));
  -- Só registrar previsão identificada para rodada fechada, sem inventar evento.
  IF base = '' OR base !~ '[0-9]+$' THEN RETURN NEW; END IF;
  IF tip LIKE '%ROSA%' THEN normalizado := 'ROSA';
  ELSIF tip LIKE '%ROXA%' OR tip LIKE '%ROXO%' THEN normalizado := 'ROXA';
  ELSIF tip LIKE '%VALA%' THEN normalizado := 'VALA';
  ELSIF tip LIKE '%AZUL%' THEN normalizado := 'AZUL';
  ELSE RETURN NEW;
  END IF;
  sufixo := substring(base from '([0-9]+)$');
  IF sufixo IS NULL OR length(sufixo) > 16 THEN RETURN NEW; END IF;
  prefixo := regexp_replace(base,'[0-9]+$','');
  alvo := prefixo || ((sufixo::bigint)+1)::text;
  IF EXISTS (SELECT 1 FROM public.mrg_analista_velas_24h_apostaboom
    WHERE numero_rodada=alvo AND data_hora>=now()-interval '3 minutes') THEN RETURN NEW; END IF;
  INSERT INTO mrg_private.p4_previsoes_analista_v1
    (rodada_base,rodada_seguinte,previsao,snapshot_gerado_em)
  VALUES (base,alvo,normalizado,j->>'gerado_em')
  ON CONFLICT (rodada_base) DO NOTHING RETURNING id INTO novo_id;
  -- Reter 1.000 previsões, mais do que suficiente para 10 resultados persistentes.
  IF novo_id IS NOT NULL AND novo_id % 100 = 0 THEN
    DELETE FROM mrg_private.p4_previsoes_analista_v1 WHERE id < novo_id-1000;
  END IF;
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION mrg_private.mrg_p4_fechar_previsao_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  -- A previsão de ROSA ou ROXA só erra se a vela encerrada for AZUL/VALA (<2x).
  -- ROSA prevista e ROXA real, ou o contrário, continuam sendo ACERTO.
  -- AZUL/VALA prevista com vela alta real é PROTEÇÃO, não erro operacional.
  UPDATE mrg_private.p4_previsoes_analista_v1 AS p
     SET real_cor = CASE WHEN NEW.multiplicador < 2 THEN 'AZUL'
                         WHEN NEW.multiplicador < 10 THEN 'ROXA' ELSE 'ROSA' END,
         multiplicador_real = NEW.multiplicador,
         fechada_em = NEW.data_hora,
         resultado = CASE
            WHEN p.previsao IN ('ROSA','ROXA') AND NEW.multiplicador < 2 THEN 'ERRO'
            WHEN p.previsao IN ('ROSA','ROXA') AND NEW.multiplicador >= 2 THEN 'ACERTO'
            WHEN p.previsao IN ('AZUL','VALA') AND NEW.multiplicador < 2 THEN 'ACERTO'
            WHEN p.previsao IN ('AZUL','VALA') AND NEW.multiplicador >= 2 THEN 'PROTECAO'
            ELSE NULL END
   WHERE p.rodada_seguinte = NEW.numero_rodada
     AND p.resultado IS NULL AND NEW.data_hora >= p.publicada_em
     AND NEW.multiplicador IS NOT NULL;

  RETURN NEW;
END;
$function$;
create or replace function mrg_private.mrg_p4_registrar_1k_v1()
returns trigger language plpgsql security definer set search_path='' as $archive$
begin
 if new.multiplicador is null or new.multiplicador<=999 or new.chave is null or new.data_hora is null then return new; end if;
 insert into public.mrg_milionarias_1k_apostaboom(source_chave,data_hora,multiplicador,numero_rodada,rosas_anteriores)
 values(new.chave,new.data_hora,new.multiplicador,new.numero_rodada,(SELECT coalesce(jsonb_agg(to_jsonb(r)-'id' ORDER BY r.data_hora DESC,r.id DESC),'[]'::jsonb)
  FROM (SELECT v.id,v.multiplicador,v.data_hora,v.hora,v.numero_rodada FROM public.mrg_analista_velas_24h_apostaboom v
        WHERE v.cor='ROSA' AND v.data_hora<=NEW.data_hora AND (v.data_hora,v.id)<(NEW.data_hora,NEW.id)
        ORDER BY v.data_hora DESC,v.id DESC LIMIT 3) r))
 on conflict(source_chave) do update set data_hora=excluded.data_hora,multiplicador=excluded.multiplicador,
    numero_rodada=excluded.numero_rodada,rosas_anteriores=excluded.rosas_anteriores;
 delete from public.mrg_milionarias_1k_apostaboom where id in
 (select id from public.mrg_milionarias_1k_apostaboom order by data_hora desc,id desc offset 10);
 return new;
end
$archive$;
revoke all on function mrg_private.mrg_p4_capturar_previsao_v1(),mrg_private.mrg_p4_fechar_previsao_v1(),mrg_private.mrg_p4_registrar_1k_v1() from public,anon,authenticated,service_role;

create trigger mrg_p4_capturar_previsao_v1
after insert or update of snapshot_json on public.mrg_analista_snapshot_app_apostaboom for each row execute function mrg_private.mrg_p4_capturar_previsao_v1();
create trigger mrg_p4_fechar_previsao_v1
after insert or update of numero_rodada,multiplicador,data_hora on public.mrg_analista_velas_24h_apostaboom for each row execute function mrg_private.mrg_p4_fechar_previsao_v1();
create trigger mrg_p4_registrar_1k_v1
after insert or update of numero_rodada,multiplicador,data_hora on public.mrg_analista_velas_24h_apostaboom for each row when(new.multiplicador>999) execute function mrg_private.mrg_p4_registrar_1k_v1();

insert into public.mrg_milionarias_1k_apostaboom(source_chave,data_hora,multiplicador,numero_rodada,rosas_anteriores)
select a.chave,a.data_hora,a.multiplicador,a.numero_rodada,(SELECT coalesce(jsonb_agg(to_jsonb(r)-'id' ORDER BY r.data_hora DESC,r.id DESC),'[]'::jsonb)
  FROM (SELECT v.id,v.multiplicador,v.data_hora,v.hora,v.numero_rodada FROM public.mrg_analista_velas_24h_apostaboom v
        WHERE v.cor='ROSA' AND v.data_hora<=a.data_hora AND (v.data_hora,v.id)<(a.data_hora,a.id)
        ORDER BY v.data_hora DESC,v.id DESC LIMIT 3) r)
from (select id,chave,data_hora,multiplicador,numero_rodada from public.mrg_analista_velas_24h_apostaboom
      where multiplicador>999 and chave is not null order by data_hora desc,id desc limit 10) a
on conflict(source_chave) do nothing;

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
  SELECT to_jsonb(j) INTO v_payload FROM (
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
-- RPC anterior, para reversão somente da leitura:
/*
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
 IF p_bloco='elite_janela' THEN
  SELECT to_jsonb(j) INTO v_payload FROM (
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
*/
