CREATE OR REPLACE FUNCTION mrg_comunidade_priv.permitido(u uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select u is not null and exists(
   select from public.perfis f where f.id=u and not coalesce(f.cadastro_inativo,false)
   and not coalesce(f.bloqueio_administrativo,false) and upper(coalesce(f.nivel_acesso,''))<>'BLOQUEADO'
   and (not exists(select from mrg_comunidade_priv.piloto m where m.perfil=u and m.ativo is not true)
        or (u=auth.uid() and mrg_comunidade_priv.adm())))
$function$;
CREATE OR REPLACE FUNCTION public.mrg_comunidade_integrantes_v1(p_sala uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        (p_sala is null and mrg_comunidade_priv.permitido(p.id))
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
$function$;
CREATE OR REPLACE FUNCTION mrg_comunidade_priv.alerta_membros_v3(c text, s uuid)
 RETURNS TABLE(id uuid, nome text, login text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with candid as (
   select a.perfil from mrg_comunidade_priv.administradores a where a.ativo
    and (c='chat' and mrg_comunidade_priv.eh_adm(a.perfil)
     or c='sala' and (a.titular or (exists(select from mrg_comunidade_priv.salas_v1 x where x.id=s and x.tipo='elite')
       and mrg_comunidade_priv.eh_adm(a.perfil) and mrg_comunidade_priv.nome_equipe(a.perfil) is not null)))
   union
   select f.id from public.perfis f where not coalesce(f.bloqueio_administrativo,false) and not coalesce(f.cadastro_inativo,false)
      and upper(coalesce(f.nivel_acesso,''))<>'BLOQUEADO'
      and (c='chat' and mrg_comunidade_priv.permitido(f.id)
       or c='sala' and (exists(select from mrg_comunidade_priv.salas_membros_v1 m where m.sala=s and m.perfil=f.id)
         or (exists(select from mrg_comunidade_priv.salas_v1 x where x.id=s and x.tipo='elite')
          and (mrg_comunidade_priv.nome_equipe(f.id) is not null or mrg_comunidade_priv.salas_elegivel_elite_v1(f.id,now())))))
 )
 select a.id,coalesce(mrg_comunidade_priv.nome_equipe(a.id),nullif(btrim(n.apelido),''),nullif(split_part(btrim(coalesce(f.nome,'')),' ',1),''),'Associado'),
  case when mrg_comunidade_priv.dono() then a.email end
 from candid cand join auth.users a on a.id=cand.perfil left join public.perfis f on f.id=a.id left join mrg_comunidade_priv.nomes_chat n on n.perfil=a.id
 where (c='chat' and mrg_comunidade_priv.permitido(auth.uid()) or c='sala' and mrg_comunidade_priv.salas_pode_v1(s,auth.uid(),now()));
$function$;