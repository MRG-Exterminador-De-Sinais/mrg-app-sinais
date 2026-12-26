begin;
create function public.mrg_p2_boom_v1(p_filtro text,p_limite int,p_sessao uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare u uuid:=auth.uid(); a jsonb; s jsonb; h jsonb; r jsonb; dt timestamptz;
begin
 if u is null then raise insufficient_privilege; end if;
 a:=public.obter_acesso_mrg();
 if (a @> '{"pagina_1":true,"pagina_2":true,"bloqueado":false}') is not true
 or not exists(select from public.perfis where id=u and liberado is true)
 or (a @> '{"regime_free":true,"cortesia_inicial":{"concedida":true}}' and not exists(
 select from public.mrg_free_sessoes where perfil_id=u and id=p_sessao and encerrada_em is null
 and heartbeat_em between now()-interval '75 seconds' and now())) then raise insufficient_privilege; end if;
 if p_limite is null or p_limite not between 1 and 1000 or p_filtro is null or p_filtro not in
 ('TODAS','AZUL','ROXO','ROSA','10-50','50-100','100-200','200+') then raise invalid_parameter_value; end if;
 select snapshot_json::jsonb,atualizado_em into s,dt from public.mrg_analista_snapshot_app_apostaboom where id=1;
 if s is not null then
 select jsonb_object_agg(k,v) into r from jsonb_each(s) e(k,v)
 where k in ('gerado_em','proxima_tipo','proxima_confianca','proxima_forca','proxima_status','ultima','conviccao','proxima_segundo_tipo','proxima_segundo_forca')
 and jsonb_typeof(v) in ('string','number') and length(v::text)<160;
 r:=coalesce(r,'{}')||jsonb_build_object(
 'auditoria30',(select jsonb_object_agg(k,v) from jsonb_each(s->'auditoria30') e(k,v) where k in ('exato_pct','familia_pct') and jsonb_typeof(v)='number'),
 'convergencia_expansao',(select jsonb_object_agg(k,v) from jsonb_each(s->'convergencia_expansao') e(k,v) where k in ('alvo','score','fontes','total_fontes','nivel') and jsonb_typeof(v) in ('number','string') and length(v::text)<80),
 'hipoteses_vela',(select jsonb_object_agg(k,v) from jsonb_each(s->'hipoteses_vela') e(k,v) where k in ('ROSA ALTA','ROXA ALTA','SURF ROXO','VALA AZUL','ROSA MEDIANA') and jsonb_typeof(v)='number'));
 end if;
 select jsonb_agg(t order by t.data_hora desc,t.numero_rodada desc) into h from (
 select cor,multiplicador,data_hora,hora,numero_rodada from public.mrg_analista_velas_24h_apostaboom
 where data_hora between now()-interval '24 hours' and now() and case p_filtro
 when 'TODAS' then true when 'ROXO' then cor in ('ROXO','ROXA') when 'AZUL' then cor='AZUL' when 'ROSA' then cor='ROSA'
 when '10-50' then multiplicador>=10 and multiplicador<50 when '50-100' then multiplicador>=50 and multiplicador<100
 when '100-200' then multiplicador>=100 and multiplicador<200 when '200+' then multiplicador>=200 else false end
 order by data_hora desc,numero_rodada desc limit p_limite)t;
 return jsonb_build_object('norte',coalesce((select jsonb_agg(jsonb_build_object('resultado',f.resultado) order by f.fechada_em desc,f.id desc)
 from (select resultado,fechada_em,id from mrg_private.p4_previsoes_analista_v1
 where fechada_em is not null and resultado in ('ACERTO','PROTECAO','ERRO')
 order by fechada_em desc,id desc limit 10)f),'[]'::jsonb),'leitura',r,'atualizado_em',dt,'historico',coalesce(h,'[]'));
end $$;
revoke all on function public.mrg_p2_boom_v1(text,int,uuid) from public, anon;
grant execute on function public.mrg_p2_boom_v1(text,int,uuid) to authenticated;
commit;
