-- MR​G: Listas Futuras partilhadas. Mesmo processador por gráfico.
-- Sem alteração no financeiro, autenticação global ou leitura de velas.
set local lock_timeout='3s';

create or replace function mrg_private.lista_parceria_papel_v1()
returns text language sql stable security definer set search_path to '' as $$
 select case
  when lower(u.email)='maiconrodrigoguth@gmail.com' then 'MAICON'
  when (select count(*) from mrg_parceria_v1.acesso where ativo)=1
    and exists(select 1 from mrg_parceria_v1.acesso a where a.usuario=u.id and a.ativo)
  then 'LEANDRO' end
 from auth.users u where u.id=(select auth.uid()) and u.email is not null
$$;
revoke all on function mrg_private.lista_parceria_papel_v1() from public,anon,authenticated,service_role;

create or replace function mrg_private.lista_parceria_dono_v1(p_papel text,p_email text)
returns text language sql stable security invoker set search_path to '' as $$
 select case when p_papel in ('MAICON','LEANDRO') then p_papel
  when lower(p_email)='maiconrodrigoguth@gmail.com' then 'MAICON'
  when exists(select 1 from mrg_parceria_v1.acesso a join auth.users u on u.id=a.usuario where a.ativo and lower(u.email)=lower(p_email)) then 'LEANDRO'
  else 'ADM' end
$$;
revoke all on function mrg_private.lista_parceria_dono_v1(text,text) from public,anon,authenticated,service_role;

alter table public.mrg_adm_listas_futuras add column if not exists criado_por_usuario uuid,
 add column if not exists criado_por_papel text check (criado_por_papel in ('MAICON','LEANDRO'));
create unique index mrg_adm_listas_futuras_uma_ativa_idx_v2 on public.mrg_adm_listas_futuras((1)) where status='ACOMPANHANDO';
drop index public.mrg_adm_listas_futuras_uma_ativa_idx;
alter index public.mrg_adm_listas_futuras_uma_ativa_idx_v2 rename to mrg_adm_listas_futuras_uma_ativa_idx;
CREATE OR REPLACE FUNCTION mrg_private.lista_parceria_copiar_win_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_proj record;
  v_indicacao text;
  v_maicon text;
  v_leandro text;
  v_ultimo smallint;
  v_slot smallint;
  v_texto text;
  v_lista_id bigint;
  v_sinal record;
  v_qtd int := 0;
  v_email text;
begin
  if mrg_private.lista_parceria_papel_v1() is null then raise exception 'Acesso restrito'; end if;
  perform 1 from public.mrg_adm_lista_futura_config where id=1 for update;
  if exists(select 1 from public.mrg_adm_listas_futuras where status='ACOMPANHANDO') then
    raise exception 'Já existe uma lista em acompanhamento neste gráfico.';
  end if;

  select indicacao,indicacao_leandro into v_maicon,v_leandro from public.mrg_adm_lista_futura_config where id=1;
  select indicacao_slot into v_ultimo from public.mrg_adm_listas_futuras where indicacao_slot is not null and status<>'ABORTADO' order by id desc limit 1;
  v_slot := public.mrg_adm_escolher_slot_indicacao(v_maicon,v_leandro,v_ultimo);
  v_indicacao := case when v_slot=1 then v_maicon when v_slot=2 then v_leandro else null end;
  if coalesce(trim(v_indicacao),'')='' then raise exception 'Cadastre o codigo/link de indicacao antes de copiar a lista.'; end if;

  select id::text as id_ref, mensagem into v_proj
  from public.projecoes_mercado
  where ativo=true
  order by id desc
  limit 1;

  if v_proj.id_ref is null or coalesce(trim(v_proj.mensagem),'')='' then
    raise exception 'Nao existe Projecao Futura ativa para copiar.';
  end if;

  v_texto := rtrim(v_proj.mensagem) || E'\n\nLink de cadastro: ' || trim(v_indicacao);
  select lower(email) into v_email from auth.users where id=auth.uid();

  insert into public.mrg_adm_listas_futuras(fonte,projecao_ref,projecao_mensagem,texto_lista,indicacao_usada,status,criado_por,indicacao_slot,criado_por_usuario,criado_por_papel)
  values('AVIATOR_1WIN',v_proj.id_ref,v_proj.mensagem,v_texto,trim(v_indicacao),'ACOMPANHANDO',v_email,v_slot,auth.uid(),mrg_private.lista_parceria_papel_v1())
  returning id into v_lista_id;

  for v_sinal in select * from public.mrg_adm_3_extrair_horarios(v_proj.mensagem,now()) loop
    insert into public.mrg_adm_lista_futura_sinais(lista_id,ordem,previsto_em,hora_prevista)
    values(v_lista_id,v_sinal.ordem,v_sinal.previsto_em,v_sinal.hora_texto);
    v_qtd := v_qtd + 1;
  end loop;

  if v_qtd <> 10 then raise exception 'A lista nao possui exatamente 10 sinais validos.'; end if;
  if exists(select 1 from public.mrg_adm_listas_futuras l
    where l.id<>v_lista_id and l.status<>'ABORTADO'
    and l.data_lista=(select c.data_lista from public.mrg_adm_listas_futuras c where c.id=v_lista_id)
    and ((select array_agg(previsto_em order by ordem) from public.mrg_adm_lista_futura_sinais where lista_id=l.id)
      = (select array_agg(previsto_em order by ordem) from public.mrg_adm_lista_futura_sinais where lista_id=v_lista_id))) then
    raise exception 'Estes horários já foram acompanhados. Aguarde uma nova lista.';
  end if;

  perform public.mrg_adm_3_processar_listas_futuras();

  return jsonb_build_object('ok',true,'lista_id',v_lista_id,'status','ACOMPANHANDO','texto_lista',v_texto,'indicacao',trim(v_indicacao),'indicacao_slot',v_slot);
end;
$function$;
CREATE OR REPLACE FUNCTION mrg_private.lista_parceria_abortar_win_v1(p_lista_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
declare
  v_email text;
  v_atualizado bigint;
  v_parcial text;
  v_data text;
begin
  select lower(email) into v_email from auth.users where id=auth.uid();
  if mrg_private.lista_parceria_papel_v1() is null or not exists (
    select 1 from public.mrg_adm_listas_futuras where id=p_lista_id and status='ACOMPANHANDO'
    and coalesce(criado_por_usuario=auth.uid(),lower(criado_por)=v_email,false)
  ) then raise exception 'Somente quem iniciou esta lista pode cancelá-la.'; end if;

  perform public.mrg_adm_3_processar_listas_futuras();

  select to_char(data_lista, 'DD/MM/YYYY')
  into v_data
  from public.mrg_adm_listas_futuras
  where id = p_lista_id;

  select 'RESULTADO PARCIAL DA LISTA' || E'\n' ||
         'Data: ' || coalesce(v_data,'-') || ' | Lista: #' ||
         (select lpad(numero_dia::text,2,'0') from public.mrg_adm_listas_futuras where id=p_lista_id) || E'\n\n' ||
         string_agg(
           to_char(previsto_em at time zone 'America/Sao_Paulo','HH24:MI') || ' | ' ||
           case resultado_status
             when 'ROSA' then
               (case when rosa_compartilhada then '🔗 🌹 ' else '✅ 🌹 ' end) ||
               replace(to_char(multiplicador,'FM999999990.00'),'.',',') || 'x'
             when 'ROXA' then '🟣 ' || replace(to_char(multiplicador,'FM999999990.00'),'.',',') || 'x'
             when 'SEM_RESULTADO' then '❌'
             else '⏳'
           end,
           E'\n' order by ordem
         ) ||
         case when bool_or(rosa_compartilhada) then
           E'\n\n🔗 = mesma rosa compartilhada; nao representa outra rodada independente.'
         else '' end
  into v_parcial
  from public.mrg_adm_lista_futura_sinais
  where lista_id = p_lista_id;

  if v_parcial is null then
    raise exception 'Nao foi possivel montar o resultado parcial da lista.';
  end if;

  update public.mrg_adm_listas_futuras
  set status = 'ABORTADO', abortado_em = now(), abortado_por = v_email,
      resultado_texto = v_parcial, concluida_em = null
  where id = p_lista_id and status = 'ACOMPANHANDO';
  get diagnostics v_atualizado = row_count;
  if v_atualizado <> 1 then
    raise exception 'A lista nao esta mais em acompanhamento ou nao foi encontrada.';
  end if;

  return jsonb_build_object('ok', true, 'lista_id', p_lista_id,
                            'status', 'ABORTADO', 'resultado_parcial', v_parcial);
end;
$function$;
CREATE OR REPLACE FUNCTION mrg_private.lista_parceria_estado_win_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
declare
  v_cfg text;
  v_leandro text;
  v_ultimo smallint;
  v_proximo smallint;
  v_lista record;
  v_total int := 0;
  v_resolvidos int := 0;
begin
  if mrg_private.lista_parceria_papel_v1() is null then raise exception 'Acesso restrito'; end if;
  perform public.mrg_adm_3_processar_listas_futuras();
  select indicacao,indicacao_leandro into v_cfg,v_leandro from public.mrg_adm_lista_futura_config where id=1;
  select indicacao_slot into v_ultimo from public.mrg_adm_listas_futuras where indicacao_slot is not null and status<>'ABORTADO' order by id desc limit 1;
  v_proximo := public.mrg_adm_escolher_slot_indicacao(v_cfg,v_leandro,v_ultimo);
  select * into v_lista from public.mrg_adm_listas_futuras
  where status='ACOMPANHANDO' order by id desc limit 1;
  if not found then
    select * into v_lista from public.mrg_adm_listas_futuras order by id desc limit 1;
  end if;
  if v_lista.id is not null then
    select count(*),count(*) filter(where resultado_status <> 'PENDENTE')
      into v_total,v_resolvidos
    from public.mrg_adm_lista_futura_sinais where lista_id=v_lista.id;
  end if;
  return jsonb_build_object(
    'indicacao',coalesce(v_cfg,''),
    'indicacao_maicon',coalesce(v_cfg,''),'indicacao_leandro',coalesce(v_leandro,''),'proximo_indicacao',v_proximo,'indicacao_slot_usada',v_lista.indicacao_slot,
    'status',case when v_lista.id is null or v_lista.status <> 'ACOMPANHANDO'
                  then 'LIVRE' else v_lista.status end,
    'lista_id',v_lista.id,
    'numero_dia',v_lista.numero_dia,
    'data_lista',v_lista.data_lista,
    'criada_em',v_lista.criada_em,
    'concluida_em',v_lista.concluida_em,
    'resultado_texto',v_lista.resultado_texto,
    'sinais_total',v_total,
    'sinais_resolvidos',v_resolvidos
  );
end;
$function$;
revoke all on function mrg_private.lista_parceria_copiar_win_v1() from public,anon,authenticated,service_role;
revoke all on function mrg_private.lista_parceria_abortar_win_v1(bigint) from public,anon,authenticated,service_role;
revoke all on function mrg_private.lista_parceria_estado_win_v1() from public,anon,authenticated,service_role;

alter table mrg_lista_elite4_priv.listas add column if not exists criado_por_usuario uuid,
 add column if not exists criado_por_papel text check (criado_por_papel in ('MAICON','LEANDRO'));
create unique index elite4_lista_uma_ativa_v2 on mrg_lista_elite4_priv.listas((1)) where status='ACOMPANHANDO';
drop index mrg_lista_elite4_priv.elite4_lista_uma_ativa;
alter index mrg_lista_elite4_priv.elite4_lista_uma_ativa_v2 rename to elite4_lista_uma_ativa;
CREATE OR REPLACE FUNCTION mrg_private.lista_parceria_copiar_boom_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_proj record;
  v_indicacao text;
  v_maicon text;
  v_leandro text;
  v_ultimo smallint;
  v_slot smallint;
  v_texto text;
  v_lista_id bigint;
  v_sinal record;
  v_qtd int := 0;
  v_email text;
begin
  if mrg_private.lista_parceria_papel_v1() is null then raise exception 'Acesso restrito'; end if;
  perform pg_advisory_xact_lock(304,0);
  if not mrg_lista_elite4_priv.historico_pronto() then raise exception 'Aguardando histórico real de velas ApostaBoom.'; end if;
  if not mrg_lista_elite4_priv.projecao_pronta() then raise exception 'Aguardando Projeções Futuras ApostaBoom atualizadas.'; end if;
  perform 1 from mrg_lista_elite4_priv.config where id=1 for update;
  if exists(select 1 from mrg_lista_elite4_priv.listas where status='ACOMPANHANDO') then
    raise exception 'Já existe uma lista em acompanhamento neste gráfico.';
  end if;

  select indicacao,indicacao_leandro into v_maicon,v_leandro from mrg_lista_elite4_priv.config where id=1;
  select indicacao_slot into v_ultimo from mrg_lista_elite4_priv.listas where indicacao_slot is not null and status<>'ABORTADO' order by id desc limit 1;
  v_slot := public.mrg_adm_escolher_slot_indicacao(v_maicon,v_leandro,v_ultimo);
  v_indicacao := case when v_slot=1 then v_maicon when v_slot=2 then v_leandro else null end;
  if coalesce(trim(v_indicacao),'')='' then raise exception 'Cadastre o codigo/link de indicacao antes de copiar a lista.'; end if;

  select bloco||':'||atualizado_em::text as id_ref, payload->>'lista' as mensagem into v_proj
  from public.mrg_p4_blocos_apostaboom where bloco='projecoes_painel';

  if v_proj.id_ref is null or coalesce(trim(v_proj.mensagem),'')='' then
    raise exception 'Nao existe Projecao Futura ativa para copiar.';
  end if;

  v_texto := rtrim(v_proj.mensagem) || E'\n\nLink de cadastro: ' || trim(v_indicacao);
  select lower(email) into v_email from auth.users where id=auth.uid();

  insert into mrg_lista_elite4_priv.listas(fonte,projecao_ref,projecao_mensagem,texto_lista,indicacao_usada,status,criado_por,indicacao_slot,criado_por_usuario,criado_por_papel)
  values('AVIATOR_APOSTABOOM',v_proj.id_ref,v_proj.mensagem,v_texto,trim(v_indicacao),'ACOMPANHANDO',v_email,v_slot,auth.uid(),mrg_private.lista_parceria_papel_v1())
  returning id into v_lista_id;

  for v_sinal in select * from mrg_lista_elite4_priv.extrair_horarios(v_proj.mensagem,now()) loop
    insert into mrg_lista_elite4_priv.sinais(lista_id,ordem,previsto_em,hora_prevista)
    values(v_lista_id,v_sinal.ordem,v_sinal.previsto_em,v_sinal.hora_texto);
    v_qtd := v_qtd + 1;
  end loop;

  if v_qtd <> 10 then raise exception 'A lista nao possui exatamente 10 sinais validos.'; end if;
  if exists(select 1 from mrg_lista_elite4_priv.listas l
    where l.id<>v_lista_id and l.status<>'ABORTADO'
    and l.data_lista=(select c.data_lista from mrg_lista_elite4_priv.listas c where c.id=v_lista_id)
    and ((select array_agg(previsto_em order by ordem) from mrg_lista_elite4_priv.sinais where lista_id=l.id)
      = (select array_agg(previsto_em order by ordem) from mrg_lista_elite4_priv.sinais where lista_id=v_lista_id))) then
    raise exception 'Estes horários já foram acompanhados. Aguarde uma nova lista.';
  end if;

  perform mrg_lista_elite4_priv.processar();

  return jsonb_build_object('ok',true,'lista_id',v_lista_id,'status','ACOMPANHANDO','texto_lista',v_texto,'indicacao',trim(v_indicacao),'indicacao_slot',v_slot);
end;
$function$;
CREATE OR REPLACE FUNCTION mrg_private.lista_parceria_abortar_boom_v1(p_lista_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_email text;
  v_atualizado bigint;
  v_parcial text;
  v_data text;
begin
  select lower(email) into v_email from auth.users where id=auth.uid();
  if mrg_private.lista_parceria_papel_v1() is null or not exists (
    select 1 from mrg_lista_elite4_priv.listas where id=p_lista_id and status='ACOMPANHANDO'
    and coalesce(criado_por_usuario=auth.uid(),lower(criado_por)=v_email,false)
  ) then raise exception 'Somente quem iniciou esta lista pode cancelá-la.'; end if;

  perform mrg_lista_elite4_priv.processar();

  select to_char(data_lista, 'DD/MM/YYYY')
  into v_data
  from mrg_lista_elite4_priv.listas
  where id = p_lista_id;

  select 'RESULTADO PARCIAL DA LISTA ELITE 4 — APOSTABOOM' || E'\n' ||
         'Data: ' || coalesce(v_data,'-') || ' | Lista: #' ||
         (select lpad(numero_dia::text,2,'0') from mrg_lista_elite4_priv.listas where id=p_lista_id) || E'\n\n' ||
         string_agg(
           to_char(previsto_em at time zone 'America/Sao_Paulo','HH24:MI') || ' | ' ||
           case resultado_status
             when 'ROSA' then
               (case when rosa_compartilhada then '🔗 🌹 ' else '✅ 🌹 ' end) ||
               replace(to_char(multiplicador,'FM999999990.00'),'.',',') || 'x'
             when 'ROXA' then '🟣 ' || replace(to_char(multiplicador,'FM999999990.00'),'.',',') || 'x'
             when 'SEM_RESULTADO' then '❌'
             else '⏳'
           end,
           E'\n' order by ordem
         ) ||
         case when bool_or(rosa_compartilhada) then
           E'\n\n🔗 = mesma rosa compartilhada; nao representa outra rodada independente.'
         else '' end
  into v_parcial
  from mrg_lista_elite4_priv.sinais
  where lista_id = p_lista_id;

  if v_parcial is null then
    raise exception 'Nao foi possivel montar o resultado parcial da lista.';
  end if;

  update mrg_lista_elite4_priv.listas
  set status = 'ABORTADO', abortado_em = now(), abortado_por = v_email,
      resultado_texto = v_parcial, concluida_em = null
  where id = p_lista_id and status = 'ACOMPANHANDO';
  get diagnostics v_atualizado = row_count;
  if v_atualizado <> 1 then
    raise exception 'A lista nao esta mais em acompanhamento ou nao foi encontrada.';
  end if;

  return jsonb_build_object('ok', true, 'lista_id', p_lista_id,
                            'status', 'ABORTADO', 'resultado_parcial', v_parcial);
end;
$function$;
CREATE OR REPLACE FUNCTION mrg_private.lista_parceria_estado_boom_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_cfg text;
  v_leandro text;
  v_ultimo smallint;
  v_proximo smallint;
  v_lista record;
  v_total int := 0;
  v_resolvidos int := 0;
begin
  if mrg_private.lista_parceria_papel_v1() is null then raise exception 'Acesso restrito'; end if;
  perform mrg_lista_elite4_priv.processar();
  select indicacao,indicacao_leandro into v_cfg,v_leandro from mrg_lista_elite4_priv.config where id=1;
  select indicacao_slot into v_ultimo from mrg_lista_elite4_priv.listas where indicacao_slot is not null and status<>'ABORTADO' order by id desc limit 1;
  v_proximo := public.mrg_adm_escolher_slot_indicacao(v_cfg,v_leandro,v_ultimo);
  select * into v_lista from mrg_lista_elite4_priv.listas
  where status='ACOMPANHANDO' order by id desc limit 1;
  if not found then
    select * into v_lista from mrg_lista_elite4_priv.listas order by id desc limit 1;
  end if;
  if v_lista.id is not null then
    select count(*),count(*) filter(where resultado_status <> 'PENDENTE')
      into v_total,v_resolvidos
    from mrg_lista_elite4_priv.sinais where lista_id=v_lista.id;
  end if;
  return jsonb_build_object(
    'indicacao',coalesce(v_cfg,''),
    'indicacao_maicon',coalesce(v_cfg,''),'indicacao_leandro',coalesce(v_leandro,''),'proximo_indicacao',v_proximo,'indicacao_slot_usada',v_lista.indicacao_slot,
    'historico_pronto',mrg_lista_elite4_priv.historico_pronto(), 'projecao_pronta',mrg_lista_elite4_priv.projecao_pronta(),
    'ultima_vela',(select max(data_hora) from mrg_lista_elite4_priv.velas),
    'status',case when v_lista.id is null or v_lista.status <> 'ACOMPANHANDO'
                  then case when not mrg_lista_elite4_priv.historico_pronto() then 'AGUARDANDO_HISTORICO'
                         when not mrg_lista_elite4_priv.projecao_pronta() then 'AGUARDANDO_PROJECAO'
                         else 'LIVRE' end else v_lista.status end,
    'lista_id',v_lista.id,
    'numero_dia',v_lista.numero_dia,
    'data_lista',v_lista.data_lista,
    'criada_em',v_lista.criada_em,
    'concluida_em',v_lista.concluida_em,
    'resultado_texto',v_lista.resultado_texto,
    'sinais_total',v_total,
    'sinais_resolvidos',v_resolvidos
  );
end;
$function$;
revoke all on function mrg_private.lista_parceria_copiar_boom_v1() from public,anon,authenticated,service_role;
revoke all on function mrg_private.lista_parceria_abortar_boom_v1(bigint) from public,anon,authenticated,service_role;
revoke all on function mrg_private.lista_parceria_estado_boom_v1() from public,anon,authenticated,service_role;

create or replace function public.mrg_parceria_listas_v1(p_acao text,p_grafico text,p_lista_id bigint default null,p_previa boolean default false)
returns jsonb language plpgsql security definer set search_path to ''
as $rpc$
declare
 u uuid:=auth.uid(); papel text:=mrg_private.lista_parceria_papel_v1(); em_previa boolean:=coalesce(p_previa,false);
 email text; dados jsonb; hist jsonb; atual record; tbl regclass; copiado text; dono text;
begin
 if u is null or papel is null then raise exception 'Acesso restrito'; end if;
 if coalesce(p_grafico,'') not in ('1WIN','ELITE4') then raise exception 'Gráfico inválido'; end if;
 if coalesce(p_acao,'') not in ('estado','copiar_lista','abortar','resultado','confirmar_resultado') then raise exception 'Ação inválida'; end if;
 if em_previa and (papel<>'MAICON' or p_acao<>'estado') then raise exception 'Visualização de conferência: somente leitura'; end if;
 select lower(a.email) into email from auth.users a where a.id=u;
 if p_grafico='1WIN' then tbl:='public.mrg_adm_listas_futuras'::regclass;
 else tbl:='mrg_lista_elite4_priv.listas'::regclass; end if;
 if p_acao='copiar_lista' then
  if p_grafico='1WIN' then return mrg_private.lista_parceria_copiar_win_v1();
  else return mrg_private.lista_parceria_copiar_boom_v1(); end if;
 elsif p_acao='abortar' then
  if p_grafico='1WIN' then return mrg_private.lista_parceria_abortar_win_v1(p_lista_id);
  else return mrg_private.lista_parceria_abortar_boom_v1(p_lista_id); end if;
 elsif p_acao='estado' then
  if p_grafico='1WIN' then dados:=mrg_private.lista_parceria_estado_win_v1();
  else dados:=mrg_private.lista_parceria_estado_boom_v1(); end if;
  execute format('select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc),''[]''::jsonb) from
   (select id,numero_dia,data_lista,concluida_em,status,mrg_private.lista_parceria_dono_v1(criado_por_papel,criado_por) dono,
    ($3 is false and coalesce(criado_por_usuario=$1,lower(criado_por)=$2,false) and status in (''RESULTADO_PRONTO'',''RESULTADO_COPIADO'') and nullif(resultado_texto,'''') is not null) pode_copiar
    from %s where status in (''RESULTADO_PRONTO'',''RESULTADO_COPIADO'',''ABORTADO'') order by id desc limit 20) x',tbl)
   into hist using u,email,em_previa;
  execute format('select criado_por_usuario,criado_por,criado_por_papel from %s where id=$1',tbl)
    into atual using (dados->>'lista_id')::bigint;
  dono:=mrg_private.lista_parceria_dono_v1(atual.criado_por_papel,atual.criado_por);
  dados:=dados-'resultado_texto';
  if papel<>'MAICON' or em_previa then
    dados:=dados-'indicacao'-'indicacao_maicon'-'indicacao_leandro'-'proximo_indicacao'-'indicacao_slot_usada';
  end if;
  return dados||jsonb_build_object('historico',hist,'dono',dono,'pode_abortar',
    not em_previa and dados->>'status'='ACOMPANHANDO' and coalesce(atual.criado_por_usuario=u,lower(atual.criado_por)=email,false),
    'somente_leitura',em_previa);
 else
  execute format('select status,resultado_texto,criado_por_usuario,criado_por from %s where id=$1 for update',tbl)
    into atual using p_lista_id;
  if atual.status is null or not coalesce(atual.criado_por_usuario=u,lower(atual.criado_por)=email,false) then
    raise exception 'Somente quem iniciou pode copiar este resultado.';
  end if;
  if atual.status not in ('RESULTADO_PRONTO','RESULTADO_COPIADO') or nullif(atual.resultado_texto,'') is null then raise exception 'Resultado ainda não disponível.'; end if;
  if p_acao='resultado' then return jsonb_build_object('ok',true,'resultado_texto',atual.resultado_texto); end if;
  if atual.status='RESULTADO_PRONTO' then
   execute format('update %s set status=''RESULTADO_COPIADO'',resultado_copiado_em=now() where id=$1',tbl) using p_lista_id;
  end if;
  return jsonb_build_object('ok',true,'lista_id',p_lista_id);
 end if;
end
$rpc$;
revoke all on function public.mrg_parceria_listas_v1(text,text,bigint,boolean) from public,anon,authenticated,service_role;
grant execute on function public.mrg_parceria_listas_v1(text,text,bigint,boolean) to authenticated;

create or replace function public.admin_mrg_copiar_lista_futura_alternada() returns jsonb language plpgsql security definer set search_path to ''
as $legacy$
begin
 if mrg_private.lista_parceria_papel_v1() is distinct from 'MAICON' then raise exception 'Acesso administrativo negado.'; end if;
 return public.mrg_parceria_listas_v1('copiar_lista','1WIN',null,false);
end;
$legacy$;

create or replace function public.admin_mrg_abortar_lista_futura(p_lista_id bigint) returns jsonb language plpgsql security definer set search_path to ''
as $legacy$
begin
 if mrg_private.lista_parceria_papel_v1() is distinct from 'MAICON' then raise exception 'Acesso administrativo negado.'; end if;
 return public.mrg_parceria_listas_v1('abortar','1WIN',p_lista_id,false);
end;
$legacy$;

create or replace function public.admin_mrg_marcar_resultado_lista_futura_copiado(p_lista_id bigint) returns jsonb language plpgsql security definer set search_path to ''
as $legacy$
begin
 if mrg_private.lista_parceria_papel_v1() is distinct from 'MAICON' then raise exception 'Acesso administrativo negado.'; end if;
 return public.mrg_parceria_listas_v1('confirmar_resultado','1WIN',p_lista_id,false);
end;
$legacy$;

create or replace function public.admin_mrg_copiar_lista_futura_alternada_elite4() returns jsonb language plpgsql security definer set search_path to ''
as $legacy$
begin
 if mrg_private.lista_parceria_papel_v1() is distinct from 'MAICON' then raise exception 'Acesso administrativo negado.'; end if;
 return public.mrg_parceria_listas_v1('copiar_lista','ELITE4',null,false);
end;
$legacy$;

create or replace function public.admin_mrg_abortar_lista_futura_elite4(p_lista_id bigint) returns jsonb language plpgsql security definer set search_path to ''
as $legacy$
begin
 if mrg_private.lista_parceria_papel_v1() is distinct from 'MAICON' then raise exception 'Acesso administrativo negado.'; end if;
 return public.mrg_parceria_listas_v1('abortar','ELITE4',p_lista_id,false);
end;
$legacy$;

create or replace function public.admin_mrg_marcar_resultado_lista_futura_copiado_elite4(p_lista_id bigint) returns jsonb language plpgsql security definer set search_path to ''
as $legacy$
begin
 if mrg_private.lista_parceria_papel_v1() is distinct from 'MAICON' then raise exception 'Acesso administrativo negado.'; end if;
 return public.mrg_parceria_listas_v1('confirmar_resultado','ELITE4',p_lista_id,false);
end;
$legacy$;

create or replace function public.admin_mrg_copiar_lista_futura() returns jsonb language plpgsql security definer set search_path to ''
as $legacy$
begin
 if mrg_private.lista_parceria_papel_v1() is distinct from 'MAICON' then raise exception 'Acesso administrativo negado.'; end if;
 return public.mrg_parceria_listas_v1('copiar_lista','1WIN',null,false);
end;
$legacy$;

create or replace function public.admin_mrg_copiar_lista_futura_elite4() returns jsonb language plpgsql security definer set search_path to ''
as $legacy$
begin
 if mrg_private.lista_parceria_papel_v1() is distinct from 'MAICON' then raise exception 'Acesso administrativo negado.'; end if;
 return public.mrg_parceria_listas_v1('copiar_lista','ELITE4',null,false);
end;
$legacy$;
