-- A direção MRG_LEANDRO tem um único destinatário. Fixar a identidade, nunca inferir por valor.
create table mrg_parceria_v1.destinatario_leandro_v1 (
 unico boolean primary key check(unico), usuario uuid not null
);
revoke all on mrg_parceria_v1.destinatario_leandro_v1 from public,anon,authenticated;
do $$
declare titular uuid;
begin
 select usuario into strict titular from mrg_parceria_v1.acesso where ativo;
 if not exists(select 1 from mrg_parceria_v1.solicitacoes_saque s join mrg_parceria_v1.repasses r on r.id=s.repasse_id
 where s.usuario=titular and s.status='PAGO' and r.direcao='MRG_LEANDRO') then raise exception 'Conferir titular da parceria'; end if;
 insert into mrg_parceria_v1.destinatario_leandro_v1 values(true,titular);
end $$;
create function public.mrg_repasse_comprovante_v1(p_id bigint)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('mime',r.mime,'comprovante',r.comprovante)
 from mrg_parceria_v1.repasses r cross join mrg_parceria_v1.destinatario_leandro_v1 d
 join mrg_parceria_v1.acesso a on a.usuario=d.usuario and a.ativo
 join auth.users u on u.id=auth.uid() and u.deleted_at is null
 where r.id=p_id and r.direcao='MRG_LEANDRO' and nullif(r.comprovante,'') is not null
 and r.mime in ('application/pdf','image/jpeg','image/png','image/webp')
 and (u.id=d.usuario or (public.mrg_adm_3_admin_ok() is true and lower(u.email)=lower(auth.jwt()->>'email')))
 and not exists(select 1 from mrg_parceria_v1.solicitacoes_saque s where s.repasse_id=r.id and s.usuario is distinct from d.usuario)
$$;
revoke all on function public.mrg_repasse_comprovante_v1(bigint) from public,anon;
grant execute on function public.mrg_repasse_comprovante_v1(bigint) to authenticated;
