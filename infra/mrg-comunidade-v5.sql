begin;

set local search_path=mrg_comunidade_priv,pg_catalog;
create table entrega_v4(c text,mid bigint,alvos uuid[] not null,por_adm boolean,primary key(c,mid));
create table pv_evento_v4(mid bigint primary key,entrega timestamptz,leitura timestamptz);
revoke all on entrega_v4,pv_evento_v4 from public,anon,authenticated;
create function captura_v4() returns trigger language plpgsql security definer set search_path=mrg_comunidade_priv,pg_catalog as $$
#variable_conflict use_variable
declare c text:=tg_argv[0]; g uuid; ids uuid[];
begin
 if tg_op='DELETE' then
  delete from entrega_v4 x where x.c=tg_argv[0] and mid=old.id;
  if tg_argv[0]='pv' then delete from pv_evento_v4 where mid=old.id;end if;
  return old;
 end if;
 if c='pv' then
  if tg_op='INSERT' then insert into pv_evento_v4(mid) values(new.id);
  elsif new.recibo>old.recibo then
   update pv_evento_v4 set entrega=case when new.recibo=2 then coalesce(entrega,statement_timestamp()) else entrega end,
    leitura=case when new.recibo=3 then coalesce(leitura,statement_timestamp()) else leitura end where mid=new.id;
  end if;
  return new;
 end if;
 if c='chat' then
  if new.destino is not null then return new;end if;
 else g:=new.sala;end if;
 if tg_op='UPDATE' then
  if c='chat' then
   if old.apagada_em is not null or new.apagada_em is null then return new;end if;
  else
   if old.apagada is not null or new.apagada is null then return new;end if;
  end if;
  update entrega_v4 x set por_adm=auth.uid()<>new.autor where x.c=tg_argv[0] and mid=new.id;
 else
  ids:=array(select distinct id from alerta_membros_v3(c,g) where id<>new.autor);
  insert into entrega_v4(c,mid,alvos) values(c,new.id,ids);
 end if;
 return new;
end$$;
revoke all on function captura_v4() from public,anon,authenticated;
create trigger entrega4 after insert or delete or update of apagada_em on msg for each row execute function captura_v4('chat');
create trigger entrega4 after insert or delete or update of apagada on salas_msg_v1 for each row execute function captura_v4('sala');
create trigger entrega4 after insert or delete or update of recibo on direto_msg for each row execute function captura_v4('pv');
create function agregado_v4(f text,m bigint) returns integer language sql stable set search_path=mrg_comunidade_priv,pg_catalog as $$
 select case when cardinality(x.alvos)=0 then 1 else
 (select min(coalesce(case when f='chat' then (select estado from recibos where mensagem=m and leitor=u)
 else (select estado from salas_recibos_v2 where canal=f and mensagem=m and leitor=u) end,1)) from unnest(x.alvos) a(u)) end
 from entrega_v4 x where x.c=f and x.mid=m
$$;
revoke all on function agregado_v4(text,bigint) from public,anon,authenticated;
do $patch$ declare src text:=pg_get_functiondef('public.mrg_comunidade_piloto(text,jsonb)'::regprocedure);begin
 if position($orig$coalesce((select max(rc.estado) from mrg_comunidade_priv.recibos$orig$ in src)=0 then raise exception 'Base incompatível mrg_comunidade_piloto'; end if;
 execute replace(src,$orig$coalesce((select max(rc.estado) from mrg_comunidade_priv.recibos$orig$,$novo$coalesce(mrg_comunidade_priv.agregado_v4('chat',m.id),(select max(rc.estado) from mrg_comunidade_priv.recibos$novo$);
end $patch$;
do $patch$ declare src text:=pg_get_functiondef('public.mrg_comunidade_piloto(text,jsonb)'::regprocedure);begin
 if position($orig$m.apagada_em is not null as apagada,$orig$ in src)=0 then raise exception 'Base incompatível mrg_comunidade_piloto'; end if;
 execute replace(src,$orig$m.apagada_em is not null as apagada,$orig$,$novo$m.apagada_em is not null as apagada,(select z.por_adm from mrg_comunidade_priv.entrega_v4 z where z.c='chat' and z.mid=m.id) as por_adm,exists(select from mrg_comunidade_priv.entrega_v4 z where z.c='chat' and z.mid=m.id) as coletivo,$novo$);
end $patch$;
do $patch$ declare src text:=pg_get_functiondef('public.mrg_comunidade_conversa_v2(text,jsonb)'::regprocedure);begin
 if position($orig$coalesce((select max(rc.estado) from mrg_comunidade_priv.salas_recibos_v2$orig$ in src)=0 then raise exception 'Base incompatível mrg_comunidade_conversa_v2'; end if;
 execute replace(src,$orig$coalesce((select max(rc.estado) from mrg_comunidade_priv.salas_recibos_v2$orig$,$novo$coalesce(mrg_comunidade_priv.agregado_v4(c,x.id),(select max(rc.estado) from mrg_comunidade_priv.salas_recibos_v2$novo$);
end $patch$;
do $patch$ declare src text:=pg_get_functiondef('public.mrg_comunidade_conversa_v2(text,jsonb)'::regprocedure);begin
 if position($orig$'apagada',x.apagada is not null,$orig$ in src)=0 then raise exception 'Base incompatível mrg_comunidade_conversa_v2'; end if;
 execute replace(src,$orig$'apagada',x.apagada is not null,$orig$,$novo$'apagada',x.apagada is not null,'por_adm',(select z.por_adm from mrg_comunidade_priv.entrega_v4 z where z.c='sala' and p->>'tipo'='sala' and z.mid=x.id),'coletivo',exists(select from mrg_comunidade_priv.entrega_v4 z where z.c='sala' and p->>'tipo'='sala' and z.mid=x.id),$novo$);
end $patch$;
do $patch$ declare src text:=pg_get_functiondef('public.mrg_comunidade_piloto(text,jsonb)'::regprocedure);begin
 if position($orig$case when d is null and p->>'eventos'='1' then statement_timestamp() end$orig$ in src)=0 then raise exception 'Base incompatível mrg_comunidade_piloto'; end if;
 execute replace(src,$orig$case when d is null and p->>'eventos'='1' then statement_timestamp() end$orig$,$novo$case when d is null and p->>'eventos'='1' and max(it.estado)=2 then statement_timestamp() end$novo$);
end $patch$;
do $patch$ declare src text:=pg_get_functiondef('public.mrg_comunidade_conversa_v2(text,jsonb)'::regprocedure);begin
 if position($orig$case when c='sala' and p->>'eventos'='1' then statement_timestamp() end$orig$ in src)=0 then raise exception 'Base incompatível mrg_comunidade_conversa_v2'; end if;
 execute replace(src,$orig$case when c='sala' and p->>'eventos'='1' then statement_timestamp() end$orig$,$novo$case when c='sala' and p->>'eventos'='1' and max(it.estado)=2 then statement_timestamp() end$novo$);
end $patch$;
create function public.mrg_info_pv_v4(p_id bigint,p_conversa uuid) returns jsonb language sql security definer stable set search_path=mrg_comunidade_priv,pg_catalog as $$
 select coalesce(jsonb_agg(jsonb_build_object('nome',coalesce(nullif(trim(n.apelido),''),'Associado'),'entregue',e.entrega,'visto',e.leitura)),'[]'::jsonb)
 from direto_msg m join direto_conversa d on d.id=m.conversa
 join pv_evento_v4 e on e.mid=m.id
 cross join lateral (select case when d.menor=auth.uid() then d.maior else d.menor end as outro) par
 left join nomes_chat n on n.perfil=par.outro
 where d.id=p_conversa and d.estado='aceito' and auth.uid() in (d.menor,d.maior) and m.autor=auth.uid()
 and m.id=p_id and m.apagada_em is null and (e.entrega is not null or e.leitura is not null)
 and sessao_chat_autorizada(true) and permitido(auth.uid()) and permitido(par.outro)
 and suporte_liberado(auth.uid()) and suporte_liberado(par.outro)
$$;
revoke all on function public.mrg_info_pv_v4(bigint,uuid) from public,anon;
grant execute on function public.mrg_info_pv_v4(bigint,uuid) to authenticated;


set local search_path=mrg_comunidade_priv,pg_catalog;
create table config_v5(unica boolean primary key check(unica),prazo interval not null check(prazo>interval '0'));
insert into config_v5 values(true,interval '2 hours');
create table incidente_v5(
 id uuid primary key, grupo text not null, alvo uuid not null, moderador uuid not null,
 motivo text not null check(length(trim(motivo)) between 1 and 300), hora timestamptz not null default now(),
 numero int not null check(numero between 1 and 9), fase int not null, fim timestamptz,
 corrigido_em timestamptz,corrigido_por uuid,correcao text);
create index on incidente_v5(grupo,alvo,numero) where corrigido_em is null;
create table vinculo_v5(grupo text,mid bigint,caso uuid references incidente_v5(id),responsavel uuid not null,hora timestamptz default now(),primary key(grupo,mid));
create table aviso_v5(id bigint generated always as identity primary key,caso uuid references incidente_v5(id),dest uuid,corpo text not null,hora timestamptz default now(),lido timestamptz);
create index on aviso_v5(dest,id);
create table removida_v5(canal text,mid bigint,grupo text,ator uuid,autor uuid,quando timestamptz default now(),chave text,primary key(canal,mid));
create index on removida_v5(chave);
revoke all on config_v5,incidente_v5,vinculo_v5,aviso_v5,removida_v5 from public,anon,authenticated;
alter table config_v5 enable row level security;
alter table incidente_v5 enable row level security;
alter table vinculo_v5 enable row level security;
alter table aviso_v5 enable row level security;
alter table removida_v5 enable row level security;
alter table entrega_v4 enable row level security;
alter table pv_evento_v4 enable row level security;
create function mod_v5(g uuid,u uuid) returns boolean language sql stable set search_path=mrg_comunidade_priv,pg_catalog as $$
 select coalesce(grupo_moderador_v1(g,u),false) or exists(select from administradores where ativo and perfil=u and (titular or g is null))
$$;
create function restricao_v5(g uuid,u uuid) returns int language sql stable set search_path=mrg_comunidade_priv,pg_catalog as $$
 select case when mod_v5(g,u) or exists(select from administradores where ativo and perfil=u) then 0 else
 coalesce((select max(fase) from incidente_v5 where grupo=coalesce(g::text,'livre') and alvo=u and corrigido_em is null and fim>statement_timestamp()),0) end
$$;
create function guarda_v5(g uuid,escrita boolean) returns void language plpgsql set search_path=mrg_comunidade_priv,pg_catalog as $$
declare f int:=restricao_v5(g,auth.uid());
begin
 if f=3 then raise exception 'Acesso a este grupo temporariamente suspenso' using errcode='42501';end if;
 if escrita and f>0 then raise exception 'Envio neste grupo temporariamente suspenso' using errcode='42501';end if;
end$$;
create function controle_v5() returns trigger language plpgsql security definer set search_path=mrg_comunidade_priv,pg_catalog as $$
declare g uuid;u uuid:=auth.uid(); c text:=tg_argv[0];ch text;hora_msg timestamptz;apagar boolean:=false;adm boolean:=false;
begin
 if c='chat' then
  if new.destino is not null then
   if tg_op='INSERT' then return new;end if;
   if old.apagada_em is null and new.apagada_em is not null and not coalesce(mrg_comunidade_priv.adm(),false)
      and not coalesce(u=old.autor and statement_timestamp()<old.criado+(select prazo from config_v5 where unica),false) then
    raise exception 'Sem autorização ou fora do prazo para apagar';
   end if;
   return new;
  end if;
  hora_msg:=new.criado;
  if tg_op='UPDATE' then apagar:=old.apagada_em is null and new.apagada_em is not null;hora_msg:=old.criado;end if;
 elsif c='sala' then
  g:=new.sala;hora_msg:=new.hora;
  if tg_op='UPDATE' then apagar:=old.apagada is null and new.apagada is not null;hora_msg:=old.hora;end if;
 else
  if tg_op='INSERT' then return new;end if;
  hora_msg:=old.hora;apagar:=old.apagada_em is null and new.apagada_em is not null;
 end if;
 if c<>'pv' then
  if tg_op='INSERT' and restricao_v5(g,new.autor)>0 then raise exception 'Envio suspenso';end if;
  if tg_op='UPDATE' and u is not null then perform guarda_v5(g,not apagar);end if;
  adm:=mod_v5(g,u);
 end if;
 if apagar then
  if u is null or (not adm and (u is distinct from old.autor or not coalesce(statement_timestamp()<hora_msg+(select prazo from config_v5 where unica),false))) then
   raise exception 'Sem autorização ou fora do prazo para apagar';end if;
  if c='pv' then select chave into ch from direto_arquivos where mensagem=old.id and conversa=old.conversa;
  else ch:=old.arquivo;new.arquivo:=null;end if;
  insert into removida_v5 values(c,old.id,case when c='pv' then 'pv' else coalesce(g::text,'livre') end,u,old.autor,now(),ch);
  if c<>'pv' then
   insert into entrega_v4(c,mid,alvos,por_adm) values(c,old.id,'{}',old.autor<>u) on conflict do nothing;
  end if;
  new.texto:=case when c='pv' then 'Mensagem apagada' else '' end;
 end if;
 return new;
end$$;
create trigger controle5 before insert or update of apagada_em,texto on msg for each row execute function controle_v5('chat');
create trigger controle5 before insert or update of apagada,texto on salas_msg_v1 for each row execute function controle_v5('sala');
create trigger controle5 before update of apagada_em on direto_msg for each row execute function controle_v5('pv');

create function mrg_comunidade_priv.mrg_midia_v5(k text) returns boolean language sql stable security definer set search_path=mrg_comunidade_priv,pg_catalog as $$
 select not exists(select from removida_v5 where chave=k)
 and not exists(select from salas_arquivos_v2 where chave=k and canal='sala' and restricao_v5(destino,auth.uid())=3)
 and not exists(select from arquivos where chave=k and destino is null and restricao_v5(null,auth.uid())=3)
$$;
revoke all on function mrg_comunidade_priv.mrg_midia_v5(text) from public,anon;
grant execute on function mrg_comunidade_priv.mrg_midia_v5(text) to authenticated;
create policy mrg_midia5 on storage.objects as restrictive for select to authenticated using(bucket_id<>'mrg-comunidade-piloto' or mrg_comunidade_priv.mrg_midia_v5(name));
create table limpeza_v5(id bigint generated always as identity primary key,grupo text not null,ator uuid not null,hora timestamptz not null default clock_timestamp(),quantidade bigint not null);
create index on limpeza_v5(grupo,id);
alter table limpeza_v5 enable row level security;
revoke all on limpeza_v5 from public,anon,authenticated;
create function titular_limpeza_v5() returns boolean language sql stable set search_path=mrg_comunidade_priv,pg_catalog as $$
 select coalesce(sessao_chat_autorizada(true) and exists(
  select from administradores adm where adm.perfil=auth.uid() and adm.ativo
 ) and exists(
  select from auth.users a where a.id=auth.uid() and a.email_confirmed_at is not null
   and encode(sha256(convert_to(a.id::text,'UTF8')),'hex') in ('ef901de0c382c28e4de7242726f35c61ef226ad14d0ce3fafb62095468061761','0baa1a06e4736c4190250874529b3bd13da589491e8df4f9125f491d56e8d3f9')),false)
$$;
revoke all on function titular_limpeza_v5() from public,anon,authenticated;
create function public.mrg_disciplina_v5(p jsonb) returns jsonb language plpgsql security definer set search_path=mrg_comunidade_priv,pg_catalog as $$
declare u uuid:=auth.uid();op text:=p->>'acao';g uuid:=nullif(p->>'sala','')::uuid;
 k text:=coalesce(g::text,'livre');v uuid;cid uuid:=(p->>'caso')::uuid;ids bigint[];m bigint; quant int;n int;f int;dur int;
 nome text;msg_publica text;msg_priv text;mot text:=trim(p->>'motivo'); r incidente_v5%rowtype;gestor boolean;ret jsonb;
begin
 if u is null or not coalesce(suporte_liberado(u) and sessao_chat_autorizada(false),false) then raise exception 'Sessão inválida';end if;
 if op='avisos' then
  return coalesce((select jsonb_agg(to_jsonb(a)) from (select a1.id,a1.corpo,a1.hora from aviso_v5 a1 join incidente_v5 i1 on i1.id=a1.caso where a1.dest=u and a1.lido is null and (i1.alvo=u or mod_v5(nullif(i1.grupo,'livre')::uuid,u)) order by a1.id limit 30)a),'[]');
 end if;
 if op='ciente' then update aviso_v5 set lido=now() where id=(p->>'id')::bigint and dest=u and lido is null;return '{}'::jsonb;end if;
 if not coalesce(case when g is null then permitido(u) else salas_pode_v1(g,u,now()) end,false) then raise exception 'Grupo indisponível';end if;
 if op='zerar' then
  if not titular_limpeza_v5() or p->>'grupo' is distinct from k or not(p?'sala')
   or p->>'confirmacao' is distinct from 'ZERAR GRUPO' or p->'todos' is distinct from 'true'::jsonb
   or (g is not null and not exists(select from salas_v1 where id=g)) then raise exception 'Limpeza não autorizada ou confirmação inválida';end if;
  perform pg_advisory_xact_lock(case when g is null then 712265112 else 428912700 end::bigint);
  if p->>'versao' is distinct from (select coalesce(max(id),0)::text from limpeza_v5 where grupo=k) then raise exception 'Atualize o grupo antes de confirmar';end if;
  if g is null then
   with apagadas as (delete from msg where destino is null returning id,autor,arquivo),
   arquivos_bloqueados as (insert into removida_v5 select 'chat',id,k,u,autor,now(),arquivo from apagadas where arquivo is not null on conflict do nothing),
   fila as (delete from push_fila where fonte='chat' and mensagem in(select id from apagadas))
   select count(*) into quant from apagadas;
   update estado_grupo set geracao=geracao+1 where singleton;
  else
   with apagadas as (delete from salas_msg_v1 where sala=g returning id,autor,arquivo),
   arquivos_bloqueados as (insert into removida_v5 select 'sala',id,k,u,autor,now(),arquivo from apagadas where arquivo is not null on conflict do nothing),
   recibos_apagados as (delete from salas_recibos_v2 where canal='sala' and mensagem in(select id from apagadas)),
   fila as (delete from push_fila where fonte='sala' and mensagem in(select id from apagadas))
   select count(*) into quant from apagadas;
  end if;
  delete from fixacao_grupo_v1 where chave=coalesce(g::text,'geral');
  insert into limpeza_v5(grupo,ator,quantidade) values(k,u,quant);
  return jsonb_build_object('apagadas',quant);
 end if;
 gestor:=mod_v5(g,u);
 if op='estado' then
  f:=restricao_v5(g,u);
  return jsonb_build_object('fase',f,'gestor',gestor,'titular',dono(),'zerar',titular_limpeza_v5(),
   'nomeGrupo',case when g is null then 'Grupo Livre' else (select nome_s.nome from salas_v1 nome_s where nome_s.id=g) end,
   'limpeza',(select coalesce(max(id),0)::text from limpeza_v5 where grupo=k),'fim',(select max(fim) from incidente_v5 where grupo=k and alvo=u and corrigido_em is null and fim>now()),
   'publicos',case when f=3 then '[]'::jsonb else coalesce((select jsonb_agg(to_jsonb(a)) from
    (select av.corpo,av.hora from aviso_v5 av join incidente_v5 i on i.id=av.caso where i.grupo=k and av.dest is null and i.corrigido_em is null and i.fim>now() order by av.id desc limit 10)a),'[]') end);
 end if;
 if not gestor then raise exception 'Sem poderes neste grupo';end if;
 if op='historico' then
  return coalesce((select jsonb_agg(to_jsonb(h)) from (select i.id,i.hora,i.motivo,i.numero,i.fase,i.fim,i.corrigido_em,i.correcao,
    coalesce(nullif(trim(t.apelido),''),'Associado') nome,coalesce(nullif(trim(a.apelido),''),'Administrador') moderador,
    (select count(*) from vinculo_v5 where caso=i.id) quantidade
    from incidente_v5 i left join nomes_chat t on t.perfil=i.alvo left join nomes_chat a on a.perfil=i.moderador where i.grupo=k order by i.hora desc limit 100)h),'[]');
 end if;
 if cid is null or coalesce(length(mot),0) not between 1 and 300 then raise exception 'Informe ocorrência e motivo';end if;
 if op='corrigir' and dono() then
  select * into strict r from incidente_v5 where id=cid and grupo=k;
  perform pg_advisory_xact_lock(hashtextextended(k||r.alvo::text,5));
  update incidente_v5 set corrigido_em=now(),corrigido_por=u,correcao=mot where id=cid and corrigido_em is null and numero=(select max(numero) from incidente_v5 where grupo=k and alvo=r.alvo and corrigido_em is null);
  if not found then raise exception 'Reveja primeiro a ocorrência mais recente';end if;
  update aviso_v5 set lido=now() where caso=cid and lido is null;
  insert into aviso_v5(caso,dest,corpo) select cid,dest,'O titular anulou uma ocorrência neste grupo. A restrição correspondente foi retirada.' from aviso_v5 where caso=cid and dest is not null;
  return '{"ok":true}';
 end if;
 if op is distinct from 'registrar' then raise exception 'Ação indisponível';end if;
 ids:=array(select distinct x::bigint from jsonb_array_elements_text(p->'ids') x order by 1);
 if cardinality(ids) not between 1 and 40 then raise exception 'Selecione de 1 a 40 mensagens';end if;
 foreach m in array ids loop
  if g is null then select autor into strict v from msg where id=m and destino is null and not oculto and apagada_em is null for update;
  else select autor into strict v from salas_msg_v1 where id=m and sala=g and apagada is null for update;end if;
  if r.alvo is not null and v is distinct from r.alvo then raise exception 'Selecione um único autor';end if;
  r.alvo:=v;
 end loop;
 if v is null or v=u or mod_v5(g,v) or exists(select from administradores where perfil=v and ativo) then raise exception 'Administradores são isentos';end if;
 perform pg_advisory_xact_lock(hashtextextended(k||v::text,5));
 if exists(select from vinculo_v5 where grupo=k and mid=any(ids) and caso<>cid) then raise exception 'Já vinculada a outra ocorrência';end if;
 select * into r from incidente_v5 where id=cid;
 if found then
  if r.alvo<>v or r.grupo<>k or r.corrigido_em is not null then raise exception 'Ocorrência incompatível';end if;
  n:=r.numero;f:=r.fase;
 else
  if restricao_v5(g,v)>0 then raise exception 'Há uma penalidade vigente. Vincule ao incidente existente.';end if;
  select count(*)+1 into n from incidente_v5 where grupo=k and alvo=v and corrigido_em is null;
  if n>9 then raise exception 'Revisão do titular necessária';end if;
  f:=case when n%3=0 then n/3 else 0 end;
  dur:=case f when 1 then 24 when 2 then 48 when 3 then 24 end;
  insert into incidente_v5(id,grupo,alvo,moderador,motivo,numero,fase,fim) values(cid,k,v,u,mot,n,f,now()+dur*interval '1 hour');
  if f>0 then
   select nullif(trim(apelido),'') into nome from nomes_chat where perfil=v;
   if nome is null or nome like '%@%' then nome:='Associado';end if;
   msg_publica:=case f when 2 then nome||' recebeu uma advertência por reincidência e ficará 48 horas sem poder enviar mensagens neste grupo.'
    when 3 then nome||' está temporariamente sem acesso a este grupo por 24 horas devido à reincidência.' end;
   if msg_publica is not null then insert into aviso_v5(caso,corpo) values(cid,msg_publica);end if;
   msg_priv:=case when g is null then 'Grupo Livre' else (select nome_s.nome from salas_v1 nome_s where nome_s.id=g) end||' · '||coalesce(msg_publica,nome||' ficará 24 horas sem poder enviar mensagens neste grupo.');
   insert into aviso_v5(caso,dest,corpo) values(cid,v,msg_priv||case when f=3 then ' Nova ocorrência poderá colocar sua inscrição em risco.' else '' end);
   insert into aviso_v5(caso,dest,corpo) select cid,a.id,msg_priv from alerta_membros_v3(case when g is null then 'chat' else 'sala' end,g) a where mod_v5(g,a.id) and a.id<>v;
  end if;
 end if;
 insert into vinculo_v5 select k,x,cid,u,now() from unnest(ids)x on conflict do nothing;
 return jsonb_build_object('numero',n,'fase',f,'caso',cid);
end$$;
revoke all on function public.mrg_disciplina_v5(jsonb) from public,anon;
grant execute on function public.mrg_disciplina_v5(jsonb) to authenticated;
revoke all on function mod_v5(uuid,uuid),restricao_v5(uuid,uuid),guarda_v5(uuid,boolean),controle_v5() from public,anon,authenticated;
do $g$ declare src text:=pg_get_functiondef('public.mrg_comunidade_piloto(text,jsonb)'::regprocedure); marker text:=$m$
begin
$m$; extra text:=$x$ if p_acao='zerar_grupo' then raise exception 'Atualize a Comunidade para confirmar a limpeza';end if; if p->>'canal'='geral' then perform mrg_comunidade_priv.guarda_v5(null,p_acao in ('enviar','reservar','editar_minha'));end if;
$x$;begin
 if src is null or position(marker in src)=0 then raise exception 'Contrato incompatível mrg_comunidade_piloto(text,jsonb)';end if;
 execute replace(src,marker,marker||extra);
end $g$;
do $g$ declare src text:=pg_get_functiondef('public.mrg_comunidade_conversa_v2(text,jsonb)'::regprocedure); marker text:=$m$
begin
$m$; extra text:=$x$ if c='sala' then perform mrg_comunidade_priv.guarda_v5((p->>'sala')::uuid,p_acao in ('enviar','reservar','editar_minha'));end if;
$x$;begin
 if src is null or position(marker in src)=0 then raise exception 'Contrato incompatível mrg_comunidade_conversa_v2(text,jsonb)';end if;
 execute replace(src,marker,marker||extra);
end $g$;
do $g$ declare src text:=pg_get_functiondef('public.mrg_comunidade_salas_v1(text,jsonb)'::regprocedure); marker text:=$m$
begin
$m$; extra text:=$x$ if p->>'sala' is not null then perform mrg_comunidade_priv.guarda_v5((p->>'sala')::uuid,p_acao in ('enviar','editar'));end if;
$x$;begin
 if src is null or position(marker in src)=0 then raise exception 'Contrato incompatível mrg_comunidade_salas_v1(text,jsonb)';end if;
 execute replace(src,marker,marker||extra);
end $g$;
do $g$ declare src text:=pg_get_functiondef('public.mrg_comunidade_integrantes_v1(uuid)'::regprocedure); marker text:=$m$
begin
$m$; extra text:=$x$ perform mrg_comunidade_priv.guarda_v5(p_sala,false);
$x$;begin
 if src is null or position(marker in src)=0 then raise exception 'Contrato incompatível mrg_comunidade_integrantes_v1(uuid)';end if;
 execute replace(src,marker,marker||extra);
end $g$;
do $g$ declare src text:=pg_get_functiondef('public.mrg_info_grupo_v1(bigint,uuid,boolean)'::regprocedure); marker text:=$m$
begin
$m$; extra text:=$x$ perform mrg_comunidade_priv.guarda_v5(p_sala,false);
$x$;begin
 if src is null or position(marker in src)=0 then raise exception 'Contrato incompatível mrg_info_grupo_v1(bigint,uuid,boolean)';end if;
 execute replace(src,marker,marker||extra);
end $g$;
do $g$ declare src text:=pg_get_functiondef('public.mrg_fixacao_grupo_v1(uuid,text,bigint,integer,boolean)'::regprocedure); marker text:=$m$
begin
$m$; extra text:=$x$ perform mrg_comunidade_priv.guarda_v5(p_sala,false);
$x$;begin
 if src is null or position(marker in src)=0 then raise exception 'Contrato incompatível mrg_fixacao_grupo_v1(uuid,text,bigint,integer,boolean)';end if;
 execute replace(src,marker,marker||extra);
end $g$;
do $g$ declare src text:=pg_get_functiondef('public.mrg_comunidade_acao_v1(jsonb)'::regprocedure); marker text:=$m$
begin
$m$; extra text:=$x$ if c in ('geral','sala') then perform mrg_comunidade_priv.guarda_v5(case when c='sala' then g end,true);end if;
$x$;begin
 if src is null or position(marker in src)=0 then raise exception 'Contrato incompatível mrg_comunidade_acao_v1(jsonb)';end if;
 execute replace(src,marker,marker||extra);
end $g$;
do $g$ declare src text:=pg_get_functiondef('public.mrg_comunidade_alertas_v3(text,jsonb)'::regprocedure); marker text:=$m$
begin
$m$; extra text:=$x$ if p->>'canal'='geral' or p->>'sala_tipo'='sala' then perform mrg_comunidade_priv.guarda_v5(case when p->>'sala_tipo'='sala' then (p->>'sala')::uuid end,p_acao='enviar');end if;
$x$;begin
 if src is null or position(marker in src)=0 then raise exception 'Contrato incompatível mrg_comunidade_alertas_v3(text,jsonb)';end if;
 execute replace(src,marker,marker||extra);
end $g$;
create function elegiveis_v5() returns trigger language plpgsql security definer set search_path=mrg_comunidade_priv,pg_catalog as $$
declare g uuid;
begin
 if new.c='sala' then select sala into strict g from salas_msg_v1 where id=new.mid;end if;
 new.alvos:=array(select x from unnest(new.alvos)x where restricao_v5(g,x)<>3);
 return new;
end$$;
revoke all on function elegiveis_v5() from public,anon,authenticated;
create trigger filtrar5 before insert on entrega_v4 for each row execute function elegiveis_v5();
do $t$ declare src text:=pg_get_functiondef('public.mrg_info_grupo_v1(bigint,uuid,boolean)'::regprocedure); marker text:=$m$where e.leitor<>u and (e.entregue_em is not null or e.visto_em is not null)$m$;begin
 if position(marker in src)=0 then raise exception 'Contrato inesperado mrg_info_grupo_v1(bigint,uuid,boolean)';end if;
 execute replace(src,marker,$r$where e.leitor<>u and (e.entregue_em is not null or e.visto_em is not null)
 and not exists(select from mrg_comunidade_priv.entrega_v4 z where z.c=case when p_sala is null then 'chat' else 'sala' end and z.mid=p_id and not(e.leitor=any(z.alvos)))$r$);
end $t$;
do $t$ declare src text:=pg_get_functiondef('public.mrg_comunidade_alertas_v3(text,jsonb)'::regprocedure); marker text:=$m$w.conversa=x.conversa),$m$;begin
 if position(marker in src)=0 then raise exception 'Contrato inesperado mrg_comunidade_alertas_v3(text,jsonb)';end if;
 execute replace(src,marker,$r$w.conversa=x.conversa
 where case when x.conversa='geral' then mrg_comunidade_priv.restricao_v5(null,u)<>3
 when x.conversa like 'sala:%' then mrg_comunidade_priv.restricao_v5(substr(x.conversa,6)::uuid,u)<>3 else true end),$r$);
end $t$;
commit;
