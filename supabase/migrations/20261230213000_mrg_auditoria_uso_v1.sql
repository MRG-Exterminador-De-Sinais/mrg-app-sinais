-- Auditoria observacional privada. Nenhuma decisão de acesso depende destes dados.
create schema if not exists mrg_uso_auditoria_priv;
revoke all on schema mrg_uso_auditoria_priv from public, anon, authenticated;

alter table public.sessoes_ativas add column if not exists auditoria_instalacao text;
alter table public.sessoes_ativas add column if not exists auditoria_login_em timestamptz;

create table if not exists mrg_uso_auditoria_priv.periodos (
 id bigint generated always as identity primary key,
 perfil uuid not null,
 sessao_ref text not null,
 instalacao_ref text,
 plataforma text not null,
 inicio timestamptz not null,
 ultimo timestamptz not null,
 encerrado timestamptz,
 motivo text,
 novo_login boolean not null default false,
 troca_instalacao boolean not null default false
);
create unique index if not exists mrg_uso_periodo_aberto on mrg_uso_auditoria_priv.periodos(perfil) where encerrado is null;
create index if not exists mrg_uso_periodo_perfil_inicio on mrg_uso_auditoria_priv.periodos(perfil,inicio desc);
create index if not exists mrg_uso_periodo_ultimo on mrg_uso_auditoria_priv.periodos(ultimo);
create table if not exists mrg_uso_auditoria_priv.alertas (
 id bigint generated always as identity primary key,
 perfil uuid not null,
 tipo text not null check(tipo in ('CONEXAO_24H','TROCAS_INSTALACAO','REENTRADAS_REGULARES','MUITOS_LOGINS')),
 chave text not null,
 gerado timestamptz not null,
 valor integer not null,
 revisado timestamptz,
 unique(perfil,tipo,chave)
);
create index if not exists mrg_uso_alerta_perfil_em on mrg_uso_auditoria_priv.alertas(perfil,gerado desc);
create index if not exists mrg_uso_alerta_pendente on mrg_uso_auditoria_priv.alertas(perfil) where revisado is null;
alter table mrg_uso_auditoria_priv.periodos enable row level security;
alter table mrg_uso_auditoria_priv.alertas enable row level security;
revoke all on all tables in schema mrg_uso_auditoria_priv from public,anon,authenticated;

create or replace function mrg_uso_auditoria_priv.observar()
returns trigger language plpgsql security definer set search_path='' as $$
declare
 t timestamptz:=clock_timestamp();
 p_id uuid;
 sr text;
 dr text;
 plat text;
 periodo mrg_uso_auditoria_priv.periodos%rowtype;
 tem_aberto boolean;
 login_novo boolean:=false;
 troca boolean:=false;
 gap boolean:=false;
 dia text;
 n_trocas int;
 n_logins int;
 n_intervalos int;
 intervalo_min numeric;
 intervalo_max numeric;
 intervalo_media numeric;
begin
 -- O heartbeat original ocorre a cada 3 s. Não acrescenta requisições;
 -- só persiste uma amostra em cada bloco de cinco minutos ou transição real.
 if TG_OP='UPDATE' then
   login_novo:=new.session_token is distinct from old.session_token;
   gap:=old.ultimo_ping is null or new.ultimo_ping-old.ultimo_ping>interval '5 minutes';
   if not login_novo and new.ativo is not distinct from old.ativo
      and new.plataforma is not distinct from old.plataforma
      and new.device_id is not distinct from old.device_id
      and new.auditoria_instalacao is not distinct from old.auditoria_instalacao
      and not gap
      and floor(extract(epoch from new.ultimo_ping)/300)=floor(extract(epoch from old.ultimo_ping)/300)
   then return new; end if;
 else login_novo:=true; end if;
 if new.email is null or new.session_token is null then return new; end if;
 if lower(new.email) in ('maiconrodrigoguth@gmail.com','maiconrodrigoguth3p@gmail.com') then return new; end if;
 select p.id into p_id from public.perfis p where lower(p.email)=lower(new.email) limit 1;
 if p_id is null then return new; end if;
 sr:=md5(new.session_token);
 plat:=case upper(coalesce(new.plataforma,'')) when 'WEB' then 'WEB' when 'ANDROID' then 'ANDROID' when 'PC' then 'PC' when 'IOS' then 'IOS' else 'OUTRO' end;
 -- A identificação legada WEB troca a cada login: nunca a tratar como aparelho.
 -- O novo identificador aleatório só vale quando pertence ao login atual.
 if plat='WEB' then
   if new.auditoria_login_em=new.ultimo_login and new.auditoria_instalacao ~ '^[A-Za-z0-9-]{16,128}$' then
     dr:=md5(p_id::text||':'||plat||':'||new.auditoria_instalacao);
   end if;
 elsif plat in ('PC','ANDROID','IOS') and new.device_id is not null and length(new.device_id) between 8 and 256 then
   dr:=md5(p_id::text||':'||plat||':'||new.device_id);
 end if;
 select * into periodo from mrg_uso_auditoria_priv.periodos where perfil=p_id and encerrado is null for update;
 tem_aberto:=found;
 if new.ativo is not true then
   if tem_aberto and periodo.sessao_ref=sr then
     update mrg_uso_auditoria_priv.periodos
       set ultimo=case when gap then ultimo else t end, encerrado=case when gap then ultimo else t end,
           motivo=case when gap then 'SEM_CONFIRMACAO' else 'SAIDA' end
     where id=periodo.id;
   end if;
   return new;
 end if;
 if tem_aberto and (periodo.sessao_ref<>sr or gap or t-periodo.ultimo>interval '11 minutes') then
   update mrg_uso_auditoria_priv.periodos set encerrado=ultimo,
     motivo=case when periodo.sessao_ref<>sr then 'NOVA_SESSAO' else 'SEM_CONFIRMACAO' end where id=periodo.id;
   tem_aberto:=false;
 end if;
 if not tem_aberto then
   if login_novo then
     select * into periodo from mrg_uso_auditoria_priv.periodos where perfil=p_id order by inicio desc,id desc limit 1;
     troca:=found and dr is not null and periodo.instalacao_ref is not null and dr<>periodo.instalacao_ref;
   end if;
   insert into mrg_uso_auditoria_priv.periodos(perfil,sessao_ref,instalacao_ref,plataforma,inicio,ultimo,novo_login,troca_instalacao)
   values(p_id,sr,dr,plat,t,t,login_novo,troca) returning * into periodo;
 else
   update mrg_uso_auditoria_priv.periodos set ultimo=t,instalacao_ref=coalesce(instalacao_ref,dr) where id=periodo.id returning * into periodo;
 end if;

 if periodo.ultimo-periodo.inicio>=interval '24 hours' then
   insert into mrg_uso_auditoria_priv.alertas(perfil,tipo,chave,gerado,valor)
   values(p_id,'CONEXAO_24H',periodo.id::text,t,1440)
   on conflict(perfil,tipo,chave) do nothing;
 end if;
 if login_novo then
   dia:=(t at time zone 'America/Sao_Paulo')::date::text;
   select count(*) filter(where troca_instalacao),count(*) filter(where novo_login)
   into n_trocas,n_logins from mrg_uso_auditoria_priv.periodos
   where perfil=p_id and inicio>=t-interval '24 hours';
   if n_trocas>=3 then
     insert into mrg_uso_auditoria_priv.alertas(perfil,tipo,chave,gerado,valor) values(p_id,'TROCAS_INSTALACAO',dia,t,n_trocas)
       on conflict(perfil,tipo,chave) do update set valor=excluded.valor where alertas.valor<excluded.valor;
   end if;
   if n_logins>=8 then
     insert into mrg_uso_auditoria_priv.alertas(perfil,tipo,chave,gerado,valor) values(p_id,'MUITOS_LOGINS',dia,t,n_logins)
       on conflict(perfil,tipo,chave) do update set valor=excluded.valor where alertas.valor<excluded.valor;
   end if;
   -- Só novas sessões, não pings de manutenção, renovação de token ou cliques.
   with ultimos as (
     select inicio,id from mrg_uso_auditoria_priv.periodos where perfil=p_id and novo_login and inicio>=t-interval '24 hours' order by inicio desc,id desc limit 5
   ), intervalos as (
     select extract(epoch from inicio-lag(inicio) over(order by inicio,id)) as segundos from ultimos
   )
   select count(segundos),min(segundos),max(segundos),avg(segundos)
    into n_intervalos,intervalo_min,intervalo_max,intervalo_media from intervalos;
   if n_intervalos=4 and intervalo_min>=60 and intervalo_max<=21600
       and intervalo_max-intervalo_min<=greatest(15,intervalo_media*0.10) then
     insert into mrg_uso_auditoria_priv.alertas(perfil,tipo,chave,gerado,valor)
      values(p_id,'REENTRADAS_REGULARES',dia,t,round(intervalo_media)::int) on conflict(perfil,tipo,chave) do nothing;
   end if;
 end if;
 return new;
exception when others then
 -- Falha na auditoria não impede login, heartbeat ou logout do associado.
 raise log 'MRG auditoria de uso indisponivel: %', SQLSTATE;
 return new;
end;
$$;
revoke all on function mrg_uso_auditoria_priv.observar() from public,anon,authenticated;
drop trigger if exists mrg_auditoria_uso_v1 on public.sessoes_ativas;
create trigger mrg_auditoria_uso_v1 after insert or update of session_token,device_id,plataforma,ativo,ultimo_ping,auditoria_instalacao,auditoria_login_em
 on public.sessoes_ativas for each row execute function mrg_uso_auditoria_priv.observar();

create or replace function public.admin_mrg_auditoria_uso_v1(p_acao text default 'resumo',p_perfil uuid default null,p_alerta bigint default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare t timestamptz:=clock_timestamp(); outj jsonb;
begin
 if auth.uid() is null or not public.mrg_adm_3_admin_ok() then raise exception 'APENAS_ADMINISTRADOR' using errcode='42501'; end if;
 if p_acao='resumo' then
   return jsonb_build_object('associados_alerta',(select count(distinct perfil) from mrg_uso_auditoria_priv.alertas where revisado is null and gerado>=t-interval '30 days'));
 elsif p_acao='listar' then
   select coalesce(jsonb_agg(to_jsonb(q) order by q.pendentes desc,q.nome),'[]'::jsonb) into outj from (
     select p.id,p.nome,p.email,
       coalesce(a.pendentes,0) as pendentes,coalesce(a.total,0) as alertas,u.ultimo,u.instalacoes
     from public.perfis p
     left join lateral (select count(*) filter(where revisado is null) pendentes,count(*) total from mrg_uso_auditoria_priv.alertas where perfil=p.id and gerado>=t-interval '30 days') a on true
     left join lateral (select max(ultimo) ultimo,count(distinct instalacao_ref) instalacoes from mrg_uso_auditoria_priv.periodos where perfil=p.id and ultimo>=t-interval '30 days') u on true
     where lower(coalesce(p.email,'')) not in ('maiconrodrigoguth@gmail.com','maiconrodrigoguth3p@gmail.com')
   ) q;
   return outj;
 elsif p_acao='detalhe' and p_perfil is not null then
   return jsonb_build_object(
    'instalacoes',(select count(distinct instalacao_ref) from mrg_uso_auditoria_priv.periodos where perfil=p_perfil and ultimo>=t-interval '30 days'),
    'logins24h',(select count(*) from mrg_uso_auditoria_priv.periodos where perfil=p_perfil and novo_login and inicio>=t-interval '24 hours'),
    'trocas24h',(select count(*) from mrg_uso_auditoria_priv.periodos where perfil=p_perfil and troca_instalacao and inicio>=t-interval '24 hours'),
    'minutos24h',(select coalesce(round(sum(extract(epoch from ultimo-greatest(inicio,t-interval '24 hours')))/60),0) from mrg_uso_auditoria_priv.periodos where perfil=p_perfil and ultimo>=t-interval '24 hours'),
    'alertas',(select coalesce(jsonb_agg(to_jsonb(a) order by a.gerado desc),'[]'::jsonb) from (select id,tipo,gerado,valor,revisado from mrg_uso_auditoria_priv.alertas where perfil=p_perfil and gerado>=t-interval '30 days' order by gerado desc limit 100) a),
    'periodos',(select coalesce(jsonb_agg(to_jsonb(u) order by u.inicio desc),'[]'::jsonb) from (select inicio,ultimo,encerrado,motivo,plataforma,instalacao_ref is not null as identificada,novo_login,round(extract(epoch from ultimo-inicio)/60)::int as minutos from mrg_uso_auditoria_priv.periodos where perfil=p_perfil and ultimo>=t-interval '30 days' order by inicio desc limit 100) u),
    'ultimo_atual',(select max(s.ultimo_ping) from public.sessoes_ativas s join public.perfis p on lower(s.email)=lower(p.email) where p.id=p_perfil)
   );
 elsif p_acao='revisar' and p_alerta is not null then
   update mrg_uso_auditoria_priv.alertas set revisado=coalesce(revisado,t) where id=p_alerta;
   return jsonb_build_object('ok',found);
 else raise exception 'ACAO_INVALIDA' using errcode='22023';
 end if;
end;
$$;
revoke all on function public.admin_mrg_auditoria_uso_v1(text,uuid,bigint) from public,anon;
grant execute on function public.admin_mrg_auditoria_uso_v1(text,uuid,bigint) to authenticated;
-- Limpeza apenas dos dados novos desta auditoria, sem tocar no histórico existente.
select cron.schedule('mrg_uso_auditoria_retencao_v1','23 4 * * *',
  $limpeza$delete from mrg_uso_auditoria_priv.periodos where ultimo<now()-interval '30 days';
  delete from mrg_uso_auditoria_priv.alertas where gerado<now()-interval '30 days';$limpeza$);
