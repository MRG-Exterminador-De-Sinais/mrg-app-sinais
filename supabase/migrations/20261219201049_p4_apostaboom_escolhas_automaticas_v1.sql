-- P4 / Aposta Boom: same P3 pattern calculation, independent state.
-- Rollback (as job owner): SELECT cron.unschedule('mrg-p4-padroes-v1');
-- Leave state in place for audit; the P3 job, history and privileges are untouched.
set local lock_timeout = '3s';
set local statement_timeout = '30s';

create table mrg_private.p4_padrao_cursor_v1 (like mrg_private.p3_padrao_cursor_v1 including all);
create table mrg_private.p4_padrao_evento_v1 (like mrg_private.p3_padrao_evento_v1 including all);
revoke all on mrg_private.p4_padrao_cursor_v1, mrg_private.p4_padrao_evento_v1 from public, anon, authenticated, service_role;
alter table mrg_private.p4_padrao_cursor_v1 enable row level security;
alter table mrg_private.p4_padrao_evento_v1 enable row level security;
insert into mrg_private.p4_padrao_cursor_v1(id) values (1);

CREATE OR REPLACE FUNCTION mrg_private.p4_padrao_atualizar_v1()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 c mrg_private.p4_padrao_cursor_v1%rowtype;
 r record; pat numeric; offs int; a timestamptz; changed boolean:=false;
 gap boolean; resumo jsonb; aus jsonb; remaining integer;
begin
 if not pg_try_advisory_xact_lock(91750421) then return; end if;
 select * into c from mrg_private.p4_padrao_cursor_v1 where id=1 for update;
 for r in
   select distinct on ((case when v.numero_rodada ~ '^[0-9]{1,18}$' then v.numero_rodada::bigint end))
    (case when v.numero_rodada ~ '^[0-9]{1,18}$' then v.numero_rodada::bigint end) as rodada,v.data_hora as ts,v.multiplicador as mult
   from public.mrg_analista_velas_24h_apostaboom v
   where v.numero_rodada ~ '^[0-9]{1,18}$' and v.multiplicador>=1
    and v.data_hora>=coalesce(c.last_at,now()-interval '24 hours')
    and v.data_hora<=now()+interval '30 seconds'
    and (c.last_round is null or (case when v.numero_rodada ~ '^[0-9]{1,18}$' then v.numero_rodada::bigint end)>c.last_round)
   order by (case when v.numero_rodada ~ '^[0-9]{1,18}$' then v.numero_rodada::bigint end),v.data_hora desc,v.id desc
 loop
   changed:=true;
   gap:=c.last_round is not null and (r.rodada<>c.last_round+1 or r.ts<c.last_at);
   if gap then
     update mrg_private.p4_padrao_evento_v1 set estado=3 where estado=0;
     c.a50_base:=null; c.a50_done:=false;
   else
     update mrg_private.p4_padrao_evento_v1 e
     set estado=case when r.mult>=10 and ((r.ts>=e.inicio and r.ts<e.fim) or
          (c.last_at>=e.alvo and c.last_at<e.alvo+interval '60 seconds')) then 1 else 2 end
     where e.estado=0 and (r.ts>=e.fim or (r.mult>=10 and
          ((r.ts>=e.inicio and r.ts<e.fim) or
           (c.last_at>=e.alvo and c.last_at<e.alvo+interval '60 seconds'))));
   end if;
   if r.mult>=50 then c.a50_base:=r.rodada; c.a50_done:=false;
   elsif c.a50_base is not null and r.rodada-c.a50_base>=45 and r.rodada-c.a50_base<=50 and r.mult>=20 then
     c.a50_done:=true;
   end if;
   if r.mult<2 or r.mult<=1440 then
     pat:=case when r.mult<2 then round(r.mult,2) else floor(r.mult) end;
     offs:=case when r.mult<2 then round((r.mult-1)*100)::int else floor(r.mult)::int end;
     a:=date_trunc('minute',r.ts)+make_interval(mins=>offs);
     if a+interval '100 seconds'>r.ts then
       insert into mrg_private.p4_padrao_evento_v1(rodada,pat,base_at,alvo,inicio,fim)
       values(r.rodada,pat,r.ts,a,a-interval '40 seconds',a+interval '100 seconds')
       on conflict(rodada) do nothing;
     end if;
   end if;
   c.last_round:=r.rodada; c.last_at:=r.ts;
 end loop;
 if not changed and (select coalesce(jsonb_array_length(padroes),0) from public.mrg_p3_padroes_resumo_v1_apostaboom where id=1)>10 then return; end if;
 update mrg_private.p4_padrao_cursor_v1 set last_round=c.last_round,last_at=c.last_at,a50_base=c.a50_base,a50_done=c.a50_done where id=1;
 delete from mrg_private.p4_padrao_evento_v1 where base_at<now()-interval '7 days';
 with recent as (
   select e.*,row_number() over(partition by e.pat order by e.rodada desc) as rn
   from mrg_private.p4_padrao_evento_v1 e where e.estado in(1,2)
 ), scores as (
   select t.pat, count(*) filter(where rn<=10)::int n,
    count(*) filter(where rn<=10 and estado=1)::int k,
    count(*) total, (array_agg(estado order by rodada desc))[1]=1 as ultimo
   from recent t group by t.pat having count(*)>=10 or (t.pat>=40 and count(*)>=1)
 ), top5 as (
   select ranked.* from (select sc.*,case when sc.pat<10 then 0 when sc.pat<40 then 1 else 2 end as faixa,row_number() over(partition by case when sc.pat<10 then 0 when sc.pat<40 then 1 else 2 end order by (sc.n>=10) desc,case when sc.n<10 then sc.n else 0 end desc,case when sc.n>=10 then sc.k else 0 end desc,sc.total desc,sc.pat) as pos from scores sc) ranked where ranked.pos<=5
 ), showable as (
   select t.*,s.alvo,s.fim
   from top5 t left join lateral (
     select e.alvo,e.fim from mrg_private.p4_padrao_evento_v1 e
     where e.pat=t.pat and e.estado=0 and e.fim>now()
     order by e.alvo,e.rodada limit 1
   ) s on true
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',trim_scale(s.pat)::text,'n',s.n,'k',s.k,'ultimo',s.ultimo,
 'hora',case when s.alvo is null then null else
   to_char((s.alvo-interval '1 minute') at time zone 'America/Sao_Paulo','HH24:MI')||'/'||
   case when date_trunc('hour',(s.alvo-interval '1 minute') at time zone 'America/Sao_Paulo')=date_trunc('hour',s.alvo at time zone 'America/Sao_Paulo')
     then to_char(s.alvo at time zone 'America/Sao_Paulo','MI') else to_char(s.alvo at time zone 'America/Sao_Paulo','HH24:MI') end end,
 'expira',s.fim) order by s.faixa,s.pos),'[]'::jsonb)
 into resumo from showable s;
 remaining:=case when c.a50_base is not null and not c.a50_done and c.last_round-c.a50_base between 44 and 49 then (50-(c.last_round-c.a50_base))::int else 0 end;
 aus:=jsonb_build_object('ativo',remaining>0,'restantes',remaining);
 insert into public.mrg_p3_padroes_resumo_v1_apostaboom(id,atualizado_em,ultima_vela,padroes,ausencia)
 values(1,now(),c.last_at,resumo,aus)
 on conflict(id) do update set atualizado_em=excluded.atualizado_em,ultima_vela=excluded.ultima_vela,padroes=excluded.padroes,ausencia=excluded.ausencia;
end
$function$;
revoke all on function mrg_private.p4_padrao_atualizar_v1() from public, anon, authenticated, service_role;
select mrg_private.p4_padrao_atualizar_v1();

do $verify$
begin
  if not exists (
     select 1 from public.mrg_p3_padroes_resumo_v1_apostaboom s
     where s.id=1 and s.ultima_vela >= now()-interval '2 minutes'
        and case when jsonb_typeof(s.padroes)='array' then jsonb_array_length(s.padroes) between 1 and 15 else false end
  ) then
     raise exception 'P4 bootstrap did not return a fresh pattern summary';
  end if;
end
$verify$;
select cron.schedule('mrg-p4-padroes-v1','10 seconds','select mrg_private.p4_padrao_atualizar_v1()');
