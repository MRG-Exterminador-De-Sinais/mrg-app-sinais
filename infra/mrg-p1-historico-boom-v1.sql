-- P1 Estudos: somente leitura das 50 últimas rodadas da Aposta Boom.
-- Não modifica tabelas, registros, políticas RLS ou autorizações da P4.
create schema if not exists mrg_p1_estudos_priv;
revoke all on schema mrg_p1_estudos_priv from public, anon;
grant usage on schema mrg_p1_estudos_priv to authenticated;

create or replace function mrg_p1_estudos_priv.historico_boom_v1(p_ultima text default '')
returns jsonb
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_id uuid := auth.uid();
  v_acesso boolean := false;
  v_chave text;
  v_velas jsonb;
begin
  if v_id is null then raise exception 'USUARIO_NAO_AUTENTICADO' using errcode='42501'; end if;
  -- Mesmo critério P1 do contrato central (estado já recalculado no login).
  -- Nenhuma chamada ao recálculo financeiro e nenhuma gravação.
  select case
    when coalesce(p.bloqueio_administrativo,false) or coalesce(p.nivel_acesso,'CADASTRADO')='BLOQUEADO' then false
    when mrg_cortesia_priv.ativa(v_id) and not exists(select 1 from mrg_adm_teste_priv.free_teste t where t.perfil_id=v_id) then true
    when p.nivel_acesso in ('PRO_ATIVO','PRO_CARENCIA') then true
    when coalesce(p.free_encerrado_definitivo,false) or coalesce(p.cadastro_inativo,false) then false
    when p.nivel_acesso in ('FREE','PRO_VENCIDO_FREE','FREE_REINSCRICAO') then true
    else exists(select 1 from mrg_comunidade_priv.cadastros_entrada c join mrg_comunidade_priv.piloto m on m.perfil=c.perfil and m.ativo where c.perfil=v_id and c.ativado_em is not null)
  end into v_acesso
  from public.perfis p where p.id=v_id;
  if not coalesce(v_acesso,false) then raise exception 'P1_NAO_AUTORIZADA' using errcode='42501'; end if;
  select concat_ws('|',v.id::text,v.data_hora::text,v.multiplicador::text,v.cor::text)
    into v_chave
    from public.mrg_analista_velas_24h_apostaboom v order by v.data_hora desc,v.id desc limit 1;
  if v_chave is not null and v_chave=p_ultima then
    return jsonb_build_object('chave',v_chave,'alterou',false);
  end if;
  select coalesce(jsonb_agg(to_jsonb(t) order by t.data_hora desc,t.id desc),'[]'::jsonb)
    into v_velas
    from (select id,data_hora,hora,multiplicador,cor from public.mrg_analista_velas_24h_apostaboom order by data_hora desc,id desc limit 50) t;
  return jsonb_build_object('chave',coalesce(v_chave,''),'alterou',true,'velas',v_velas);
end;
$$;
revoke all on function mrg_p1_estudos_priv.historico_boom_v1(text) from public, anon;
grant execute on function mrg_p1_estudos_priv.historico_boom_v1(text) to authenticated;

create or replace function public.mrg_p1_historico_boom_v1(p_ultima text default '')
returns jsonb
language sql stable security invoker set search_path = ''
as $$ select mrg_p1_estudos_priv.historico_boom_v1(p_ultima) $$;
revoke all on function public.mrg_p1_historico_boom_v1(text) from public, anon;
grant execute on function public.mrg_p1_historico_boom_v1(text) to authenticated;