CREATE OR REPLACE FUNCTION public.mrg_comunidade_direto(p_acao text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 u uuid:=auth.uid(); v uuid; c mrg_comunidade_priv.direto_conversa%rowtype;
 ativo boolean; q text; txt text; idc uuid;
begin
 if u is null or not coalesce(mrg_comunidade_priv.suporte_liberado(u),false) or not coalesce(mrg_comunidade_priv.permitido(u),false)
 then raise exception 'Conversas diretas indisponíveis para esta conta.'; end if;
 if not mrg_comunidade_priv.sessao_chat_autorizada(
    p->>'app_movel'='true' or p_acao in ('pedir','aceitar','recusar','encerrar','enviar','editar_minha','apagar_uma')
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
 if p_acao='perfil' then
   return (select jsonb_strip_nulls(jsonb_build_object('nome',mrg_comunidade_priv.nome_direto(v),
     'foto',f.foto,'foto_ampliada',case when p->>'com_foto_ampliada'='true' then f.foto_ampliada end,
     'nome_cadastro',case when mrg_comunidade_priv.adm() and mrg_comunidade_priv.nome_equipe(v) is null then nullif(pf.nome,'') end,
     'email_adm',case when mrg_comunidade_priv.adm() and mrg_comunidade_priv.nome_equipe(v) is null then pf.email end))
     from public.perfis pf left join mrg_comunidade_priv.fotos_perfil f on f.perfil=pf.id where pf.id=v);
 end if;
 if p_acao='ler' then
   return (select coalesce(jsonb_agg(to_jsonb(z) order by z.id),'[]') from (
     select m.id,m.texto,m.hora,m.autor=u minha,m.recibo,m.editada_em is not null editada,m.apagada_em is not null apagada,
      coalesce((extract(epoch from coalesce(m.apagada_em,m.editada_em))*1000000)::bigint,0)::text revisao from mrg_comunidade_priv.direto_msg m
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
   if char_length(txt) not between 1 and 1200 then raise exception 'Mensagem vazia ou longa demais.'; end if;
   perform pg_advisory_xact_lock(76122111,hashtext(u::text));
   perform 1 from mrg_comunidade_priv.direto_conversa where id=c.id and estado='aceito' for update;
   if not found then raise exception 'Conversa encerrada.'; end if;
   if (select count(*) from mrg_comunidade_priv.direto_msg where autor=u and hora>now()-interval '1 minute')>=10 then raise exception 'Envie menos mensagens por minuto.'; end if;
   insert into mrg_comunidade_priv.direto_msg(conversa,autor,texto) values(c.id,u,txt);
   update mrg_comunidade_priv.direto_conversa set atualizado=now() where id=c.id;
   return jsonb_build_object('ok',true);
 end if;
 raise exception 'Ação inválida.';
end; $function$
;
