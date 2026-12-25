-- Somente leitura. Benefício temporário separado do cadastro e do plano financeiro.
create function public.admin_mrg_mentorias_vigentes_v1()
returns table(perfil_id uuid,ate_exclusivo date)
language sql stable security definer set search_path='' as $$
 with dia as (select (now() at time zone 'America/Sao_Paulo')::date hoje),
 periodos as (
 select a.perfil,a.pago_em inicio,a.pago_em+30 fim from mrg_mentoria_priv.adesoes a where a.valor>0
 union all
 select a.perfil,r.inicio,r.fim from mrg_mentoria_priv.adesoes a
 join mrg_mentoria_priv.renovacoes r on r.adesao=a.id cross join dia
 where a.valor>0 and a.pago_em<=dia.hoje and r.valor>0 and r.pago_em<=dia.hoje
 )
 select t.perfil,max(t.fim) from periodos t cross join dia join public.perfis p on p.id=t.perfil
 where auth.uid() is not null and public.mrg_adm_3_admin_ok() is true
 and exists(select 1 from auth.users u where u.id=auth.uid() and u.deleted_at is null and lower(u.email)=lower(auth.jwt()->>'email'))
 and not coalesce(p.cadastro_inativo,false) and not coalesce(p.bloqueio_administrativo,false)
 and p.nivel_acesso in ('PRO_ATIVO','PRO_CARENCIA')
 and t.inicio<=dia.hoje and dia.hoje<t.fim group by t.perfil
$$;
revoke all on function public.admin_mrg_mentorias_vigentes_v1() from public,anon;
grant execute on function public.admin_mrg_mentorias_vigentes_v1() to authenticated;
