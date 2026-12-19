-- Destinos do publicador Elite R02, exclusivos Aposta Boom.
-- Nenhuma linha, trigger ou política da 1WIN é copiada.
-- Reversão da leitura: restaurar a função anterior incluída ao final (comentário).
set local lock_timeout = '3s';
set local statement_timeout = '30s';

create table public.mrg_calculos_milionaria_interno_apostaboom (like public.mrg_calculos_milionaria_interno including all);
alter table public.mrg_calculos_milionaria_interno_apostaboom enable row level security;
revoke all on public.mrg_calculos_milionaria_interno_apostaboom from public, anon, authenticated, service_role;
grant select, insert, update on public.mrg_calculos_milionaria_interno_apostaboom to service_role;

create table public.mrg_elite_janelas_milionaria_apostaboom (like public.mrg_elite_janelas_milionaria including all);
alter table public.mrg_elite_janelas_milionaria_apostaboom enable row level security;
revoke all on public.mrg_elite_janelas_milionaria_apostaboom from public, anon, authenticated, service_role;
grant select, insert, update on public.mrg_elite_janelas_milionaria_apostaboom to service_role;
-- A R02 testa select(id); a chave e os upserts originais usam calculo_id.
alter table public.mrg_elite_janelas_milionaria_apostaboom add column id uuid generated always as (calculo_id) stored;
alter table public.mrg_elite_janelas_milionaria_apostaboom add foreign key (calculo_id)
 references public.mrg_calculos_milionaria_interno_apostaboom(id) on delete cascade;

create table public.mrg_elite_historico_milionaria_apostaboom (like public.mrg_elite_historico_milionaria including all);
alter table public.mrg_elite_historico_milionaria_apostaboom enable row level security;
revoke all on public.mrg_elite_historico_milionaria_apostaboom from public, anon, authenticated, service_role;
grant select, insert, update on public.mrg_elite_historico_milionaria_apostaboom to service_role;
-- A R02 testa select(id); a chave e os upserts originais usam calculo_id.
alter table public.mrg_elite_historico_milionaria_apostaboom add column id uuid generated always as (calculo_id) stored;
alter table public.mrg_elite_historico_milionaria_apostaboom add foreign key (calculo_id)
 references public.mrg_calculos_milionaria_interno_apostaboom(id) on delete cascade;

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

do $check$
declare t text;
begin
  foreach t in array array['public.mrg_calculos_milionaria_interno_apostaboom', 'public.mrg_elite_janelas_milionaria_apostaboom', 'public.mrg_elite_historico_milionaria_apostaboom'] loop
    if not (select relrowsecurity from pg_class where oid=t::regclass)
       or has_table_privilege('anon',t,'SELECT,INSERT,UPDATE,DELETE')
       or has_table_privilege('authenticated',t,'SELECT,INSERT,UPDATE,DELETE')
       or not has_table_privilege('service_role',t,'SELECT')
       or not has_table_privilege('service_role',t,'INSERT')
       or not has_table_privilege('service_role',t,'UPDATE') then
       raise exception 'Unexpected access to %', t;
    end if;
  end loop;
  if public.mrg_p4_elite_ler_bloco('elite_janela') is not null
     or public.mrg_p4_elite_ler_bloco('elite_historico') is not null then
    raise exception 'Unexpected unauthenticated Elite payload';
  end if;
end
$check$;
notify pgrst, 'reload schema';

-- Reversão da leitura (mantém histórico e dados gravados):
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
