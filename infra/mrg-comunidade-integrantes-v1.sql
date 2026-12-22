
create function public.mrg_comunidade_integrantes_v1(p_sala uuid default null)
returns jsonb
language plpgsql stable security definer set search_path=''
as $$
declare u uuid:=auth.uid(); equipe boolean; tipo_sala text; res jsonb;
begin
 if u is null or not mrg_comunidade_priv.suporte_liberado(u)
    or not mrg_comunidade_priv.sessao_chat_autorizada(false) then
   raise exception 'Sem acesso à Comunidade' using errcode='42501';
 end if;
 if p_sala is null then
   if not mrg_comunidade_priv.permitido(u) then
     raise exception 'Sem acesso ao Grupo geral' using errcode='42501';
   end if;
 else
   if not mrg_comunidade_priv.salas_pode_v1(p_sala,u,now()) then
     raise exception 'Você não tem mais acesso a este grupo' using errcode='42501';
   end if;
   select s.tipo into tipo_sala from mrg_comunidade_priv.salas_v1 s where s.id=p_sala;
 end if;
 equipe:=mrg_comunidade_priv.dono() or (mrg_comunidade_priv.eh_adm(u) and mrg_comunidade_priv.nome_equipe(u) is not null);
 with candidatos as (
   select a.perfil as id, true as admin from mrg_comunidade_priv.administradores a
    where a.ativo and (
       (p_sala is null and mrg_comunidade_priv.eh_adm(a.perfil))
       or (p_sala is not null and (a.titular or (tipo_sala='elite' and mrg_comunidade_priv.eh_adm(a.perfil) and mrg_comunidade_priv.nome_equipe(a.perfil) is not null)))
    )
   union
   select p.id,false from public.perfis p
    where not coalesce(p.bloqueio_administrativo,false) and not coalesce(p.cadastro_inativo,false)
      and upper(coalesce(p.nivel_acesso,''))<>'BLOQUEADO'
      and (
        (p_sala is null and exists(select 1 from mrg_comunidade_priv.piloto i where i.perfil=p.id and i.ativo))
        or (p_sala is not null and (
          exists(select 1 from mrg_comunidade_priv.salas_membros_v1 i where i.sala=p_sala and i.perfil=p.id)
          or (tipo_sala='elite' and mrg_comunidade_priv.salas_elegivel_elite_v1(p.id,now()))
        ))
      )
 ), unicos as (select c.id,bool_or(c.admin) admin from candidatos c group by c.id),
 pessoas as (
   select coalesce(mrg_comunidade_priv.nome_equipe(c.id),nullif(btrim(n.apelido),''),
      nullif(split_part(btrim(coalesce(p.nome,'')),' ',1),''),'Associado') as nome,
    c.admin, case when equipe then a.email else null end as login
   from unicos c
   join auth.users a on a.id=c.id
   left join public.perfis p on p.id=c.id
   left join mrg_comunidade_priv.nomes_chat n on n.perfil=c.id
 )
 select jsonb_build_object('total',count(*),'integrantes',coalesce(jsonb_agg(
    (jsonb_build_object('nome',nome,'administrador',admin)
       || case when equipe then jsonb_build_object('login',login) else '{}'::jsonb end)
       order by admin desc,lower(nome)), '[]'::jsonb))
 into res from pessoas;
 return res;
end;
$$;
revoke all on function public.mrg_comunidade_integrantes_v1(uuid) from public,anon,authenticated;
grant execute on function public.mrg_comunidade_integrantes_v1(uuid) to authenticated;
