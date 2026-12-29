CREATE OR REPLACE FUNCTION public.mrg_comunidade_entrega_push_r27(p_perfil uuid,p_sessao uuid,p_ids bigint[])
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE q record; t timestamptz:=statement_timestamp();
BEGIN
 IF p_perfil IS NULL OR p_sessao IS NULL OR coalesce(cardinality(p_ids),0) NOT BETWEEN 1 AND 99 THEN RETURN; END IF;
 IF NOT EXISTS (SELECT FROM mrg_comunidade_priv.push_inscricoes i JOIN mrg_comunidade_priv.sessoes_mobile s ON s.perfil=i.perfil AND s.sessao=i.sessao AND s.ativa
 JOIN auth.sessions a ON a.id=s.sessao AND a.user_id=s.perfil WHERE i.perfil=p_perfil AND i.sessao=p_sessao AND NOT i.pausada) THEN RETURN; END IF;
 FOR q IN SELECT f.fonte,f.mensagem FROM mrg_comunidade_priv.push_fila f
 WHERE f.id=ANY(p_ids) AND f.perfil=p_perfil AND f.criada>now()-interval '30 days'
 AND mrg_comunidade_priv.push_elegivel(p_perfil,f.fonte,f.mensagem)
 ORDER BY f.fonte,f.mensagem
 LOOP
  IF q.fonte='chat' THEN
   -- Capture only delivery; never convert an existing read into a delivery timestamp.
   INSERT INTO mrg_comunidade_priv.recibos(mensagem,leitor,estado,entregue_em)
   VALUES(q.mensagem,p_perfil,2,t)
   ON CONFLICT(mensagem,leitor) DO UPDATE SET estado=2,entregue_em=coalesce(recibos.entregue_em,excluded.entregue_em)
   WHERE recibos.estado<2;
  ELSIF q.fonte IN ('sala','atendimento') THEN
   INSERT INTO mrg_comunidade_priv.salas_recibos_v2(canal,mensagem,leitor,estado,entregue_em)
   VALUES(q.fonte,q.mensagem,p_perfil,2,t)
   ON CONFLICT(canal,mensagem,leitor) DO UPDATE SET estado=2,entregue_em=coalesce(salas_recibos_v2.entregue_em,excluded.entregue_em)
   WHERE salas_recibos_v2.estado<2;
  ELSIF q.fonte='direto' THEN
   UPDATE mrg_comunidade_priv.direto_msg m SET recibo=2 WHERE m.id=q.mensagem AND m.autor<>p_perfil AND m.recibo<2 AND m.apagada_em IS NULL;
  END IF;
 END LOOP;
END $$;
REVOKE ALL ON FUNCTION public.mrg_comunidade_entrega_push_r27(uuid,uuid,bigint[]) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.mrg_comunidade_entrega_push_r27(uuid,uuid,bigint[]) TO service_role;

CREATE OR REPLACE FUNCTION public.mrg_comunidade_push_worker(p_acao text, p_segredo text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare pub text; pv text; leased jsonb;
begin

 if p_acao='finalizar' then
   if p->>'status'='remover' then
     delete from mrg_comunidade_priv.push_inscricoes i using mrg_comunidade_priv.push_fila q
     where q.perfil=i.perfil and q.id::text=p->>'id' and q.lease::text=p->>'lease' and i.endpoint=p->>'endpoint';
   elsif p->>'status'='sucesso' then
     update mrg_comunidade_priv.push_fila q set enviada_em=now(),lease=null where q.id::text=p->>'id' and q.lease::text=p->>'lease';
   else
     update mrg_comunidade_priv.push_fila q set tentar_em=now()+interval '15 seconds'*q.tentativas,lease=null where q.id::text=p->>'id' and q.lease::text=p->>'lease';
   end if;
   return '{}'::jsonb;
 end if;
 if p_acao<>'obter' then raise exception 'Ação não disponível'; end if;
 if p_segredo is null or p_segredo !~ '^[a-f0-9]{64}$' then raise exception 'Não autorizado'; end if;
 delete from mrg_comunidade_priv.push_acessos_temporarios
 where chave=p_segredo and expira>now();
 if not found then raise exception 'Não autorizado'; end if;
 select c.public_key into pub from mrg_comunidade_priv.push_config c where c.ativo;
 if pub is null then return '{}'::jsonb; end if;
 select decrypted_secret into pv from vault.decrypted_secrets where name='mrg_community_push_vapid_private' limit 1;
 if pv is null then return '{}'::jsonb; end if;
 with candidatos as(
  select q.id from mrg_comunidade_priv.push_fila q join mrg_comunidade_priv.push_inscricoes i on i.perfil=q.perfil
  join mrg_comunidade_priv.sessoes_mobile s on s.perfil=i.perfil and s.sessao=i.sessao and s.ativa
  join auth.sessions a on a.id=s.sessao and a.user_id=s.perfil
  where not i.pausada and q.enviada_em is null and q.tentar_em<=now() and q.tentativas<4 and q.criada>now()-interval '10 minutes'
    and mrg_comunidade_priv.push_elegivel(q.perfil,q.fonte,q.mensagem)
    and mrg_comunidade_priv.push_naolida(q.perfil,q.fonte,q.mensagem)
  order by q.id limit 16 for update of q skip locked
 ), leasing as(
  update mrg_comunidade_priv.push_fila q set tentativas=q.tentativas+1,tentar_em=now()+interval '1 minute',lease=gen_random_uuid()
  from candidatos c where q.id=c.id returning q.id,q.perfil,q.lease
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',l.id::text,'lease',l.lease,'endpoint',i.endpoint,'chave',i.chave,'codigo',i.codigo,
 'contagem',cardinality(pend.ids),'recibo_perfil',l.perfil,'recibo_sessao',i.sessao,'recibo_ids',pend.ids)),'[]'::jsonb) into leased
 from leasing l join mrg_comunidade_priv.push_inscricoes i on i.perfil=l.perfil
 cross join lateral (
   select coalesce(array_agg(z.id::text order by z.id desc),'{}'::text[]) ids from (
     select q.id from mrg_comunidade_priv.push_fila q
     where q.perfil=l.perfil and q.criada>now()-interval '30 days'
       and mrg_comunidade_priv.push_elegivel(q.perfil,q.fonte,q.mensagem)
       and mrg_comunidade_priv.push_naolida(q.perfil,q.fonte,q.mensagem)
     order by q.id desc limit 99
   ) z
 ) pend;
 return jsonb_build_object('publicKey',pub,'privateKey',pv,'lotes',leased);
end $function$;
CREATE OR REPLACE FUNCTION public.mrg_info_grupo_v1(p_id bigint, p_sala uuid, p_movel boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); ok boolean; retorno jsonb;
begin
 perform mrg_comunidade_priv.guarda_v5(p_sala,false);
 if u is null or not coalesce(mrg_comunidade_priv.suporte_liberado(u)
    and mrg_comunidade_priv.sessao_chat_autorizada(coalesce(p_movel,true)),false) then
    raise exception 'Indisponível' using errcode='42501';
 end if;
 if p_sala is null then
  select mrg_comunidade_priv.permitido(u) and exists(
    select from mrg_comunidade_priv.msg m where m.id=p_id and m.autor=u and m.destino is null
    and not m.oculto and m.apagada_em is null and m.criado>=mrg_comunidade_priv.corte_grupo()) into ok;
 else
  select mrg_comunidade_priv.salas_pode_v1(p_sala,u,now()) and exists(
    select from mrg_comunidade_priv.salas_msg_v1 x where x.sala=p_sala and x.id=p_id and x.autor=u and x.apagada is null) into ok;
 end if;
 if ok is not true then raise exception 'Indisponível' using errcode='42501';end if;
 with eventos as (
  select leitor,estado,entregue_em,visto_em from mrg_comunidade_priv.recibos where p_sala is null and mensagem=p_id
  union all
  select leitor,estado,entregue_em,visto_em from mrg_comunidade_priv.salas_recibos_v2 where p_sala is not null and canal='sala' and mensagem=p_id
 ), alvos as (
  select unnest(z.alvos) as leitor from mrg_comunidade_priv.entrega_v4 z
  where z.c=case when p_sala is null then 'chat' else 'sala' end and z.mid=p_id
  union
  select leitor from eventos
  where not exists(select from mrg_comunidade_priv.entrega_v4 z where z.c=case when p_sala is null then 'chat' else 'sala' end and z.mid=p_id)
 )
 select coalesce(jsonb_agg(jsonb_build_object(
  'nome',coalesce(mrg_comunidade_priv.nome_equipe_exibicao(a.leitor),nullif(trim(n.apelido),''),'Associado'),
  'foto',f.foto,'estado',coalesce(e.estado,1),'entregue',e.entregue_em,'visto',e.visto_em)
  order by coalesce(e.estado,1) desc,coalesce(e.visto_em,e.entregue_em) desc nulls last),'[]'::jsonb) into retorno
 from alvos a left join eventos e on e.leitor=a.leitor
 left join mrg_comunidade_priv.nomes_chat n on n.perfil=a.leitor
 left join mrg_comunidade_priv.fotos_perfil f on f.perfil=a.leitor
 where a.leitor<>u
 and case when p_sala is null then mrg_comunidade_priv.permitido(a.leitor)
 else mrg_comunidade_priv.salas_pode_v1(p_sala,a.leitor,now()) end;
 return retorno;
end;
$function$;
CREATE OR REPLACE FUNCTION public.mrg_info_pv_v4(p_id bigint, p_conversa uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'mrg_comunidade_priv', 'pg_catalog'
AS $function$
 select coalesce(jsonb_agg(jsonb_build_object('nome',coalesce(nome_equipe_exibicao(par.outro),nullif(trim(n.apelido),''),'Associado'),'estado',m.recibo,'entregue',e.entrega,'visto',e.leitura)),'[]'::jsonb)
 from direto_msg m join direto_conversa d on d.id=m.conversa
 left join pv_evento_v4 e on e.mid=m.id
 cross join lateral (select case when d.menor=auth.uid() then d.maior else d.menor end as outro) par
 left join nomes_chat n on n.perfil=par.outro
 where d.id=p_conversa and d.estado='aceito' and auth.uid() in (d.menor,d.maior) and m.autor=auth.uid()
 and m.id=p_id and m.apagada_em is null
 and sessao_chat_autorizada(true) and permitido(auth.uid()) and permitido(par.outro)
 and suporte_liberado(auth.uid()) and suporte_liberado(par.outro)
$function$;