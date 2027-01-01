create table mrg_private.norte_cache_v2 (platform boolean primary key, checked_at timestamptz not null, payload jsonb);
create table mrg_private.norte_avaliacoes_v2 (platform boolean not null, nivel int not null, alvo bigint not null, acertou boolean, primary key(platform,nivel,alvo));
revoke all on mrg_private.norte_cache_v2,mrg_private.norte_avaliacoes_v2 from public,anon,authenticated;
alter table mrg_private.norte_cache_v2 enable row level security;
alter table mrg_private.norte_avaliacoes_v2 enable row level security;
create function mrg_private.norte_calculo_v2(boom boolean) returns jsonb language plpgsql security invoker set search_path='' as $fn$
declare pack jsonb; answer jsonb;
begin
select payload into answer from mrg_private.norte_cache_v2 where platform=boom and checked_at>clock_timestamp()-interval '12 seconds';
if found then return answer;end if;
if not pg_try_advisory_xact_lock(730012,boom::int) then
 return (select payload from mrg_private.norte_cache_v2 where platform=boom and checked_at>clock_timestamp()-interval '40 seconds');
end if;
select z into pack from (with recursive raw as (select substring(numero_rodada from '([0-9]+)$')::bigint r,data_hora t,multiplicador::numeric m from public.mrg_analista_velas_24h where not boom and data_hora between now()-interval '24 hours' and now() and numero_rodada ~ '^(1WIN_)?[0-9]{1,15}$'
union all select substring(numero_rodada from '([0-9]+)$')::bigint,data_hora,multiplicador::numeric from public.mrg_analista_velas_24h_apostaboom where boom and data_hora between now()-interval '24 hours' and now() and numero_rodada ~ '^[0-9]{1,15}$'),
sorted as (select *,row_number() over(order by t,r) i from raw where m>=1),
v as materialized (select *,sum(br) over(order by i) seg,lag(t,100) over(order by i) base,lag(r,100) over(order by i) pre from (select *,case when lag(r) over(order by i)=r-1 then 0 else 1 end br from sorted) z),
levels(l) as (values (20),(30),(50),(70),(100),(200),(500),(1000)),
events as materialized (select l,r,t,seg,pre,base,seq,lag(r,2) over w a,lag(r) over w b,lag(t,2) over w ta,lag(t) over w tb from (select * from (select *,row_number() over(partition by seg order by i) seq from v) xv where m>=20) h join levels on m>=l window w as(partition by l,seg order by i)),
gaps as (select *,extract(epoch from t-ta) elapsed,extract(epoch from tb-ta) middle_s,(r-a)/2.0 d,extract(epoch from t-base)/100 rate from events where a is not null and seq>100 and r-pre=100 and t>base),
fitted as (select g.*,step, (3*step-elapsed)/rate dt from gaps g cross join lateral (select step from (values(600),(720),(900),(1200),(1500),(1800)) z(step) order by abs(elapsed-2*step),step limit 1) z where d>=10 and abs(b-a-d)<=5 and abs(middle_s-step)<=180 and abs(elapsed-2*step)<=180),
candidates as (select l,seg,r,r+round((dt+d)/2)::bigint target from fitted where abs(dt-d)<=5 and (dt+d)/2>=8),
numbered as materialized (select *,row_number() over(partition by l,seg order by r) j from candidates),
chosen as (select l,seg,j,target, true keep from numbered where j=1
union all select n.l,n.seg,n.j,case when n.target>c.target+21 then n.target else c.target end,n.target>c.target+21 from chosen c join numbered n on n.l=c.l and n.seg=c.seg and n.j=c.j+1),
bounds as (select seg,max(r) last_r from v group by seg),
latest as (select r,t,seg from v order by i desc limit 1),
evaluated as (select c.l,c.target,c.seg,last_r,exists(select from events e where e.seg=c.seg and e.l=c.l and e.r between c.target-5 and c.target+5) hit from chosen c join bounds using(seg) where keep),
batch as (select l,target,case when last_r>=target+5 then hit end as result from evaluated where last_r>=target+5 or seg=(select seg from latest))
select jsonb_build_object('round',cur.r,'stamp',cur.t,'batch',coalesce((select jsonb_agg(jsonb_build_object('lvl',l,'at_round',target,'result',result) order by target) from batch),'[]'::jsonb)) as z from latest cur) q;
if pack is null then return null;end if;
insert into mrg_private.norte_avaliacoes_v2 as old(platform,nivel,alvo,acertou)
select boom,lvl,at_round,result from jsonb_to_recordset(pack->'batch') as rec(lvl int,at_round bigint,result boolean)
where not exists(select 1 from mrg_private.norte_avaliacoes_v2 a where a.platform=boom and a.nivel=lvl and a.alvo between at_round-21 and at_round+21 and a.alvo<>at_round)
on conflict(platform,nivel,alvo) do update set acertou=excluded.acertou where old.acertou is null and excluded.acertou is not null;
with levels(l) as (values(20),(30),(50),(70),(100),(200),(500),(1000))
select (pack-'batch')||jsonb_build_object('items',jsonb_agg(jsonb_build_object('level',l,'n',h.n,'k',h.k,'up',h.up,'pair',h.pair,'target',o.alvo) order by l)) into answer
from levels cross join lateral (select count(*) n,count(*) filter(where acertou) k,(array_agg(acertou order by alvo desc))[1] up,coalesce((array_agg(acertou order by alvo desc))[1:2]=array[true,true],false) pair from (select alvo,acertou from mrg_private.norte_avaliacoes_v2 where platform=boom and nivel=l and acertou is not null order by alvo desc limit 5) a) h
left join lateral (select alvo from mrg_private.norte_avaliacoes_v2 where platform=boom and nivel=l and acertou is null and alvo+5>=(pack->>'round')::bigint and exists(select 1 from jsonb_to_recordset(pack->'batch') b(lvl int,at_round bigint) where lvl=l and at_round=alvo) order by alvo limit 1) o on true;
insert into mrg_private.norte_cache_v2 values(boom,clock_timestamp(),answer) on conflict(platform) do update set checked_at=excluded.checked_at,payload=excluded.payload;
return answer;
end $fn$;
revoke all on function mrg_private.norte_calculo_v2(boolean) from public,anon,authenticated;
create function public.mrg_observador_perfil_v1(boom boolean) returns jsonb language plpgsql security definer set search_path='' as $fn$
declare u uuid:=auth.uid();
begin
if u is null or boom is null then return null;end if;
if (public.mrg_p4_elite_previa_adm() is true or (public.mrg_p4_associado_autorizado_v1() is true and
(mrg_comunidade_priv.salas_elegivel_elite_v1(u,now()) is true or mrg_private.lista_parceria_papel_v1() in ('MAICON','LEANDRO') or
(mrg_private.elite_1k_especial_v1(u,now()) is true and exists(select 1 from public.mrg_elite_acessos_milionaria a where a.usuario_id=u and a.tipo='TESTE' and a.status='ATIVO' and a.inicio_em<=now() and a.fim_em>now()))))) is not true then return null;end if;
return jsonb_build_object('owner',u,'dados',mrg_private.norte_calculo_v2(boom));
end $fn$;
create function public.mrg_norte_resumo_v2(boom boolean) returns jsonb
language sql volatile security invoker set search_path='' as $$
 select jsonb_build_object('ultima_vela',s.ultima_vela,'padroes',s.padroes,'ausencia',s.ausencia,'observador',public.mrg_observador_perfil_v1(boom))
 from (
 select ultima_vela,padroes,ausencia from public.mrg_p3_padroes_resumo_v1 where id=1 and not boom
 union all select ultima_vela,padroes,ausencia from public.mrg_p3_padroes_resumo_v1_apostaboom where id=1 and boom
 ) s
$$;
revoke all on function public.mrg_norte_resumo_v2(boolean),public.mrg_observador_perfil_v1(boolean) from public,anon;
grant execute on function public.mrg_norte_resumo_v2(boolean),public.mrg_observador_perfil_v1(boolean) to authenticated;

do $verify$
declare payload jsonb; b boolean;
begin
foreach b in array array[true,false] loop
 payload:=mrg_private.norte_calculo_v2(b);
 if jsonb_array_length(payload->'items') is distinct from 8 then raise exception 'Resumo inválido';end if;
end loop;
if has_function_privilege('anon','public.mrg_norte_resumo_v2(boolean)','EXECUTE') or has_function_privilege('authenticated','mrg_private.norte_calculo_v2(boolean)','EXECUTE') then raise exception 'Acesso inesperado';end if;
end $verify$;