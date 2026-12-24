CREATE OR REPLACE FUNCTION public.mrg_comunidade_push(p_acao text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); sess uuid; pub text; endpoint_in text; chave_in text; codigo_in text;
begin
 if u is null or not coalesce(mrg_comunidade_priv.suporte_liberado(u),false) or
 not coalesce(mrg_comunidade_priv.sessao_chat_autorizada(true),false) then raise exception 'Entre na Comunidade pelo ícone do celular.'; end if;
 sess:=(auth.jwt()->>'session_id')::uuid;
 if p_acao='desativar' then
  delete from mrg_comunidade_priv.push_inscricoes where perfil=u and sessao=sess;
  return jsonb_build_object('ativo',false);
 end if;
 select c.public_key into pub from mrg_comunidade_priv.push_config c where c.ativo and (c.piloto is null or u=any(c.piloto));
 if pub is null then return jsonb_build_object('disponivel',false,'ativo',false,'naolidas',0); end if;
 if p_acao='modo' then
   if p->>'pausar' is null or p->>'pausar' not in ('true','false') then raise exception 'Escolha uma opção.'; end if;
   update mrg_comunidade_priv.push_inscricoes set pausada=(p->>'pausar')::boolean where perfil=u and sessao=sess;
   if p->>'pausar'='true' then
     update mrg_comunidade_priv.push_fila f set enviada_em=now(),lease=null
     where f.perfil=u and f.enviada_em is null;
   end if;
   return jsonb_build_object('ok',true);
 end if;
 if p_acao='estado' then
  return jsonb_build_object('disponivel',true,'publicKey',pub,
    'ativo',exists(select 1 from mrg_comunidade_priv.push_inscricoes i where i.perfil=u and i.sessao=sess),
    'pausada',coalesce((select i.pausada from mrg_comunidade_priv.push_inscricoes i where i.perfil=u and i.sessao=sess),false),
    'naolidas',mrg_comunidade_priv.push_contagem(u));
 end if;
 if p_acao in ('ativar','sincronizar_android') then
    endpoint_in:=p->>'endpoint';chave_in:=p->>'chave';codigo_in:=p->>'codigo';
    if endpoint_in is null or length(endpoint_in)>1800 or endpoint_in !~ '^https://(fcm[.]googleapis[.]com|([a-z0-9-]+[.])*push[.]apple[.]com|updates[.]push[.]services[.]mozilla[.]com)/[^[:space:]]+$'
       or chave_in is null or chave_in !~ '^[A-Za-z0-9_-]{87}$'
       or codigo_in is null or codigo_in !~ '^[A-Za-z0-9_-]{22}$' then
      raise exception 'Este navegador não forneceu uma inscrição compatível.';
    end if;
    if p_acao='sincronizar_android' then
      if endpoint_in !~ '^https://fcm[.]googleapis[.]com/' then raise exception 'Inscrição incompatível'; end if;
      update mrg_comunidade_priv.push_inscricoes i
        set endpoint=endpoint_in,chave=chave_in,codigo=codigo_in,ativada=now()
        where i.perfil=u and i.sessao=sess and i.endpoint like 'https://fcm.googleapis.com/%'
        and (i.endpoint,i.chave,i.codigo) is distinct from (endpoint_in,chave_in,codigo_in);
      return jsonb_build_object('atualizada',found,'ativo',exists(select 1 from mrg_comunidade_priv.push_inscricoes i where i.perfil=u and i.sessao=sess and i.endpoint=endpoint_in and i.chave=chave_in and i.codigo=codigo_in));
    end if;
    delete from mrg_comunidade_priv.push_inscricoes where perfil=u and sessao<>sess;
    insert into mrg_comunidade_priv.push_inscricoes(perfil,sessao,endpoint,chave,codigo,pausada)
    values(u,sess,endpoint_in,chave_in,codigo_in,false) on conflict(perfil) do update
      set endpoint=excluded.endpoint,chave=excluded.chave,codigo=excluded.codigo,pausada=false
      where push_inscricoes.sessao=excluded.sessao;
    return jsonb_build_object('disponivel',true,'ativo',true);
 end if;
 raise exception 'Ação não disponível.';
end $function$;