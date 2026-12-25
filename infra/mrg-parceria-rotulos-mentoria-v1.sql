-- Rótulo para a lista da parceria. Retorna apenas códigos já presentes na visão.
create function public.mrg_parceria_rotulos_mentoria_v1()
returns table(codigo text)
language sql stable security definer set search_path='' as $$
 with dia as (select (now() at time zone 'America/Sao_Paulo')::date hoje),
 leitor as (
 select 1 from auth.users u where u.id=auth.uid() and u.deleted_at is null and (
 (public.mrg_adm_3_admin_ok() is true and lower(u.email)=lower(auth.jwt()->>'email'))
 or exists(select 1 from mrg_parceria_v1.acesso a where a.usuario=u.id and a.ativo))
 ), unicos as (
 select left(p.id::text,8) cod from public.perfis p group by 1 having count(*)=1
 )
 select c.codigo from mrg_parceria_v1.classificacao_associados c
 join unicos k on k.cod=c.codigo
 join public.perfis p on left(p.id::text,8)=k.cod
 cross join dia
 where exists(select 1 from leitor) and c.acesso_atual in ('PRO vigente','Elite vigente')
 and p.nivel_acesso='PRO_ATIVO' and p.validade_fim>=dia.hoje
 and not coalesce(p.bloqueio_administrativo,false) and not coalesce(p.cadastro_inativo,false)
 and exists(select 1 from mrg_mentoria_priv.adesoes a
 where a.perfil=p.id and a.valor>0 and a.pago_em<=dia.hoje
 and (dia.hoje<a.pago_em+30 or exists(
 select 1 from mrg_mentoria_priv.renovacoes r where r.adesao=a.id
 and r.valor>0 and r.pago_em<=dia.hoje and r.inicio<=dia.hoje and dia.hoje<r.fim)))
$$;
revoke all on function public.mrg_parceria_rotulos_mentoria_v1() from public,anon;
grant execute on function public.mrg_parceria_rotulos_mentoria_v1() to authenticated;
