-- Acrescenta resultados parciais às listas ativas. Autorização e apuração inalteradas.
CREATE OR REPLACE FUNCTION public.mrg_parceria_listas_v1(p_acao text, p_grafico text, p_lista_id bigint DEFAULT NULL::bigint, p_previa boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 u uuid:=auth.uid(); papel text:=mrg_private.lista_parceria_papel_v1(); em_previa boolean:=coalesce(p_previa,false);
 email text; dados jsonb; hist jsonb; andamento jsonb:='[]'::jsonb; atual record; tbl regclass; sinais_tbl regclass; copiado text; dono text;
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
  return dados||jsonb_build_object('andamento',andamento,'historico',hist,'dono',dono,'pode_abortar',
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
$function$;
