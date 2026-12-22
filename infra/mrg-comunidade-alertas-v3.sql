
create table mrg_comunidade_priv.alerta_visto_v3(
 perfil uuid references auth.users on delete cascade, conversa text not null, ultimo bigint not null default 0,
 primary key(perfil,conversa)
);
create table mrg_comunidade_priv.alerta_mencoes_v3(
 fonte text not null check(fonte in ('chat','sala')), mensagem bigint not null,
 alvo uuid references auth.users on delete cascade, conversa text not null, autor uuid references auth.users on delete cascade,
 rotulo text not null, todos boolean not null default false, criada timestamptz not null default now(), vista_em timestamptz,
 primary key(fonte,mensagem,alvo)
);
create index alerta_mencoes_v3_alvo on mrg_comunidade_priv.alerta_mencoes_v3(alvo,conversa,mensagem desc);
alter table mrg_comunidade_priv.alerta_visto_v3 enable row level security;
alter table mrg_comunidade_priv.alerta_mencoes_v3 enable row level security;
revoke all on mrg_comunidade_priv.alerta_visto_v3,mrg_comunidade_priv.alerta_mencoes_v3 from public,anon,authenticated;

create function mrg_comunidade_priv.alerta_membros_v3(c text,s uuid)
returns table(id uuid,nome text,login text) language sql stable set search_path='' as $$
 with candid as (
   select a.perfil from mrg_comunidade_priv.administradores a where a.ativo
    and (c='chat' and mrg_comunidade_priv.eh_adm(a.perfil)
     or c='sala' and (a.titular or (exists(select from mrg_comunidade_priv.salas_v1 x where x.id=s and x.tipo='elite')
       and mrg_comunidade_priv.eh_adm(a.perfil) and mrg_comunidade_priv.nome_equipe(a.perfil) is not null)))
   union
   select f.id from public.perfis f where not coalesce(f.bloqueio_administrativo,false) and not coalesce(f.cadastro_inativo,false)
      and upper(coalesce(f.nivel_acesso,''))<>'BLOQUEADO'
      and (c='chat' and exists(select from mrg_comunidade_priv.piloto p where p.perfil=f.id and p.ativo)
       or c='sala' and (exists(select from mrg_comunidade_priv.salas_membros_v1 m where m.sala=s and m.perfil=f.id)
         or (exists(select from mrg_comunidade_priv.salas_v1 x where x.id=s and x.tipo='elite')
          and (mrg_comunidade_priv.nome_equipe(f.id) is not null or mrg_comunidade_priv.salas_elegivel_elite_v1(f.id,now())))))
 )
 select a.id,coalesce(mrg_comunidade_priv.nome_equipe(a.id),nullif(btrim(n.apelido),''),nullif(split_part(btrim(coalesce(f.nome,'')),' ',1),''),'Associado'),
  case when mrg_comunidade_priv.dono() then a.email end
 from candid cand join auth.users a on a.id=cand.perfil left join public.perfis f on f.id=a.id left join mrg_comunidade_priv.nomes_chat n on n.perfil=a.id
 where (c='chat' and mrg_comunidade_priv.permitido(auth.uid()) or c='sala' and mrg_comunidade_priv.salas_pode_v1(s,auth.uid(),now()));
$$;
revoke all on function mrg_comunidade_priv.alerta_membros_v3(text,uuid) from public,anon,authenticated;

create function mrg_comunidade_priv.alerta_visiveis_v3(u uuid)
returns table(fonte text,id bigint,conversa text,lida boolean) language sql stable set search_path='' as $$
 select 'chat',m.id,case when m.destino is null then 'geral' else 'adm:'||m.destino::text end,
   exists(select from mrg_comunidade_priv.recibos r where r.mensagem=m.id and r.leitor=u and r.estado=3)
 from mrg_comunidade_priv.msg m
 where u=auth.uid() and m.autor<>u and not m.oculto and m.apagada_em is null and m.criado>now()-interval '30 days'
  and ((m.destino is null and mrg_comunidade_priv.permitido(u) and m.criado>=mrg_comunidade_priv.corte_grupo())
       or (m.destino=u or (m.destino is not null and m.autor=m.destino and mrg_comunidade_priv.adm() and m.id>mrg_comunidade_priv.corte_adm(m.destino))))
 union all
 select 'direto',m.id,'direto:'||m.conversa::text,coalesce(m.recibo,0)>=3
 from mrg_comunidade_priv.direto_msg m join mrg_comunidade_priv.direto_conversa c on c.id=m.conversa
 where u=auth.uid() and m.autor<>u and m.apagada_em is null and m.hora>now()-interval '30 days' and c.estado='aceito' and u in(c.menor,c.maior) and mrg_comunidade_priv.permitido(u)
 union all
 select 'sala',m.id,'sala:'||m.sala::text,exists(select from mrg_comunidade_priv.salas_recibos_v2 r where r.canal='sala' and r.mensagem=m.id and r.leitor=u and r.estado=3)
 from mrg_comunidade_priv.salas_msg_v1 m where u=auth.uid() and m.autor is distinct from u and m.apagada is null and m.hora>now()-interval '30 days'
  and mrg_comunidade_priv.salas_pode_v1(m.sala,u,now())
 union all
 select 'atendimento',m.id,'at:'||m.associado::text,exists(select from mrg_comunidade_priv.salas_recibos_v2 r where r.canal='atendimento' and r.mensagem=m.id and r.leitor=u and r.estado=3)
 from mrg_comunidade_priv.atendimento_mensagens_v1 m where u=auth.uid() and m.autor is distinct from u and m.hora>now()-interval '30 days'
  and mrg_comunidade_priv.salas_contexto_v2('atendimento',m.associado,u);
$$;
revoke all on function mrg_comunidade_priv.alerta_visiveis_v3(uuid) from public,anon,authenticated;

create function public.mrg_comunidade_alertas_v3(p_acao text,p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c text; s uuid; chave text; ultimo bigint; maximo bigint; term text; alvos uuid[]; todos boolean; mid bigint; texto text; res jsonb; n int;
begin
 if u is null or not mrg_comunidade_priv.suporte_liberado(u) or not mrg_comunidade_priv.sessao_chat_autorizada(p_acao='enviar') then
  raise exception 'Sem acesso à Comunidade' using errcode='42501';
 end if;
 if p_acao='resumo' then
   with v as (select x.*,coalesce(w.ultimo,0) visto, exists(select from mrg_comunidade_priv.alerta_mencoes_v3 a
      where a.fonte=x.fonte and a.mensagem=x.id and a.alvo=u and a.vista_em is null) mencao
      from mrg_comunidade_priv.alerta_visiveis_v3(u) x left join mrg_comunidade_priv.alerta_visto_v3 w on w.perfil=u and w.conversa=x.conversa),
   t as (select conversa,count(*) filter(where not lida and id>visto) qtd,
       coalesce(to_jsonb((array_agg(id order by id desc) filter(where mencao and not lida))[1:20]),'[]'::jsonb) mencoes
      from v group by conversa)
   select jsonb_build_object('total',coalesce(sum(qtd),0),'conversas',coalesce(jsonb_agg(jsonb_build_object('chave',conversa,'qtd',qtd,'mencoes',mencoes) order by conversa) filter(where qtd>0 or jsonb_array_length(mencoes)>0),'[]'::jsonb)) into res from t;
   return res;
 end if;
 if p_acao='visto' then
   chave:=p->>'conversa';
   if chave is null or length(chave)>55 then raise exception 'Conversa inválida'; end if;
   select max(id) into maximo from mrg_comunidade_priv.alerta_visiveis_v3(u) x where x.conversa=chave;
   if maximo is null then return jsonb_build_object('ok',true); end if;
   ultimo:=least(maximo,coalesce(nullif(p->>'ultimo','')::bigint,maximo));
   insert into mrg_comunidade_priv.alerta_visto_v3 values(u,chave,ultimo)
     on conflict(perfil,conversa) do update set ultimo=greatest(alerta_visto_v3.ultimo,excluded.ultimo);
   return jsonb_build_object('ok',true);
 end if;
 if p_acao='mencao_vista' then
   chave:=p->>'conversa'; mid:=nullif(p->>'id','')::bigint;
   update mrg_comunidade_priv.alerta_mencoes_v3 a set vista_em=now() where a.alvo=u and a.conversa=chave and a.mensagem=mid
      and exists(select from mrg_comunidade_priv.alerta_visiveis_v3(u) v where v.conversa=chave and v.fonte=a.fonte and v.id=mid);
   return jsonb_build_object('ok',true);
 end if;
 c:=case when p->>'canal'='geral' then 'chat' when p->>'sala_tipo'='sala' then 'sala' else '' end;
 s:=case when c='sala' then nullif(p->>'sala','')::uuid end;
 if (c='chat' and not mrg_comunidade_priv.permitido(u)) or (c='sala' and not mrg_comunidade_priv.salas_pode_v1(s,u,now())) or c='' then raise exception 'Menções só estão disponíveis em grupos autorizados' using errcode='42501'; end if;
 chave:=case when c='chat' then 'geral' else 'sala:'||s::text end;
 if p_acao='buscar' then
   term:=lower(left(coalesce(p->>'busca',''),100));
   select count(*) into n from mrg_comunidade_priv.alerta_membros_v3(c,s);
   return jsonb_build_object('todos',n<=32 or mrg_comunidade_priv.dono() or (c='chat' and mrg_comunidade_priv.adm()),
       'pessoas',(select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'nome',x.nome) order by lower(x.nome)),'[]'::jsonb)
       from (select * from mrg_comunidade_priv.alerta_membros_v3(c,s) y where y.id<>u and (term='' or position(term in lower(y.nome))>0 or position(term in lower(coalesce(y.login,'')))>0) order by lower(y.nome) limit 20)x));
 end if;
 if p_acao<>'enviar' then raise exception 'Ação inválida'; end if;
 texto:=coalesce(p->>'texto',''); todos:=coalesce((p->>'mencao_todos')::boolean,false);
 if jsonb_typeof(p->'mencoes')='array' then
   if jsonb_array_length(p->'mencoes')>20 then raise exception 'Limite de 20 menções individuais'; end if;
   select coalesce(array_agg(distinct z::uuid),array[]::uuid[]) into alvos from jsonb_array_elements_text(p->'mencoes') z;
 else alvos:=array[]::uuid[]; end if;
 if exists(select from unnest(alvos) a where a=u or not exists(select from mrg_comunidade_priv.alerta_membros_v3(c,s) x where x.id=a and position('@'||x.nome in texto)>0)) then raise exception 'Selecione novamente a pessoa mencionada'; end if;
 if todos then
  select count(*) into n from mrg_comunidade_priv.alerta_membros_v3(c,s);
  if n>32 and not (mrg_comunidade_priv.dono() or c='chat' and mrg_comunidade_priv.adm()) then raise exception 'Apenas a administração menciona todos neste grupo'; end if;
  if position('@todos' in lower(texto))=0 then raise exception 'Escolha @todos antes de enviar'; end if;
  perform pg_advisory_xact_lock(38172811,hashtext(chave));
  if exists(select from mrg_comunidade_priv.alerta_mencoes_v3 a where a.conversa=chave and a.autor=u and a.todos and a.criada>now()-interval '1 minute') then raise exception 'Aguarde um minuto antes de mencionar todos novamente'; end if;
 end if;
 if c='chat' then
   res:=public.mrg_comunidade_piloto('enviar',p);
   select max(m.id) into mid from mrg_comunidade_priv.msg m where m.autor=u and m.destino is null;
 else
   res:=public.mrg_comunidade_conversa_v2('enviar',p||jsonb_build_object('tipo','sala'));
   mid:=(res->>'id')::bigint;
 end if;
 if mid is null then raise exception 'Mensagem não confirmada'; end if;
 insert into mrg_comunidade_priv.alerta_mencoes_v3(fonte,mensagem,alvo,conversa,autor,rotulo,todos)
   select c,mid,x.id,chave,u,case when todos then 'todos' else x.nome end,todos from mrg_comunidade_priv.alerta_membros_v3(c,s) x
    where x.id<>u and (todos or x.id=any(alvos))
   on conflict do nothing;
 return res;
end;
$$;
revoke all on function public.mrg_comunidade_alertas_v3(text,jsonb) from public,anon,authenticated;
grant execute on function public.mrg_comunidade_alertas_v3(text,jsonb) to authenticated;

create function mrg_comunidade_priv.alerta_mencao_limpar_v3() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if tg_op='DELETE' then delete from mrg_comunidade_priv.alerta_mencoes_v3 a where a.fonte=tg_argv[0] and a.mensagem=old.id; return null; end if;
 if tg_argv[0]='chat' then
   delete from mrg_comunidade_priv.alerta_mencoes_v3 a where a.fonte='chat' and a.mensagem=old.id and (new.oculto or new.apagada_em is not null or position('@'||a.rotulo in new.texto)=0);
 else
   delete from mrg_comunidade_priv.alerta_mencoes_v3 a where a.fonte='sala' and a.mensagem=old.id and (new.apagada is not null or position('@'||a.rotulo in new.texto)=0);
 end if;
 return null;
end;
$$;
create trigger mrg_alerta_mencao_chat_v3 after update or delete on mrg_comunidade_priv.msg for each row execute function mrg_comunidade_priv.alerta_mencao_limpar_v3('chat');
create trigger mrg_alerta_mencao_sala_v3 after update or delete on mrg_comunidade_priv.salas_msg_v1 for each row execute function mrg_comunidade_priv.alerta_mencao_limpar_v3('sala');

create function mrg_comunidade_priv.alerta_chave_v3(f text,m bigint) returns text
language sql stable set search_path='' as $$
 select case f when 'chat' then (select case when destino is null then 'geral' else 'adm:'||destino::text end from mrg_comunidade_priv.msg where id=m)
   when 'direto' then (select 'direto:'||conversa::text from mrg_comunidade_priv.direto_msg where id=m)
   when 'sala' then (select 'sala:'||sala::text from mrg_comunidade_priv.salas_msg_v1 where id=m)
   when 'atendimento' then (select 'at:'||associado::text from mrg_comunidade_priv.atendimento_mensagens_v1 where id=m)
 end
$$;
revoke all on function mrg_comunidade_priv.alerta_chave_v3(text,bigint) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION mrg_comunidade_priv.push_naolida(p uuid, f text, m bigint)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select (case f when 'chat' then not exists(
   select 1 from mrg_comunidade_priv.recibos r where r.mensagem=m and r.leitor=p and r.estado=3)
 when 'direto' then exists(select 1 from mrg_comunidade_priv.direto_msg d where d.id=m and d.recibo<3)
 when 'sala' then not exists(select 1 from mrg_comunidade_priv.salas_recibos_v2 r where r.canal='sala' and r.mensagem=m and r.leitor=p and r.estado=3)
 when 'atendimento' then not exists(select 1 from mrg_comunidade_priv.salas_recibos_v2 r where r.canal='atendimento' and r.mensagem=m and r.leitor=p and r.estado=3)
 else false end) and not exists(select 1 from mrg_comunidade_priv.alerta_visto_v3 w where w.perfil=p and w.conversa=mrg_comunidade_priv.alerta_chave_v3(f,m) and w.ultimo>=m)
$function$;
CREATE OR REPLACE FUNCTION mrg_comunidade_priv.push_elegivel(p uuid, f text, m bigint)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select 1 from mrg_comunidade_priv.push_config s where s.ativo and (s.piloto is null or p=any(s.piloto)))
 and (coalesce(mrg_comunidade_priv.suporte_liberado(p),false) or mrg_comunidade_priv.eh_adm(p)) and
 case f
 when 'chat' then exists(
   select 1 from mrg_comunidade_priv.msg x where x.id=m and x.autor<>p
   and not x.oculto and x.apagada_em is null and
   case when x.destino is null then (coalesce(mrg_comunidade_priv.permitido(p),false) or mrg_comunidade_priv.eh_adm(p))
        when x.destino=p then true
        when x.autor=x.destino then exists(select 1 from mrg_comunidade_priv.administradores a where a.perfil=p and a.ativo)
        else false end)
 when 'direto' then (coalesce(mrg_comunidade_priv.permitido(p),false) or mrg_comunidade_priv.eh_adm(p)) and exists(
   select 1 from mrg_comunidade_priv.direto_msg x
   join mrg_comunidade_priv.direto_conversa c on c.id=x.conversa
   where x.id=m and x.autor<>p and x.apagada_em is null and c.estado='aceito' and p in(c.menor,c.maior))

 when 'sala' then exists(
   select 1 from mrg_comunidade_priv.salas_msg_v1 x join mrg_comunidade_priv.salas_v1 s on s.id=x.sala
   where x.id=m and x.autor is distinct from p and x.apagada is null
   and (exists(select 1 from mrg_comunidade_priv.administradores a where a.perfil=p and a.ativo and a.titular)
    or (exists(select 1 from public.perfis f where f.id=p and not coalesce(f.bloqueio_administrativo,false) and not coalesce(f.cadastro_inativo,false)
            and upper(coalesce(f.nivel_acesso,''))<>'BLOQUEADO')
      and (exists(select 1 from mrg_comunidade_priv.salas_membros_v1 z where z.sala=s.id and z.perfil=p)
        or (s.tipo='elite' and (mrg_comunidade_priv.nome_equipe(p) is not null or mrg_comunidade_priv.salas_elegivel_elite_v1(p,now())))))))
 when 'atendimento' then exists(
   select 1 from mrg_comunidade_priv.atendimento_mensagens_v1 x where x.id=m and x.autor is distinct from p
    and (x.associado=p or mrg_comunidade_priv.atendente_v1(p)
      or exists(select 1 from mrg_comunidade_priv.administradores a where a.perfil=p and a.ativo and
        (a.titular or (mrg_comunidade_priv.eh_adm(p) and mrg_comunidade_priv.nome_equipe(p) in ('MRG Exterminador de Sinais','MRG Exterminador de Sinais Suporte'))))))
 else false end
$function$;
-- Opt-in remains required on each device. No subscriptions are added automatically.
update mrg_comunidade_priv.push_config set piloto=null where singleton and ativo;
