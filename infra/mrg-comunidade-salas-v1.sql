
create table mrg_comunidade_priv.salas_v1 (
 id uuid primary key default gen_random_uuid(),
 nome text not null check(char_length(nome) between 2 and 60),
 tipo text not null check(tipo in ('elite','convite')),
 criada timestamptz not null default now()
);
create unique index salas_v1_elite on mrg_comunidade_priv.salas_v1(tipo) where tipo='elite';
create table mrg_comunidade_priv.salas_membros_v1 (
 sala uuid references mrg_comunidade_priv.salas_v1 on delete cascade,
 perfil uuid not null references auth.users on delete cascade,
 primary key(sala,perfil)
);
create index salas_membros_v1_perfil on mrg_comunidade_priv.salas_membros_v1(perfil);
create table mrg_comunidade_priv.salas_msg_v1 (
 id bigint generated always as identity primary key,
 sala uuid not null references mrg_comunidade_priv.salas_v1 on delete cascade,
 autor uuid references auth.users on delete set null,
 texto text not null check(char_length(texto)<=2000),
 hora timestamptz not null default now(),
 editada timestamptz,
 apagada timestamptz
);
create index salas_msg_v1_sala_id on mrg_comunidade_priv.salas_msg_v1(sala,id desc);
alter table mrg_comunidade_priv.salas_v1 enable row level security;
alter table mrg_comunidade_priv.salas_membros_v1 enable row level security;
alter table mrg_comunidade_priv.salas_msg_v1 enable row level security;
revoke all on mrg_comunidade_priv.salas_v1,mrg_comunidade_priv.salas_membros_v1,mrg_comunidade_priv.salas_msg_v1 from public,anon,authenticated;
revoke all on sequence mrg_comunidade_priv.salas_msg_v1_id_seq from public,anon,authenticated;

insert into mrg_comunidade_priv.salas_v1 (nome,tipo) values ('Grupo Elite','elite');
-- Contas fixas do Grupo Elite: vinculadas separadamente na base de produção.

create function mrg_comunidade_priv.salas_elegivel_elite_v1(u uuid,t timestamptz) returns boolean
language sql stable set search_path='' as $$
 with dia as (select (t at time zone 'America/Sao_Paulo')::date as hoje),
 ultimo as (
  select h.id,h.validade_fim,pp.plano,
    (pp.plano is null and l.historico_id=h.id and l.validade_ate>=dia.hoje) as legado
  from dia join public.historico_financeiro h on h.perfil_id=u
  left join mrg_parceria_v1.planos_pagamentos_v1 pp on pp.historico_id=h.id
  left join mrg_private.elite_1k_legado_v1 l on l.perfil_id=h.perfil_id
  where h.acao='PAGO' and coalesce(h.valor_mensalidade,0)>0.10
   and h.data_pagamento<=dia.hoje and h.criado_em<=t order by h.id desc limit 1
 )
 select exists (
  select 1 from public.perfis p cross join dia
  where p.id=u and not coalesce(p.bloqueio_administrativo,false) and not coalesce(p.cadastro_inativo,false)
   and upper(coalesce(p.nivel_acesso,''))<>'BLOQUEADO'
   and (
    exists (select 1 from mrg_mentoria_priv.adesoes a where a.perfil=u
        and a.valor>0 and a.pago_em<=dia.hoje
        and (dia.hoje<a.pago_em+30 or exists (
          select 1 from mrg_mentoria_priv.renovacoes ar where ar.adesao=a.id and ar.valor>0
           and ar.pago_em<=dia.hoje and ar.inicio<=dia.hoje and dia.hoje<ar.fim)))
    or exists (select 1 from ultimo x where (x.plano='ELITE' or x.legado)
     and p.liberado and p.nivel_acesso in ('PRO_ATIVO','PRO_CARENCIA')
     and dia.hoje<=coalesce(
      case when coalesce(p.pro_ultimo_vencimento,p.validade_fim)=x.validade_fim then p.carencia_ate end,
      x.validade_fim+coalesce((select min(c.carencia_pro_dias)::int from public.configuracao_acesso_mrg c),2)))
   )
 );
$$;
revoke all on function mrg_comunidade_priv.salas_elegivel_elite_v1(uuid,timestamptz) from public,anon,authenticated;

create function mrg_comunidade_priv.salas_pode_v1(g uuid,u uuid,t timestamptz) returns boolean
language sql stable set search_path='' as $$
 select u is not null and exists (
  select 1 from mrg_comunidade_priv.salas_v1 s where s.id=g
  and (mrg_comunidade_priv.dono()
   or (exists(select 1 from public.perfis p where p.id=u
    and not coalesce(p.bloqueio_administrativo,false) and not coalesce(p.cadastro_inativo,false)
    and upper(coalesce(p.nivel_acesso,''))<>'BLOQUEADO')
    and (exists(select 1 from mrg_comunidade_priv.salas_membros_v1 m where m.sala=g and m.perfil=u)
      or (s.tipo='elite' and (mrg_comunidade_priv.nome_equipe(u) is not null or mrg_comunidade_priv.salas_elegivel_elite_v1(u,t))))))
 );
$$;
revoke all on function mrg_comunidade_priv.salas_pode_v1(uuid,uuid,timestamptz) from public,anon,authenticated;

create function public.mrg_comunidade_salas_v1(p_acao text,p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); g uuid; alvo uuid; mid bigint; n text; body text; ret jsonb; eh_dono boolean; tipo_sala text;
begin
 if u is null or not mrg_comunidade_priv.suporte_liberado(u) then
   raise exception 'Entre no MRG com um cadastro ativo' using errcode='42501';
 end if;
 if not mrg_comunidade_priv.sessao_chat_autorizada(p_acao in ('enviar','editar') or (p_acao='apagar' and not mrg_comunidade_priv.dono())) then
   raise exception 'Comunidade ativa em outro celular ou mensagem disponível só no atalho móvel' using errcode='42501';
 end if;
 eh_dono:=mrg_comunidade_priv.dono();
 if p_acao='listar' then
  return jsonb_build_object('administrar',eh_dono,'grupos',
    (select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'nome',s.nome,'tipo',s.tipo) order by s.tipo desc,s.criada),'[]'::jsonb)
     from mrg_comunidade_priv.salas_v1 s
     where mrg_comunidade_priv.salas_pode_v1(s.id,u,now())));
 end if;
 if p_acao='criar' then
  if not eh_dono then raise exception 'Somente o administrador cria grupos' using errcode='42501'; end if;
  n:=btrim(p->>'nome');
  if n is null or char_length(n) not between 2 and 60 or n ~ '[[:cntrl:]]' or lower(n) in ('grupo elite','grupo geral') then
    raise exception 'Escolha outro nome, de 2 a 60 caracteres'; end if;
  perform pg_advisory_xact_lock(1194937841,2);
  if (select count(*) from mrg_comunidade_priv.salas_v1 where tipo='convite')>=30 then
    raise exception 'Limite de grupos privados atingido'; end if;
  if exists (select 1 from mrg_comunidade_priv.salas_v1 where lower(nome)=lower(n)) then
    raise exception 'Já existe um grupo com esse nome'; end if;
  insert into mrg_comunidade_priv.salas_v1(nome,tipo) values(n,'convite') returning id into g;
  return jsonb_build_object('id',g,'nome',n,'tipo','convite');
 end if;
 g:=nullif(p->>'sala','')::uuid;
 if not mrg_comunidade_priv.salas_pode_v1(g,u,now()) then
   raise exception 'Você não tem mais acesso a este grupo' using errcode='42501'; end if;
 select tipo into tipo_sala from mrg_comunidade_priv.salas_v1 where id=g;
 if p_acao in ('adicionar','retirar') then
   if not eh_dono or tipo_sala<>'convite' then
     raise exception 'Este grupo não aceita alteração manual de participantes' using errcode='42501'; end if;
   select id into alvo from public.perfis where lower(email)=lower(btrim(p->>'email'));
   if alvo is null or (p_acao='adicionar' and not mrg_comunidade_priv.suporte_liberado(alvo)) then
     raise exception 'Cadastro não encontrado ou inativo'; end if;
   if p_acao='adicionar' then
      insert into mrg_comunidade_priv.salas_membros_v1 values(g,alvo) on conflict do nothing;
   else delete from mrg_comunidade_priv.salas_membros_v1 where sala=g and perfil=alvo;
   end if;
   return jsonb_build_object('ok',true);
 end if;
 if p_acao='ler' then
   select coalesce(jsonb_agg(jsonb_build_object('id',m.id,'hora',m.hora,'texto',
    case when m.apagada is null then m.texto else '' end,'apagada',m.apagada is not null,
    'editada',m.editada is not null,'minha',coalesce(m.autor=u,false),'nome',
    coalesce(mrg_comunidade_priv.nome_equipe(m.autor),np.apelido,split_part(nullif(f.nome,''),' ',1),'Associado'))
    order by m.id),'[]'::jsonb) into ret
   from (select x.* from mrg_comunidade_priv.salas_msg_v1 x where x.sala=g
      and (p->>'antes' is null or x.id<(p->>'antes')::bigint) order by x.id desc limit 40) m
   left join mrg_comunidade_priv.nomes_chat np on np.perfil=m.autor
   left join public.perfis f on f.id=m.autor;
   return ret;
 end if;
 if p_acao in ('enviar','editar') then
   body:=btrim(p->>'texto');
   if body is null or char_length(body) not between 1 and 2000 then raise exception 'Digite até 2.000 caracteres'; end if;
 end if;
 if p_acao='enviar' then
   insert into mrg_comunidade_priv.salas_msg_v1(sala,autor,texto) values(g,u,body) returning id into mid;
 elsif p_acao='editar' then
   update mrg_comunidade_priv.salas_msg_v1 set texto=body,editada=now()
    where sala=g and id=(p->>'id')::bigint and autor=u and apagada is null returning id into mid;
 elsif p_acao='apagar' then
   update mrg_comunidade_priv.salas_msg_v1 set texto='',apagada=now()
    where sala=g and id=(p->>'id')::bigint and (autor=u or eh_dono) and apagada is null returning id into mid;
 else raise exception 'Ação inválida';
 end if;
 if mid is null then raise exception 'Mensagem indisponível'; end if;
 return jsonb_build_object('id',mid);
end;
$$;
revoke all on function public.mrg_comunidade_salas_v1(text,jsonb) from public,anon,authenticated;
grant execute on function public.mrg_comunidade_salas_v1(text,jsonb) to authenticated;
