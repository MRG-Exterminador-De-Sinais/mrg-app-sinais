-- Aplicar depois de grupos-automaticos-v2. O bucket continua privado.
create table mrg_comunidade_priv.direto_arquivos(
 chave text primary key, conversa uuid not null references mrg_comunidade_priv.direto_conversa(id),
 autor uuid not null references auth.users(id), tipo text not null check(tipo in ('image','audio','video')),
 criado timestamptz not null default now(), mensagem bigint unique references mrg_comunidade_priv.direto_msg(id)
);
create index direto_reserva_autor on mrg_comunidade_priv.direto_arquivos(autor,criado);
alter table mrg_comunidade_priv.direto_arquivos enable row level security;
revoke all on mrg_comunidade_priv.direto_arquivos from public,anon,authenticated;
create function mrg_comunidade_priv.par_aceito_v1(c uuid,u uuid) returns boolean language sql stable set search_path='' as $$
 select exists(select from mrg_comunidade_priv.direto_conversa d where d.id=c and u in(d.menor,d.maior) and d.estado='aceito'
 and mrg_comunidade_priv.permitido(d.menor) and mrg_comunidade_priv.permitido(d.maior));
$$;
revoke all on function mrg_comunidade_priv.par_aceito_v1(uuid,uuid) from public,anon,authenticated;
create function mrg_comunidade_priv.direto_storage_v1(k text,escrita boolean) returns boolean language sql stable security definer set search_path='' as $$
 select k like 'pv-v1/%' and mrg_comunidade_priv.sessao_chat_autorizada(escrita) and exists(
 select from mrg_comunidade_priv.direto_arquivos a where a.chave=k and mrg_comunidade_priv.par_aceito_v1(a.conversa,auth.uid())
 and case when escrita then a.autor=auth.uid() and a.mensagem is null and a.criado>now()-interval '15 minutes'
 else exists(select from mrg_comunidade_priv.direto_msg m where m.id=a.mensagem and m.conversa=a.conversa and m.autor=a.autor and m.apagada_em is null) end);
$$;
revoke all on function mrg_comunidade_priv.direto_storage_v1(text,boolean) from public,anon;
grant execute on function mrg_comunidade_priv.direto_storage_v1(text,boolean) to authenticated;
create policy "MRG diretas reserva v1" on storage.objects for insert to authenticated with check(
 bucket_id='mrg-comunidade-piloto' and storage.allow_only_operation('storage.object.upload') and mrg_comunidade_priv.direto_storage_v1(name,true));
create policy "MRG diretas leitura v1" on storage.objects for select to authenticated using(
 bucket_id='mrg-comunidade-piloto' and storage.allow_any_operation(array['storage.object.get_authenticated','object.get_authenticated_info','object.head_authenticated_info']) and mrg_comunidade_priv.direto_storage_v1(name,false));
create table mrg_comunidade_priv.reacao_v1(
 canal text not null check(canal in ('geral','sala','direto')), mensagem bigint not null,
 autor uuid not null references auth.users(id) on delete cascade, emoji text not null check(emoji in ('👍','❤️','😂','😮','😢','🙏')),
 primary key(canal,mensagem,autor));
alter table mrg_comunidade_priv.reacao_v1 enable row level security;
revoke all on mrg_comunidade_priv.reacao_v1 from public,anon,authenticated;
alter table mrg_comunidade_priv.direto_msg add column resposta bigint;
alter table mrg_comunidade_priv.salas_msg_v1 add column resposta bigint;
alter table mrg_comunidade_priv.msg add column resposta bigint;
create function mrg_comunidade_priv.texto_local_v1(c text,g uuid,m bigint)
returns text language sql stable set search_path='' as $$
 select case c
 when 'geral' then (select coalesce(nullif(texto,''),'Anexo') from mrg_comunidade_priv.msg where id=m and destino is null and not oculto and apagada_em is null and criado>=mrg_comunidade_priv.corte_grupo())
 when 'sala' then (select coalesce(nullif(texto,''),'Anexo') from mrg_comunidade_priv.salas_msg_v1 where id=m and sala=g and apagada is null)
 when 'direto' then (select texto from mrg_comunidade_priv.direto_msg where id=m and conversa=g and apagada_em is null) end;
$$;
create function mrg_comunidade_priv.resposta_v1(c text,g uuid,m bigint)
returns bigint language plpgsql stable set search_path='' as $$
begin
 if m is not null and mrg_comunidade_priv.texto_local_v1(c,g,m) is null then raise exception 'Mensagem original indisponível';end if;
 return m;
end;$$;
create function mrg_comunidade_priv.extras_v1(c text,g uuid,m bigint,r bigint)
returns jsonb language sql stable set search_path='' as $$
 select jsonb_strip_nulls(jsonb_build_object('resposta',r,'trecho',case when r is not null then left(coalesce(mrg_comunidade_priv.texto_local_v1(c,g,r),'Mensagem indisponível'),120) end,
 'reacoes',(select jsonb_object_agg(emoji,n) from (select emoji,count(*) n from mrg_comunidade_priv.reacao_v1 where canal=c and mensagem=m group by emoji) x)));
$$;
revoke all on function mrg_comunidade_priv.texto_local_v1(text,uuid,bigint),mrg_comunidade_priv.resposta_v1(text,uuid,bigint),mrg_comunidade_priv.extras_v1(text,uuid,bigint,bigint) from public,anon,authenticated;
create function public.mrg_comunidade_acao_v1(p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c text:=p->>'canal'; g uuid:=(p->>'grupo')::uuid; m bigint:=(p->>'mensagem')::bigint; e text:=p->>'emoji'; txt text; dest uuid:=(p->>'destino')::uuid;
begin
 if u is null or not mrg_comunidade_priv.sessao_chat_autorizada(true) or not coalesce(case c
 when 'geral' then mrg_comunidade_priv.permitido(u)
 when 'sala' then mrg_comunidade_priv.salas_pode_v1(g,u,now())
 when 'direto' then mrg_comunidade_priv.par_aceito_v1(g,u) end,false)
 then raise exception 'Conversa indisponível' using errcode='42501';end if;
 txt:=mrg_comunidade_priv.texto_local_v1(c,g,m);
 if txt is null then raise exception 'Mensagem indisponível';end if;
 if p->>'acao'='reagir' then
  if not exists(select from mrg_comunidade_priv.reacao_v1 where canal=c and mensagem=m and autor=u and emoji=e) then
   insert into mrg_comunidade_priv.reacao_v1 values(c,m,u,e) on conflict(canal,mensagem,autor) do update set emoji=excluded.emoji;
  else delete from mrg_comunidade_priv.reacao_v1 where canal=c and mensagem=m and autor=u;end if;
  return mrg_comunidade_priv.extras_v1(c,g,m,null);
 end if;
 if p->>'acao'='encaminhar' then
  if not coalesce(case c
    when 'geral' then exists(select from mrg_comunidade_priv.msg where id=m and arquivo is null)
    when 'sala' then exists(select from mrg_comunidade_priv.salas_msg_v1 where id=m and autor=u and arquivo is null)
    when 'direto' then exists(select from mrg_comunidade_priv.direto_msg x where id=m and autor=u and not exists(select from mrg_comunidade_priv.direto_arquivos where mensagem=x.id)) end,false)
   then raise exception 'Só é possível encaminhar texto próprio ou do Livre.';end if;
  txt:='↪ Encaminhada'||chr(10)||txt;
  if p->>'para'='direto' and dest is not null then return public.mrg_comunidade_direto('enviar',jsonb_build_object('id',dest,'texto',txt,'atalho',true));end if;
  if p->>'para'='geral' then return public.mrg_comunidade_piloto('enviar',jsonb_build_object('canal','geral','texto',txt,'atalho',true));end if;
  if p->>'para'='sala' and dest is not null then return public.mrg_comunidade_conversa_v2('enviar',jsonb_build_object('tipo','sala','sala',dest,'texto',txt,'atalho',true));end if;
 end if;
 raise exception 'Ação indisponível';
end;$$;
revoke all on function public.mrg_comunidade_acao_v1(jsonb) from public,anon;
grant execute on function public.mrg_comunidade_acao_v1(jsonb) to authenticated;
CREATE OR REPLACE FUNCTION public.mrg_comunidade_direto(p_acao text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 u uuid:=auth.uid(); v uuid; c mrg_comunidade_priv.direto_conversa%rowtype;
 ativo boolean; q text; txt text; idc uuid; k text; tipo text; mime text; tam bigint; mid bigint;
begin
 if u is null or not coalesce(mrg_comunidade_priv.suporte_liberado(u),false) or not coalesce(mrg_comunidade_priv.permitido(u),false)
 then raise exception 'Conversas diretas indisponíveis para esta conta.'; end if;
 if not mrg_comunidade_priv.sessao_chat_autorizada(
    p->>'app_movel'='true' or p_acao in ('reservar','pedir','aceitar','recusar','encerrar','enviar','editar_minha','apagar_uma')
 ) then raise exception 'Comunidade ativa em outro celular. Entre novamente para trocar de aparelho.'; end if;
 ativo:=exists(select from mrg_comunidade_priv.direto_disponivel d where d.perfil=u and d.ativo);
 if p_acao='preferencia' then
   if p->>'ativo' not in ('true','false') or p->>'ativo' is null then raise exception 'Escolha uma opção.'; end if;
   insert into mrg_comunidade_priv.direto_disponivel(perfil,ativo) values(u,(p->>'ativo')::boolean)
   on conflict(perfil) do update set ativo=excluded.ativo;
   return jsonb_build_object('ativo',(p->>'ativo')::boolean);
 end if;
 if p_acao='listar' then
   return jsonb_build_object('ativo',ativo,'conversas',(select coalesce(jsonb_agg(to_jsonb(z) order by z.atualizado desc),'[]'::jsonb) from (
     select d.id,d.estado,d.solicitante=u as meu_pedido,d.atualizado,mrg_comunidade_priv.nome_direto(l.par) nome,
       case when d.estado='aceito' then f.foto_id end foto_id,
       case when d.estado='aceito' and f.foto_id is not null and not coalesce((p->'fotos_conhecidas') ? f.foto_id::text,false) then f.foto end foto,
       case when d.estado='aceito' then (select case when m.apagada_em is not null then 'Mensagem apagada' else left(m.texto,80) end from mrg_comunidade_priv.direto_msg m where m.conversa=d.id order by m.id desc limit 1) end previa
       from mrg_comunidade_priv.direto_conversa d cross join lateral (select case when d.menor=u then d.maior else d.menor end par) l
       left join mrg_comunidade_priv.fotos_perfil f on f.perfil=l.par
       where u in (d.menor,d.maior) and d.estado in ('pedido','aceito') and mrg_comunidade_priv.suporte_liberado(l.par) and mrg_comunidade_priv.permitido(l.par)
       order by d.atualizado desc limit 60) z));
 end if;
 if p_acao='buscar' then
   q:=lower(btrim(coalesce(p->>'nome','')));
   if not ativo or char_length(q) not between 2 and 48 or q like '%@%' then return '[]'::jsonb; end if;
   return (select coalesce(jsonb_agg(to_jsonb(z) order by z.nome),'[]') from (
     select d.perfil id,n.nome
     from mrg_comunidade_priv.direto_disponivel d cross join lateral (select mrg_comunidade_priv.nome_direto(d.perfil) nome) n
     where d.ativo and d.perfil<>u and strpos(lower(n.nome),q)>0
       and mrg_comunidade_priv.suporte_liberado(d.perfil) and mrg_comunidade_priv.permitido(d.perfil)
       and not exists(select 1 from mrg_comunidade_priv.direto_conversa t where t.menor=least(u,d.perfil) and t.maior=greatest(u,d.perfil))
     order by n.nome limit 15) z);
 end if;
 if p_acao='pedir' then
   if p->>'atalho' is distinct from 'true' then raise exception 'Abra pelo ícone da Comunidade no celular.'; end if;
   v:=(p->>'perfil')::uuid;
   if not ativo or v is null or v=u or not coalesce(mrg_comunidade_priv.suporte_liberado(v),false) or not coalesce(mrg_comunidade_priv.permitido(v),false) or
   not exists(select from mrg_comunidade_priv.direto_disponivel g where g.perfil=v and g.ativo) then raise exception 'Este associado não está disponível.'; end if;
   perform pg_advisory_xact_lock(76122111,hashtext(u::text));
   if (select count(*) from mrg_comunidade_priv.direto_conversa where solicitante=u and criado>now()-interval '24 hours')>=5 then raise exception 'Limite de 5 pedidos por dia.'; end if;
   insert into mrg_comunidade_priv.direto_conversa(menor,maior,solicitante,estado) values(least(u,v),greatest(u,v),u,'pedido')
   on conflict(menor,maior) do nothing;
   return jsonb_build_object('ok',true);
 end if;
 idc:=(p->>'id')::uuid;
 select d.* into c from mrg_comunidade_priv.direto_conversa d where d.id=idc and u in (d.menor,d.maior);
 if not found then raise exception 'Conversa não disponível.'; end if;
 v:=case when c.menor=u then c.maior else c.menor end;
 if not coalesce(mrg_comunidade_priv.suporte_liberado(v),false) or not coalesce(mrg_comunidade_priv.permitido(v),false) then raise exception 'Conversa não disponível.'; end if;
 if p_acao in ('aceitar','recusar','encerrar') then
   if p->>'atalho' is distinct from 'true' then raise exception 'Abra pelo ícone da Comunidade no celular.'; end if;
   update mrg_comunidade_priv.direto_conversa set estado=case p_acao when 'aceitar' then 'aceito' when 'recusar' then 'recusado' else 'encerrado' end,atualizado=now()
   where id=c.id and (case when p_acao='encerrar' then estado='aceito' or (estado='pedido' and solicitante=u) else estado='pedido' and solicitante<>u end);
   if not found then raise exception 'Esse pedido não está mais disponível.'; end if;
   return jsonb_build_object('ok',true);
 end if;
 if c.estado<>'aceito' then raise exception 'O outro associado precisa aceitar antes de conversar.'; end if;
 if p_acao='reservar' then
   tipo:=p->>'tipo';
   if tipo is null or tipo not in ('image','audio','video') or p->>'atalho' is distinct from 'true' then raise exception 'Anexo indisponível';end if;
   perform pg_advisory_xact_lock(76122111,hashtext(u::text));
   if (select count(*) from mrg_comunidade_priv.direto_arquivos where autor=u and criado>now()-interval '15 minutes')>=10 then raise exception 'Aguarde antes de anexar novamente.'; end if;
   k:='pv-v1/'||gen_random_uuid()::text;
   insert into mrg_comunidade_priv.direto_arquivos(chave,conversa,autor,tipo) values(k,c.id,u,tipo);
   return jsonb_build_object('chave',k);
 end if;
 if p_acao='perfil' then
   return (select jsonb_strip_nulls(jsonb_build_object('nome',mrg_comunidade_priv.nome_direto(v),
     'foto',f.foto,'foto_ampliada',case when p->>'com_foto_ampliada'='true' then f.foto_ampliada end,
     'nome_cadastro',case when mrg_comunidade_priv.adm() and mrg_comunidade_priv.nome_equipe(v) is null then nullif(pf.nome,'') end,
     'email_adm',case when mrg_comunidade_priv.adm() and mrg_comunidade_priv.nome_equipe(v) is null then pf.email end))
     from public.perfis pf left join mrg_comunidade_priv.fotos_perfil f on f.perfil=pf.id where pf.id=v);
 end if;
 if p_acao='ler' then
   return (select coalesce(jsonb_agg(to_jsonb(z) order by z.id),'[]') from (
     select m.id,m.texto,m.hora,m.autor=u minha,m.recibo,case when m.apagada_em is null then mrg_comunidade_priv.extras_v1('direto',c.id,m.id,m.resposta) end extras,case when m.apagada_em is null then ar.chave end arquivo,case when m.apagada_em is null then ar.tipo end tipo,m.editada_em is not null editada,m.apagada_em is not null apagada,
      coalesce((extract(epoch from coalesce(m.apagada_em,m.editada_em))*1000000)::bigint,0)::text revisao from mrg_comunidade_priv.direto_msg m left join mrg_comunidade_priv.direto_arquivos ar on ar.mensagem=m.id and ar.conversa=m.conversa
     where m.conversa=c.id and (p->>'antes' is null or m.id<(p->>'antes')::bigint) order by m.id desc limit 30) z);
 end if;
 if p_acao='confirmar' then
   if jsonb_typeof(p->'itens') is distinct from 'array' then raise exception 'Confirmações inválidas.'; end if;
   if jsonb_array_length(p->'itens')>30 then raise exception 'Confirme até 30 mensagens.'; end if;
   update mrg_comunidade_priv.direto_msg m set recibo=z.estado
   from (select i.id,max(i.estado)::smallint estado from jsonb_to_recordset(p->'itens') as i(id bigint,estado smallint) where i.estado in (2,3) group by i.id) z
   where m.id=z.id and m.conversa=c.id and m.autor=v and m.recibo<z.estado;
   return jsonb_build_object('ok',true);
 end if;
 if p_acao in ('editar_minha','apagar_uma') then
   if p->>'atalho' is distinct from 'true' then raise exception 'Abra pelo ícone da Comunidade no celular.'; end if;
   perform 1 from mrg_comunidade_priv.direto_conversa where id=c.id and estado='aceito' for share;
   if not found then raise exception 'Conversa encerrada.'; end if;
   txt:=btrim(coalesce(p->>'texto',''));
   if p_acao='editar_minha' and char_length(txt) not between 1 and 1200 then raise exception 'Mensagem vazia ou longa demais.'; end if;
   update mrg_comunidade_priv.direto_msg set texto=case when p_acao='apagar_uma' then 'Mensagem apagada' else txt end,
       editada_em=case when p_acao='editar_minha' then clock_timestamp() else editada_em end,
       apagada_em=case when p_acao='apagar_uma' then clock_timestamp() else apagada_em end
   where id=(p->>'mensagem')::bigint and conversa=c.id and autor=u and apagada_em is null;
   if not found then raise exception 'Mensagem não disponível para alteração.'; end if;
   return jsonb_build_object('ok',true);
 end if;
 if p_acao='enviar' then
   if p->>'atalho' is distinct from 'true' then raise exception 'Abra pelo ícone da Comunidade no celular.'; end if;
   txt:=btrim(coalesce(p->>'texto',''));
   k:=nullif(p->>'arquivo','');if k is not null and txt='' then txt:='Anexo';end if;
   if char_length(txt) not between 1 and 1200 then raise exception 'Mensagem vazia ou longa demais.'; end if;
   perform pg_advisory_xact_lock(76122111,hashtext(u::text));
   perform 1 from mrg_comunidade_priv.direto_conversa where id=c.id and estado='aceito' for update;
   if not found then raise exception 'Conversa encerrada.'; end if;
   if (select count(*) from mrg_comunidade_priv.direto_msg where autor=u and hora>now()-interval '1 minute')>=10 then raise exception 'Envie menos mensagens por minuto.'; end if;
   if k is not null then
     select a.tipo,split_part(lower(o.metadata->>'mimetype'),';',1),(o.metadata->>'size')::bigint into tipo,mime,tam
      from mrg_comunidade_priv.direto_arquivos a join storage.objects o on o.bucket_id='mrg-comunidade-piloto' and o.name=a.chave
      where a.chave=k and a.autor=u and a.conversa=c.id and a.mensagem is null and a.criado>now()-interval '15 minutes' for update of a;
     if not found or mime is null or split_part(mime,'/',1)<>tipo or tam is null or tam<1 or tam>(case tipo when 'audio' then 1048576 when 'image' then 2097152 else 12582912 end) then raise exception 'Anexo incompatível ou expirado';end if;
   end if;
   insert into mrg_comunidade_priv.direto_msg(conversa,autor,texto,resposta) values(c.id,u,txt,mrg_comunidade_priv.resposta_v1('direto',c.id,(p->>'resposta')::bigint)) returning id into mid;
   if k is not null then update mrg_comunidade_priv.direto_arquivos set mensagem=mid where chave=k;end if;
   update mrg_comunidade_priv.direto_conversa set atualizado=now() where id=c.id;
   return jsonb_build_object('ok',true);
 end if;
 raise exception 'Ação inválida.';
end; $function$
;
CREATE OR REPLACE FUNCTION public.mrg_comunidade_conversa_v2(p_acao text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); c text:=p->>'tipo'; d uuid; chefe boolean; agente boolean; texto text; k text; t text; ar mrg_comunidade_priv.salas_arquivos_v2%rowtype; mime text; tam bigint; mid bigint; limite bigint; antes bigint; ret jsonb;
begin
 if u is null or not mrg_comunidade_priv.sessao_chat_autorizada(p_acao in ('enviar','reservar','editar_minha') or (p_acao='apagar_uma' and not mrg_comunidade_priv.dono())) then
  raise exception 'Sessão móvel inválida' using errcode='42501'; end if;
 chefe:=mrg_comunidade_priv.salas_atd_chefe_v2(u);
 agente:=mrg_comunidade_priv.atendente_v1(u);
 if c='sala' then d:=nullif(p->>'sala','')::uuid;
 elsif c='atendimento' then d:=case when chefe or agente then nullif(p->>'associado','')::uuid else u end;
 else raise exception 'Canal desconhecido'; end if;
 if not mrg_comunidade_priv.salas_contexto_v2(c,d,u) then
  raise exception 'Você não tem mais acesso a este grupo ou atendimento' using errcode='42501'; end if;
 if p_acao='ler' then
  antes:=nullif(p->>'antes','')::bigint;
  with m as (
    select x.id,x.autor,x.texto,x.hora,x.arquivo,x.apagada,x.editada,x.resposta,null::text papel
      from mrg_comunidade_priv.salas_msg_v1 x where c='sala' and x.sala=d and (antes is null or x.id<antes)
    union all
    select x.id,x.autor,x.texto,x.hora,x.arquivo,null::timestamptz,null::timestamptz,null::bigint,x.papel
      from mrg_comunidade_priv.atendimento_mensagens_v1 x where c='atendimento' and x.associado=d and (antes is null or x.id<antes)
  ), top_rows as (select * from m order by id desc limit 40)
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',x.id,'minha',coalesce(x.autor=u,false),'texto',case when x.apagada is null then x.texto else '' end,
    'criado',x.hora,'arquivo',case when x.apagada is null then x.arquivo end,'tipo',f.tipo,'voz_ms',f.voz_ms,
    'apagada',x.apagada is not null,'editada',x.editada is not null,'revisao',coalesce(x.apagada,x.editada)::text,
    'nome_rev',n.alterado::text,'extras',case when c='sala' and x.apagada is null then mrg_comunidade_priv.extras_v1('sala',d,x.id,x.resposta) end,
    'nome',case x.papel when 'orientacao' then 'MRG Atendimento e Orientação' when 'admin' then 'MRG Suporte Técnico'
     else coalesce(mrg_comunidade_priv.nome_equipe(x.autor),nullif(n.apelido,''),nullif(split_part(btrim(coalesce(pf.nome,'')),' ',1),''),'Associado') end,
    'email_adm',case when chefe then au.email end,'selo_adm',false,
    'recibo',case when x.autor=u then coalesce((select max(rc.estado) from mrg_comunidade_priv.salas_recibos_v2 rc where rc.canal=c and rc.mensagem=x.id),1) else 0 end,
    'meu_recibo',coalesce((select rc.estado from mrg_comunidade_priv.salas_recibos_v2 rc where rc.canal=c and rc.mensagem=x.id and rc.leitor=u),0)
   ) order by x.id),'[]'::jsonb) into ret from top_rows x
   left join mrg_comunidade_priv.salas_arquivos_v2 f on f.chave=x.arquivo
   left join public.perfis pf on pf.id=x.autor left join auth.users au on au.id=x.autor
   left join mrg_comunidade_priv.nomes_chat n on n.perfil=x.autor;
   return ret;
 end if;
 if p_acao='confirmar' then
   if jsonb_typeof(p->'itens') is distinct from 'array' or jsonb_array_length(p->'itens')>60 then raise exception 'Confirmação inválida'; end if;
   insert into mrg_comunidade_priv.salas_recibos_v2(canal,mensagem,leitor,estado)
   select c,m.id,u,max(it.estado)::smallint from jsonb_to_recordset(p->'itens') it(id bigint,estado smallint)
   join (select x.id,x.autor from mrg_comunidade_priv.salas_msg_v1 x where c='sala' and sala=d and apagada is null
      union all select x.id,x.autor from mrg_comunidade_priv.atendimento_mensagens_v1 x where c='atendimento' and associado=d) m on m.id=it.id
   where m.autor is distinct from u and it.estado in (2,3) group by m.id
   on conflict(canal,mensagem,leitor) do update set estado=excluded.estado where salas_recibos_v2.estado<excluded.estado;
   return jsonb_build_object('ok',true);
 end if;
 if p_acao in ('editar_minha','apagar_uma') then
  if c<>'sala' then raise exception 'Histórico do atendimento é preservado'; end if;
  mid:=(p->>'id')::bigint;
  if p_acao='apagar_uma' then
    update mrg_comunidade_priv.salas_msg_v1 set texto='',apagada=now()
     where id=mid and sala=d and apagada is null and (autor=u or mrg_comunidade_priv.dono() or mrg_comunidade_priv.grupo_moderador_v1(d,u));
  else
    texto:=btrim(p->>'texto');
    if texto is null or char_length(texto) not between 1 and 2000 then raise exception 'Mensagem inválida'; end if;
    update mrg_comunidade_priv.salas_msg_v1 set texto=btrim(p->>'texto'),editada=now() where id=mid and sala=d and autor=u and apagada is null and salas_msg_v1.texto<>'';
  end if;
  if not found then raise exception 'Mensagem não disponível'; end if;
  return jsonb_build_object('ok',true);
 end if;
 if p_acao not in ('reservar','enviar') then raise exception 'Ação inválida'; end if;
 if c='atendimento' and not mrg_comunidade_priv.suporte_liberado(d) then raise exception 'Cadastro não está ativo'; end if;
 perform pg_advisory_xact_lock(428912700);
 if p_acao='reservar' then
  t:=p->>'tipo_midia';
  if t is null or t not in ('audio','image','video') then raise exception 'Tipo de mídia inválido'; end if;
  limite:=case t when 'audio' then 1048576 when 'image' then 2097152 else 12582912 end;
  if (select count(*) from mrg_comunidade_priv.salas_arquivos_v2 where autor=u and criado>now()-interval '24 hours')>=8 then raise exception 'Limite de 8 mídias por dia'; end if;
  delete from mrg_comunidade_priv.salas_arquivos_v2 f where not f.publicado and f.criado<now()-interval '30 minutes' and not exists(select 1 from storage.objects o where o.bucket_id='mrg-comunidade-piloto' and o.name=f.chave);
  if (select count(*) from mrg_comunidade_priv.salas_arquivos_v2)>=24 then raise exception 'Limite de armazenamento de mídia; o texto continua disponível'; end if;
  if coalesce((select sum(case tipo when 'audio' then 1048576 when 'image' then 2097152 else 12582912 end)::bigint from mrg_comunidade_priv.salas_arquivos_v2),0)+limite>157286400 then raise exception 'Limite de armazenamento de mídia; o texto continua disponível'; end if;
  k:='salas-v2/'||u::text||'/'||gen_random_uuid()::text;
  insert into mrg_comunidade_priv.salas_arquivos_v2(chave,canal,destino,autor,tipo) values(k,c,d,u,t);
  return jsonb_build_object('chave',k);
 end if;
 texto:=btrim(coalesce(p->>'texto','')); k:=nullif(p->>'arquivo','');
 if length(texto)>2000 or (texto='' and k is null) then raise exception 'Mensagem inválida'; end if;
 if ((select count(*) from mrg_comunidade_priv.salas_msg_v1 where autor=u and hora>=now()-interval '1 minute')+(select count(*) from mrg_comunidade_priv.atendimento_mensagens_v1 where autor=u and hora>=now()-interval '1 minute'))>=12 then raise exception 'Aguarde antes de enviar novas mensagens'; end if;
 if k is not null then
  select * into ar from mrg_comunidade_priv.salas_arquivos_v2 where chave=k and canal=c and destino=d and autor=u and not publicado and criado>now()-interval '30 minutes';
  if not found then raise exception 'Anexo inválido ou já utilizado'; end if;
  select o.metadata->>'mimetype',(o.metadata->>'size')::bigint into mime,tam from storage.objects o where o.bucket_id='mrg-comunidade-piloto' and o.name=k;
  if tam is null or tam<1 or tam>(case ar.tipo when 'audio' then 1048576 when 'image' then 2097152 else 12582912 end) or mime is null or mime not like ar.tipo||'/%' then raise exception 'Formato ou tamanho inválido'; end if;
  update mrg_comunidade_priv.salas_arquivos_v2 set publicado=true,voz_ms=case when ar.tipo='audio' and (p->>'voz_ms')~'^[0-9]{1,5}$' then case when (p->>'voz_ms')::int between 1 and 26000 then (p->>'voz_ms')::int end end where chave=k;
 end if;
 if c='sala' then insert into mrg_comunidade_priv.salas_msg_v1(sala,autor,texto,arquivo,resposta) values(d,u,texto,k,mrg_comunidade_priv.resposta_v1('sala',d,(p->>'resposta')::bigint)) returning id into mid;
 else
  insert into mrg_comunidade_priv.atendimento_mensagens_v1(associado,autor,papel,texto,arquivo) values(d,u,case when chefe then 'admin' when agente then 'orientacao' else 'associado' end,texto,k) returning id into mid;
  update mrg_comunidade_priv.atendimento_conversas_v1 set atualizado=now() where associado=d;
 end if;
 return jsonb_build_object('id',mid);
end;
$function$;

CREATE OR REPLACE FUNCTION public.mrg_comunidade_piloto(p_acao text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); a boolean:=mrg_comunidade_priv.adm(); d uuid; v uuid; n text; k text; v_tipo text; v_arq mrg_comunidade_priv.arquivos%rowtype; m_type text; v_email text; v_ampliada text; r jsonb; tamanho bigint;
begin
 if u is null then raise exception 'Entre no MRG para continuar.'; end if;
 if not mrg_comunidade_priv.suporte_liberado(u) then raise exception 'Sem acesso ao piloto da Comunidade.'; end if;
 if not mrg_comunidade_priv.sessao_chat_autorizada(
    p->>'app_movel'='true' or p_acao in ('enviar','reservar','editar_minha','salvar_foto_perfil','salvar_foto_grupo') or (p_acao='apagar_uma' and not (a and p->>'canal'='geral'))
 ) then raise exception 'Comunidade ativa em outro celular. Entre novamente para trocar de aparelho.'; end if;
 if p_acao='status' then return jsonb_build_object('adm',a,'dono',mrg_comunidade_priv.dono(),'grupo',mrg_comunidade_priv.permitido(u),'mod_livre',mrg_comunidade_priv.grupo_moderador_v1(null,u),'grupo_foto_id',case when mrg_comunidade_priv.permitido(u) then (select foto_id from mrg_comunidade_priv.estado_grupo where singleton) end,'apelido',coalesce(mrg_comunidade_priv.nome_equipe(u),(select apelido from mrg_comunidade_priv.nomes_chat where perfil=u),''),'dias',coalesce((select dias from mrg_comunidade_priv.preferencias where usuario=u),0)); end if;
 if p_acao='zerar_grupo' then
   if not a or not mrg_comunidade_priv.permitido(u) or p->>'canal' is distinct from 'geral' then
     raise exception 'Somente o ADM pode zerar o Grupo geral.';
   end if;
   if p->>'confirmacao' is distinct from 'ZERAR GRUPO' then
     raise exception 'Digite ZERAR GRUPO para confirmar.';
   end if;
   perform pg_catalog.pg_advisory_xact_lock(712265112);
   delete from mrg_comunidade_priv.push_fila f
   using mrg_comunidade_priv.msg m
   where f.fonte='chat' and f.mensagem=m.id and m.destino is null;
   delete from mrg_comunidade_priv.msg where destino is null;
   get diagnostics tamanho=row_count;
   update mrg_comunidade_priv.estado_grupo
   set geracao=geracao+1 where singleton returning to_jsonb(geracao) into r;
   return jsonb_build_object('apagadas',tamanho,'marca',r);
 end if;
 if p_acao in ('foto_grupo','salvar_foto_grupo','perfil_do_grupo') and not coalesce(mrg_comunidade_priv.permitido(u),false) then
   raise exception 'Grupo geral ainda não liberado para esta conta.';
 end if;
 if p_acao in ('foto_grupo','salvar_foto_grupo') then
   if p_acao='salvar_foto_grupo' then
     if not coalesce(a,false) then raise exception 'Somente o administrador pode trocar a foto do grupo.'; end if;
     if p->>'app_movel' is distinct from 'true' or p->>'atalho' is distinct from 'true' then
       raise exception 'Abra a Comunidade pelo ícone do celular.';
     end if;
     n:=p->>'foto';
     if n is null or (n<>'' and (char_length(n) not between 32 and 12288 or n !~ '^/9j/[a-zA-Z0-9+/]*={0,2}$' or char_length(n)%4<>0)) then
       raise exception 'Foto do grupo inválida.';
     end if;
     update mrg_comunidade_priv.estado_grupo set foto=nullif(n,''),foto_id=gen_random_uuid() where singleton;
   end if;
   return (select jsonb_build_object('foto',foto,'foto_id',foto_id) from mrg_comunidade_priv.estado_grupo where singleton);
 end if;
 if p_acao='perfil_do_grupo' then
   if coalesce(p->>'id','') !~ '^[0-9]{1,18}$' then raise exception 'Perfil indisponível.'; end if;
   select autor into v from mrg_comunidade_priv.msg
   where id=(p->>'id')::bigint and destino is null and not oculto and apagada_em is null
     and criado>=mrg_comunidade_priv.corte_grupo();
   if v is null or not coalesce(mrg_comunidade_priv.suporte_liberado(v),false)
           or not coalesce(mrg_comunidade_priv.permitido(v),false) then raise exception 'Perfil indisponível.'; end if;
   n:=mrg_comunidade_priv.nome_equipe(v);
   select jsonb_build_object(
     'nome',coalesce(n,nc.apelido,nullif(pf.nome,''),'Associado'),
     'foto',f.foto,
     'foto_ampliada',case when p->>'com_foto_ampliada'='true' then f.foto_ampliada end,
     'nome_cadastro',case when a and n is null then nullif(pf.nome,'') end,
     'email_adm',case when a and n is null then pf.email end,
     'suporte',n is not null and v<>u and not a,
     'proprio',v=u,
     'conversa',case when v<>u and not a and n is null and c.estado in ('aceito','pedido') then c.id end,
     'estado_conversa',case when v<>u and not a and n is null and c.estado in ('aceito','pedido') then c.estado end,
     'pedir_perfil',case when v<>u and not a and n is null and c.id is null
       and exists(select from mrg_comunidade_priv.direto_disponivel where perfil=u and ativo)
       and exists(select from mrg_comunidade_priv.direto_disponivel where perfil=v and ativo)
       then v end
   ) into r
   from public.perfis pf
   left join mrg_comunidade_priv.nomes_chat nc on nc.perfil=pf.id
   left join mrg_comunidade_priv.fotos_perfil f on f.perfil=pf.id
   left join mrg_comunidade_priv.direto_conversa c on c.menor=least(u,v) and c.maior=greatest(u,v)
   where pf.id=v;
   if r is null then raise exception 'Perfil indisponível.'; end if;
   return jsonb_strip_nulls(r);
 end if;
 if p_acao='foto_perfil' then
   return jsonb_build_object('foto',(select foto from mrg_comunidade_priv.fotos_perfil where perfil=u));
 end if;
 if p_acao='salvar_foto_perfil' then
   if p->>'app_movel' is distinct from 'true' or p->>'atalho' is distinct from 'true' then
     raise exception 'Abra a Comunidade pelo ícone do celular.';
   end if;
   v_email:=p->>'foto';
   if v_email='' then
     delete from mrg_comunidade_priv.fotos_perfil where perfil=u;
     return jsonb_build_object('foto',null);
   end if;
   if v_email is null or char_length(v_email) not between 32 and 12288
      or v_email !~ '^/9j/[a-zA-Z0-9+/]*={0,2}$' or char_length(v_email)%4<>0 then
      raise exception 'Foto de perfil inválida.';
   end if;
   v_ampliada:=nullif(p->>'foto_ampliada','');
   if v_ampliada is not null and (char_length(v_ampliada) not between 32 and 368640
      or left(v_ampliada,4)<>'/9j/' or v_ampliada ~ '[^a-zA-Z0-9+/=]'
      or rtrim(v_ampliada,'=') like '%=%' or char_length(v_ampliada)-char_length(rtrim(v_ampliada,'='))>2
      or char_length(v_ampliada)%4<>0) then
      raise exception 'Foto ampliada inválida.';
   end if;
   insert into mrg_comunidade_priv.fotos_perfil(perfil,foto,foto_ampliada) values(u,v_email,v_ampliada)
   on conflict(perfil) do update set foto=excluded.foto,foto_ampliada=excluded.foto_ampliada,foto_id=gen_random_uuid();
   return jsonb_build_object('foto',v_email);
 end if;
 if p_acao='nome_chat' then
   if mrg_comunidade_priv.nome_equipe(u) is not null then
     raise exception 'Esta conta usa o nome oficial da equipe MRG.';
   end if;
   n:=trim(regexp_replace(coalesce(p->>'nome',''),'[[:space:]]+',' ','g'));
   if n='' then delete from mrg_comunidade_priv.nomes_chat where perfil=u;
   else
     if length(n) not between 2 and 32 or n ~ '[^[:alpha:][:digit:]_. -]' or n !~ '[[:alpha:]]' or lower(n) ~ '(^|[ ._-])(adm|admin|administrador|suporte|oficial|equipe)([ ._-]|$)' then
       raise exception 'Use de 2 a 32 caracteres, sem e-mail ou nomes de cargo.';
     end if;
     insert into mrg_comunidade_priv.nomes_chat(perfil,apelido) values(u,n)
     on conflict(perfil) do update set apelido=excluded.apelido,alterado=now();
   end if;
   return jsonb_build_object('apelido',n);
 end if;
 if p_acao='equipe_adm' then
   if not mrg_comunidade_priv.dono() then raise exception 'Somente o titular pode alterar os administradores da Comunidade.'; end if;
   if p->>'confirmado' is distinct from 'true' or p->>'ativo' is null or p->>'ativo' not in ('true','false') then raise exception 'Confirme a alteração.'; end if;
   v_email:=lower(trim(coalesce(p->>'email','')));
   select id into v from auth.users where lower(email)=v_email and exists(select 1 from public.perfis where id=users.id) limit 1;
   if v is null then raise exception 'Cadastro MRG não localizado.'; end if;
   if exists(select 1 from mrg_comunidade_priv.administradores where perfil=v and titular) then raise exception 'O acesso do titular não pode ser alterado aqui.'; end if;
   if p->>'ativo'='true' and not mrg_comunidade_priv.suporte_liberado(v) then raise exception 'Esta conta está bloqueada ou inativa.'; end if;
   insert into mrg_comunidade_priv.administradores(perfil,ativo,titular) values(v,(p->>'ativo')::boolean,false)
     on conflict(perfil) do update set ativo=excluded.ativo where not administradores.titular;
   return jsonb_build_object('ok',true);
 end if;
 if p_acao='prazo_grupo' then
   if not mrg_comunidade_priv.permitido(u) then raise exception 'Grupo geral ainda não liberado para esta conta.'; end if;
   if p->>'dias' is null or p->>'dias' not in ('0','1','7','30') then raise exception 'Prazo inválido.'; end if;
   perform pg_advisory_xact_lock(712265112);
   insert into mrg_comunidade_priv.preferencias(usuario,dias,corte)
   values(u,(p->>'dias')::int,case when (p->>'dias')::int>0 then now()-make_interval(days=>(p->>'dias')::int) else '-infinity'::timestamptz end)
   on conflict(usuario) do update set dias=excluded.dias,corte=greatest(mrg_comunidade_priv.corte_grupo(),excluded.corte);
   return jsonb_build_object('ok',true,'dias',(p->>'dias')::int);
 end if;
 if p_acao='limpar_adm' then
   if not a then raise exception 'Somente o ADM'; end if;
   v:=nullif(p->>'pessoa','')::uuid;
   if v is null or p->>'confirmado' is distinct from 'true' then raise exception 'Confirme a conversa que deseja tirar da sua lista.'; end if;
   perform pg_advisory_xact_lock(712265112);
   insert into mrg_comunidade_priv.limpeza_adm(administrador,pessoa,ate_id)
   select u,v,coalesce(max(id),0) from mrg_comunidade_priv.msg where destino=v
   on conflict(administrador,pessoa) do update set ate_id=greatest(limpeza_adm.ate_id,excluded.ate_id);
   return jsonb_build_object('ok',true);
 end if;
 if p_acao='piloto' then
   if not a then raise exception 'Somente o ADM'; end if;
   v_email:=lower(trim(coalesce(p->>'email','')));
   select id into v from public.perfis where lower(perfis.email)=v_email limit 1;
   if v is null then raise exception 'Cadastro não localizado.'; end if;
   insert into mrg_comunidade_priv.piloto(perfil,ativo) values(v,(p->>'ativo')::boolean)
     on conflict(perfil) do update set ativo=excluded.ativo;
   return jsonb_build_object('ok',true);
 end if;
 if p_acao='localizar' then
   if not a then raise exception 'Somente o ADM'; end if;
   v_email:=lower(trim(coalesce(p->>'email','')));
   select jsonb_build_object('pessoa',id,'nome',coalesce(nullif(nome,''),'Associado')) into r
     from public.perfis where lower(perfis.email)=v_email and mrg_comunidade_priv.suporte_liberado(id) limit 1;
   if r is null then raise exception 'Associado não liberado no piloto.'; end if;
   return r;
 end if;
 if p_acao='caixa' then
   if not a then raise exception 'Somente o ADM'; end if;
   return (select coalesce(jsonb_agg(to_jsonb(t) order by t.ultima desc),'[]') from (
     select z.destino pessoa,coalesce(nc.apelido,nullif(pf.nome,''),'Associado') nome,pf.email as email_adm,z.id ultima,z.criado,
       case when exists(select from mrg_comunidade_priv.msg w where w.id=z.id and w.apagada_em is not null) then 'Mensagem apagada' when z.texto<>'' then left(z.texto,90) when arq.tipo='image' then 'Foto' when arq.tipo='audio' then 'Mensagem de voz' when arq.tipo='video' then 'Vídeo' else 'Conversa privada' end previa
     from (select distinct on (m.destino) m.destino,m.id,m.criado,m.texto,m.arquivo
       from mrg_comunidade_priv.msg m where m.destino is not null and not m.oculto and m.id>mrg_comunidade_priv.corte_adm(m.destino)
       order by m.destino,m.id desc) z
     join public.perfis pf on pf.id=z.destino left join mrg_comunidade_priv.nomes_chat nc on nc.perfil=z.destino left join mrg_comunidade_priv.arquivos arq on arq.chave=z.arquivo
     order by z.id desc limit 50) t);
 end if;
 if p_acao='ocultar' then
   if not a then raise exception 'Somente o ADM'; end if;
   update mrg_comunidade_priv.msg set oculto=true where id=(p->>'id')::bigint;
   return jsonb_build_object('ok',true);
 end if;
 if p->>'canal'='adm' then
   d:=case when a then nullif(p->>'pessoa','')::uuid else u end;
   if d is null then raise exception 'Escolha uma conversa do ADM.'; end if;
 elsif p->>'canal' is distinct from 'geral' then raise exception 'Canal inválido';
 elsif not mrg_comunidade_priv.permitido(u) then raise exception 'Grupo geral ainda não liberado para esta conta.';
 end if;
 if p_acao in ('editar_minha','apagar_uma') then
   if p->>'atalho' is distinct from 'true' and not (p_acao='apagar_uma' and a and d is null) then raise exception 'Abra pelo ícone da Comunidade no celular.'; end if;
   if p_acao='editar_minha' then
      n:=btrim(coalesce(p->>'texto',''));
      if length(n) not between 1 and 1200 then raise exception 'Mensagem vazia ou longa demais.'; end if;
      update mrg_comunidade_priv.msg set texto=n,editada_em=clock_timestamp()
      where id=(p->>'id')::bigint and destino is not distinct from d and autor=u and not oculto and apagada_em is null and texto<>'';
   else
      update mrg_comunidade_priv.msg set texto='',arquivo=null,apagada_em=clock_timestamp()
      where id=(p->>'id')::bigint and destino is not distinct from d and not oculto and apagada_em is null
       and (autor=u or ((a or mrg_comunidade_priv.grupo_moderador_v1(null,u)) and d is null));
   end if;
   if not found then raise exception 'Mensagem não disponível para alteração.'; end if;
   return jsonb_build_object('ok',true);
 end if;
 if p_acao='confirmar' then
   if jsonb_typeof(p->'itens') is distinct from 'array' then raise exception 'Confirmações inválidas.'; end if;
   if jsonb_array_length(p->'itens')>60 then raise exception 'Confirme até 60 mensagens por vez.'; end if;
   insert into mrg_comunidade_priv.recibos(mensagem,leitor,estado)
   select m.id,u,max(it.estado)::smallint
     from jsonb_to_recordset(p->'itens') as it(id bigint,estado smallint)
     join mrg_comunidade_priv.msg m on m.id=it.id
     where it.estado in (2,3) and m.autor<>u and not m.oculto and m.destino is not distinct from d
     and (case when d is null then m.criado>=mrg_comunidade_priv.corte_grupo()
          when a then m.id>mrg_comunidade_priv.corte_adm(d) and m.autor=d
          else m.autor<>d end)
     group by m.id order by m.id
   on conflict(mensagem,leitor) do update set estado=excluded.estado
     where recibos.estado<excluded.estado;
   return jsonb_build_object('ok',true);
 end if;
 if p_acao='ler' then
   return (with t as (
     select m.id,m.texto,m.criado,case when d is null and m.apagada_em is null then mrg_comunidade_priv.extras_v1('geral',null,m.id,m.resposta) end extras,m.autor=u as minha,m.arquivo,f.tipo,f.voz_ms,m.apagada_em is not null as apagada,m.editada_em is not null as editada,
       coalesce((extract(epoch from coalesce(m.apagada_em,m.editada_em))*1000000)::bigint,0)::text as revisao,
       case when m.autor=u then coalesce((select max(rc.estado) from mrg_comunidade_priv.recibos rc where rc.mensagem=m.id),1) else 0 end as recibo,
       case when m.autor<>u then coalesce((select rc.estado from mrg_comunidade_priv.recibos rc where rc.mensagem=m.id and rc.leitor=u),0) else 0 end as meu_recibo,
       coalesce((extract(epoch from nc.alterado)*1000000)::bigint,0)::text||case when marca.nome_equipe is null then '' else '-mrg' end as nome_rev,
       coalesce(marca.nome_equipe,nc.apelido,nullif(pf.nome,''),'Associado') as nome,
       case when a then pf.email else null end as email_adm,
       foto.foto_id,
       (exists(select 1 from mrg_comunidade_priv.administradores x where x.perfil=m.autor and x.ativo) and m.autor is distinct from m.destino) as selo_adm
     from mrg_comunidade_priv.msg m left join public.perfis pf on pf.id=m.autor left join mrg_comunidade_priv.arquivos f on f.chave=m.arquivo
       left join mrg_comunidade_priv.nomes_chat nc on nc.perfil=m.autor
       left join mrg_comunidade_priv.fotos_perfil foto on d is null and p->>'com_fotos'='true' and foto.perfil=m.autor and m.apagada_em is null
       cross join lateral (select mrg_comunidade_priv.nome_equipe(m.autor) as nome_equipe) marca
     where m.destino is not distinct from d and not m.oculto
       and (nullif(p->>'antes','') is null or m.id<(p->>'antes')::bigint)
       and (case when d is null then m.criado>=mrg_comunidade_priv.corte_grupo()
            when a then m.id>mrg_comunidade_priv.corte_adm(d) else true end)
     order by m.id desc limit 40
   ), payload as (
     select case when coalesce(string_agg(t.id::text||':'||t.recibo::text||':'||t.meu_recibo::text||':'||t.nome_rev||':'||t.revisao||coalesce(t.extras::text,'')||
                   case when d is null and p->>'com_fotos'='true' then ':'||coalesce(t.foto_id::text,'') else '' end,',' order by t.id),'')=coalesce(p->>'assinatura','@') and count(*)>0
                 then 'null'::jsonb else coalesce(jsonb_agg(to_jsonb(t)||jsonb_build_object('rev_extra',t.extras::text) order by t.id),'[]') end as leitura from t
   )
   select case when d is null and p->>'com_marca'='true' then
     jsonb_build_object('marca',(select geracao from mrg_comunidade_priv.estado_grupo where singleton),'grupo_foto_id',case when p->>'com_grupo_foto'='true' then (select foto_id from mrg_comunidade_priv.estado_grupo where singleton) end,'linhas',leitura) ||
     case when p->>'com_fotos'='true' and leitura<>'null'::jsonb then
       jsonb_build_object('fotos',coalesce((select jsonb_object_agg(foto_id::text,foto) from mrg_comunidade_priv.fotos_perfil f
          where f.foto_id in (select t.foto_id from t)),'{}'::jsonb))
     else '{}'::jsonb end
   else leitura end from payload);
 end if;
 if p_acao not in ('enviar','reservar') then raise exception 'Ação inválida'; end if;
 if p->>'atalho' is distinct from 'true' then raise exception 'Para enviar, abra a Comunidade pelo ícone do celular.'; end if;
 if d is not null and not mrg_comunidade_priv.suporte_liberado(d) then raise exception 'Este associado não pode usar o suporte.'; end if;
 perform pg_advisory_xact_lock(712265112);
 if p_acao='reservar' then
   v_tipo:=p->>'tipo';
   if v_tipo is null or v_tipo not in ('audio','video','image') then raise exception 'Tipo de arquivo inválido'; end if;
   if (select count(*) from mrg_comunidade_priv.arquivos)>=20 then raise exception 'Limite de mídia do piloto atingido. O texto continua disponível.'; end if;
   if (select count(*) from mrg_comunidade_priv.arquivos where autor=u and criado>now()-interval '24 hours')>=8 then raise exception 'Limite de 8 envios de mídia em 24 horas.'; end if;
   k:=u::text||'/'||gen_random_uuid()::text;
   insert into mrg_comunidade_priv.arquivos(chave,autor,destino,tipo) values(k,u,d,v_tipo);
   return jsonb_build_object('chave',k);
 end if;
 if (select count(*) from mrg_comunidade_priv.msg where autor=u and criado>now()-interval '1 minute')>=10 then raise exception 'Envie menos mensagens por minuto.'; end if;
 n:=btrim(coalesce(p->>'texto','')); k:=nullif(p->>'arquivo','');
 if length(n)>1200 or (n='' and k is null) then raise exception 'Mensagem vazia ou longa demais.'; end if;
 if k is not null then
   select * into v_arq from mrg_comunidade_priv.arquivos where chave=k and autor=u and destino is not distinct from d and not publicado and criado>now()-interval '30 minutes';
   if not found then raise exception 'Anexo inválido ou já utilizado.'; end if;
   select o.metadata->>'mimetype',(o.metadata->>'size')::bigint into m_type,tamanho from storage.objects o where o.bucket_id='mrg-comunidade-piloto' and o.name=k;
   if tamanho is null or tamanho < 1 or tamanho > (case when v_arq.tipo='audio' then 1048576 when v_arq.tipo='image' then 2097152 else 12582912 end) or m_type is null or m_type not like v_arq.tipo||'/%' then raise exception 'Formato ou tamanho do anexo não permitido.'; end if;
   update mrg_comunidade_priv.arquivos set publicado=true,voz_ms=
    case when v_arq.tipo='audio' and (p->>'voz_ms') ~ '^[0-9]{1,5}$' then
      case when (p->>'voz_ms')::int between 1 and 26000 then (p->>'voz_ms')::int end
    end
    where chave=k;
 end if;
 insert into mrg_comunidade_priv.msg(autor,destino,texto,arquivo,resposta) values(u,d,n,k,case when d is null then mrg_comunidade_priv.resposta_v1('geral',null,(p->>'resposta')::bigint) end);
 return jsonb_build_object('ok',true);
end; $function$;


