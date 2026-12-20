-- O administrador pode assumir um cancelamento sem se passar pelo parceiro.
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
    and (mrg_private.lista_parceria_papel_v1()='MAICON' or coalesce(criado_por_usuario=auth.uid(),lower(criado_por)=v_email,false))
  ) then raise exception 'Somente quem iniciou ou o administrador pode cancelar esta lista.'; end if;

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
    and (mrg_private.lista_parceria_papel_v1()='MAICON' or coalesce(criado_por_usuario=auth.uid(),lower(criado_por)=v_email,false))
  ) then raise exception 'Somente quem iniciou ou o administrador pode cancelar esta lista.'; end if;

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
CREATE OR REPLACE FUNCTION public.mrg_parceria_listas_v1(p_acao text, p_grafico text, p_lista_id bigint DEFAULT NULL::bigint, p_previa boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 u uuid:=auth.uid(); papel text:=mrg_private.lista_parceria_papel_v1(); em_previa boolean:=coalesce(p_previa,false);
 email text; proprio boolean; dados jsonb; hist jsonb; andamento jsonb:='[]'::jsonb; atual record; tbl regclass; sinais_tbl regclass; copiado text; dono text;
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
    ($3 is false and nullif(resultado_texto,'''') is not null and (
      (status in (''RESULTADO_PRONTO'',''RESULTADO_COPIADO'') and ($4 or coalesce(criado_por_usuario=$1,lower(criado_por)=$2,false)))
      or ($4 and status=''ABORTADO''))) pode_copiar
    from %s where status in (''RESULTADO_PRONTO'',''RESULTADO_COPIADO'',''ABORTADO'') order by id desc limit 20) x',tbl)
   into hist using u,email,em_previa,papel='MAICON';
  execute format('select criado_por_usuario,criado_por,criado_por_papel from %s where id=$1',tbl)
    into atual using (dados->>'lista_id')::bigint;
  dono:=mrg_private.lista_parceria_dono_v1(atual.criado_por_papel,atual.criado_por);
  if dados->>'status'='ACOMPANHANDO' and dados->>'lista_id' is not null then
    if p_grafico='1WIN' then sinais_tbl:='public.mrg_adm_lista_futura_sinais'::regclass;
    else sinais_tbl:='mrg_lista_elite4_priv.sinais'::regclass; end if;
    execute format('select coalesce(jsonb_agg(to_jsonb(x) order by x.ordem),''[]''::jsonb)
       from (select ordem,previsto_em,resultado_status,multiplicador,rodada_data_hora,rosa_compartilhada
       from %s where lista_id=$1 order by ordem limit 10) x',sinais_tbl)
      into andamento using (dados->>'lista_id')::bigint;
  end if;
  dados:=dados-'resultado_texto';
  if papel<>'MAICON' or em_previa then
    dados:=dados-'indicacao'-'indicacao_maicon'-'indicacao_leandro'-'proximo_indicacao'-'indicacao_slot_usada';
  end if;
  proprio:=coalesce(atual.criado_por_usuario=u,lower(atual.criado_por)=email,false);
  return dados||jsonb_build_object('andamento',andamento,'historico',hist,'dono',dono,'pode_abortar',
    not em_previa and dados->>'status'='ACOMPANHANDO' and (papel='MAICON' or proprio),
    'intervencao_adm',not em_previa and dados->>'status'='ACOMPANHANDO' and papel='MAICON' and not proprio,
    'somente_leitura',em_previa);
 else
  execute format('select status,resultado_texto,criado_por_usuario,criado_por from %s where id=$1 for update',tbl)
    into atual using p_lista_id;
  proprio:=coalesce(atual.criado_por_usuario=u,lower(atual.criado_por)=email,false);
  if atual.status is null or (not proprio and papel<>'MAICON') then
    raise exception 'Somente quem iniciou ou o administrador pode copiar este resultado.';
  end if;
  if (atual.status not in ('RESULTADO_PRONTO','RESULTADO_COPIADO') and not (papel='MAICON' and atual.status='ABORTADO')) or nullif(atual.resultado_texto,'') is null then
    raise exception 'Resultado ainda não disponível.';
  end if;
  if p_acao='resultado' then return jsonb_build_object('ok',true,'resultado_texto',atual.resultado_texto,'confirmar_copia',proprio and atual.status<>'ABORTADO'); end if;
  -- Cópia de conferência não marca o resultado alheio como entregue.
  if not proprio or atual.status='ABORTADO' then return jsonb_build_object('ok',true,'lista_id',p_lista_id); end if;
  if atual.status='RESULTADO_PRONTO' then
   execute format('update %s set status=''RESULTADO_COPIADO'',resultado_copiado_em=now() where id=$1',tbl) using p_lista_id;
  end if;
  return jsonb_build_object('ok',true,'lista_id',p_lista_id);
 end if;
end
$function$;
