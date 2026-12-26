BEGIN;
SET LOCAL lock_timeout='3s';
ALTER TABLE mrg_comunidade_priv.recibos ADD COLUMN entregue_em timestamptz, ADD COLUMN visto_em timestamptz;
ALTER TABLE mrg_comunidade_priv.salas_recibos_v2 ADD COLUMN entregue_em timestamptz, ADD COLUMN visto_em timestamptz;
CREATE OR REPLACE FUNCTION public.mrg_comunidade_integrantes_v1(p_sala uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); equipe boolean; tipo_sala text; res jsonb;
begin
 if u is null or not mrg_comunidade_priv.suporte_liberado(u)
    or not mrg_comunidade_priv.sessao_chat_autorizada(false) then
   raise exception 'Sem acesso à Comunidade' using errcode='42501';
 end if;
 if p_sala is null then
   if not mrg_comunidade_priv.permitido(u) then
     raise exception 'Sem acesso ao Grupo geral' using errcode='42501';
   end if;
 else
   if not mrg_comunidade_priv.salas_pode_v1(p_sala,u,now()) then
     raise exception 'Você não tem mais acesso a este grupo' using errcode='42501';
   end if;
   select s.tipo into tipo_sala from mrg_comunidade_priv.salas_v1 s where s.id=p_sala;
 end if;
 equipe:=coalesce(mrg_comunidade_priv.dono() or mrg_comunidade_priv.grupo_moderador_v1(p_sala,u),false);
 with candidatos as (
   select a.perfil as id, true as admin from mrg_comunidade_priv.administradores a
    where a.ativo and (
       (p_sala is null and mrg_comunidade_priv.grupo_moderador_v1(null,a.perfil))
       or (p_sala is not null and mrg_comunidade_priv.sala_membro_auto_v2(p_sala,a.perfil,now()) and a.titular)
    )
   union
   select p.id,mrg_comunidade_priv.grupo_moderador_v1(p_sala,p.id) from public.perfis p
    where not coalesce(p.bloqueio_administrativo,false) and not coalesce(p.cadastro_inativo,false)
      and upper(coalesce(p.nivel_acesso,''))<>'BLOQUEADO'
      and (
        (p_sala is null and mrg_comunidade_priv.permitido(p.id))
        or (p_sala is not null and mrg_comunidade_priv.sala_membro_auto_v2(p_sala,p.id,now()))
      )
 ), unicos as (select c.id,bool_or(c.admin) admin from candidatos c group by c.id),
 pessoas as (
   select coalesce(mrg_comunidade_priv.nome_equipe(c.id),nullif(btrim(n.apelido),''),
      'Associado') as nome,
    (select fp.foto from mrg_comunidade_priv.fotos_perfil fp where fp.perfil=c.id) as foto,
    case when equipe then p.nome end as real_nome,c.admin, case when equipe then a.email else null end as login
   from unicos c
   join auth.users a on a.id=c.id
   left join public.perfis p on p.id=c.id
   left join mrg_comunidade_priv.nomes_chat n on n.perfil=c.id
 )
 select jsonb_build_object('total',count(*),'integrantes',coalesce(jsonb_agg(
    (jsonb_build_object('nome',nome,'foto',foto)
       || case when equipe then jsonb_build_object('login',login,'nome_real',real_nome,'administrador',admin) else '{}'::jsonb end)
       order by admin desc,lower(nome)), '[]'::jsonb))
 into res from pessoas;
 return res;
end;
$function$
;
CREATE OR REPLACE FUNCTION mrg_comunidade_priv.alerta_membros_v3(c text, s uuid)
 RETURNS TABLE(id uuid, nome text, login text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with candid as (
   select a.perfil from mrg_comunidade_priv.administradores a where a.ativo
    and (c='chat' and mrg_comunidade_priv.grupo_moderador_v1(null,a.perfil)
     or c='sala' and mrg_comunidade_priv.sala_membro_auto_v2(s,a.perfil,now()))
   union
   select f.id from public.perfis f where not coalesce(f.bloqueio_administrativo,false) and not coalesce(f.cadastro_inativo,false)
      and upper(coalesce(f.nivel_acesso,''))<>'BLOQUEADO'
      and (c='chat' and mrg_comunidade_priv.permitido(f.id)
       or c='sala' and mrg_comunidade_priv.sala_membro_auto_v2(s,f.id,now()))
 )
 select a.id,coalesce(mrg_comunidade_priv.nome_equipe(a.id),nullif(btrim(n.apelido),''),'Associado'),
  case when mrg_comunidade_priv.dono() then a.email end
 from candid cand join auth.users a on a.id=cand.perfil left join public.perfis f on f.id=a.id left join mrg_comunidade_priv.nomes_chat n on n.perfil=a.id
 where (c='chat' and mrg_comunidade_priv.permitido(auth.uid()) or c='sala' and mrg_comunidade_priv.salas_pode_v1(s,auth.uid(),now()));
$function$
;
CREATE OR REPLACE FUNCTION public.mrg_comunidade_piloto(p_acao text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); novo_id bigint; a boolean:=mrg_comunidade_priv.adm(); d uuid; v uuid; n text; k text; v_tipo text; v_arq mrg_comunidade_priv.arquivos%rowtype; m_type text; v_email text; v_ampliada text; r jsonb; tamanho bigint;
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
     'nome',coalesce(n,nc.apelido,'Associado'),
     'foto',f.foto,
     'foto_ampliada',case when p->>'com_foto_ampliada'='true' then f.foto_ampliada end,
     'nome_cadastro',case when (mrg_comunidade_priv.dono() or mrg_comunidade_priv.grupo_moderador_v1(null,u)) then nullif(pf.nome,'') end,
     'email_adm',case when (mrg_comunidade_priv.dono() or mrg_comunidade_priv.grupo_moderador_v1(null,u)) then pf.email end,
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
   insert into mrg_comunidade_priv.recibos(mensagem,leitor,estado,entregue_em,visto_em)
   select m.id,u,max(it.estado)::smallint,
     case when d is null and p->>'eventos'='1' then statement_timestamp() end,
     case when d is null and p->>'eventos'='1' and max(it.estado)=3 then statement_timestamp() end
     from jsonb_to_recordset(p->'itens') as it(id bigint,estado smallint)
     join mrg_comunidade_priv.msg m on m.id=it.id
     where it.estado in (2,3) and m.autor<>u and not m.oculto and m.destino is not distinct from d
     and (case when d is null then m.criado>=mrg_comunidade_priv.corte_grupo()
          when a then m.id>mrg_comunidade_priv.corte_adm(d) and m.autor=d
          else m.autor<>d end)
     group by m.id order by m.id
   on conflict(mensagem,leitor) do update set estado=excluded.estado, visto_em=coalesce(recibos.visto_em,excluded.visto_em)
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
       coalesce(marca.nome_equipe,nc.apelido,case when d is not null then nullif(pf.nome,'') end,'Associado') as nome,
       case when a and d is not null then pf.email else null end as email_adm,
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
 insert into mrg_comunidade_priv.msg(autor,destino,texto,arquivo,resposta) values(u,d,n,k,case when d is null then mrg_comunidade_priv.resposta_v1('geral',null,(p->>'resposta')::bigint) end) returning id into novo_id;
 return jsonb_build_object('ok',true,'id',novo_id);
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
     else coalesce(mrg_comunidade_priv.nome_equipe(x.autor),nullif(n.apelido,''),case when c='atendimento' then nullif(split_part(btrim(coalesce(pf.nome,'')),' ',1),'') end,'Associado') end,
    'email_adm',case when c='atendimento' and chefe then au.email end,'selo_adm',false,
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
   insert into mrg_comunidade_priv.salas_recibos_v2(canal,mensagem,leitor,estado,entregue_em,visto_em)
   select c,m.id,u,max(it.estado)::smallint,
     case when c='sala' and p->>'eventos'='1' then statement_timestamp() end,
     case when c='sala' and p->>'eventos'='1' and max(it.estado)=3 then statement_timestamp() end from jsonb_to_recordset(p->'itens') it(id bigint,estado smallint)
   join (select x.id,x.autor from mrg_comunidade_priv.salas_msg_v1 x where c='sala' and sala=d and apagada is null
      union all select x.id,x.autor from mrg_comunidade_priv.atendimento_mensagens_v1 x where c='atendimento' and associado=d) m on m.id=it.id
   where m.autor is distinct from u and it.estado in (2,3) group by m.id
   on conflict(canal,mensagem,leitor) do update set estado=excluded.estado, visto_em=coalesce(salas_recibos_v2.visto_em,excluded.visto_em) where salas_recibos_v2.estado<excluded.estado;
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
$function$
;
CREATE OR REPLACE FUNCTION public.mrg_comunidade_salas_v1(p_acao text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); g uuid; alvo uuid; mid bigint; n text; body text; ret jsonb; eh_dono boolean; tipo_sala text;
begin
 if u is null or not mrg_comunidade_priv.suporte_liberado(u) then
   raise exception 'Entre no MRG com um cadastro ativo' using errcode='42501';
 end if;
 if not mrg_comunidade_priv.sessao_chat_autorizada(p_acao in ('enviar','editar') or (p_acao='apagar' and not mrg_comunidade_priv.dono())) then
   raise exception 'Comunidade ativa em outro celular ou mensagem disponível só no atalho móvel' using errcode='42501';
 end if;
 eh_dono:=mrg_comunidade_priv.dono();
 if p_acao in ('equipe_grupos','nomear_grupos','retirar_grupos') then
   if not eh_dono or not exists(select from public.perfis f where f.id=u and not coalesce(f.cadastro_inativo,false) and not coalesce(f.bloqueio_administrativo,false) and upper(coalesce(f.nivel_acesso,''))<>'BLOQUEADO') then raise exception 'Somente o titular administra a equipe dos grupos' using errcode='42501';end if;
   if p_acao='nomear_grupos' then
     select a.id into alvo from auth.users a join public.perfis f on f.id=a.id
     where lower(a.email)=lower(btrim(p->>'email')) and a.deleted_at is null
       and not coalesce(f.cadastro_inativo,false) and not coalesce(f.bloqueio_administrativo,false) and upper(coalesce(f.nivel_acesso,''))<>'BLOQUEADO';
     if alvo is null then raise exception 'Cadastro ativo não encontrado';end if;
     insert into mrg_comunidade_priv.grupos_equipe_v1(perfil,papel) values(alvo,'grupo') on conflict(perfil) do nothing;
   elsif p_acao='retirar_grupos' then
     alvo:=(p->>'perfil')::uuid;
     if alvo is null or alvo=u or exists(select from mrg_comunidade_priv.administradores a where a.perfil=alvo and a.titular) then raise exception 'O titular permanece na equipe' using errcode='42501'; end if;
     delete from mrg_comunidade_priv.grupos_equipe_v1 where perfil=alvo;
   end if;
   return (select coalesce(jsonb_agg(jsonb_build_object('perfil',e.perfil,'nome',coalesce(nullif(btrim(f.nome),''),'Associado'),'email',a.email,'titular',e.perfil=u,'ativo',mrg_comunidade_priv.grupo_moderador_v1(null::uuid,e.perfil)) order by (e.perfil=u) desc,f.nome),'[]'::jsonb)
      from mrg_comunidade_priv.grupos_equipe_v1 e join auth.users a on a.id=e.perfil join public.perfis f on f.id=e.perfil);
 end if;
 if p_acao='listar' then
  return jsonb_build_object('administrar',eh_dono,'grupos',
    (select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'nome',s.nome,'tipo',s.tipo,'descricao',s.descricao,'moderador',mrg_comunidade_priv.grupo_moderador_v1(s.id,u)) order by case s.tipo when 'pro' then 2 when 'elite' then 3 else 4 end,s.criada),'[]'::jsonb)
     from mrg_comunidade_priv.salas_v1 s
     where mrg_comunidade_priv.salas_pode_v1(s.id,u,now())));
 end if;
 if p_acao='criar' then
  if not eh_dono then raise exception 'Somente o administrador cria grupos' using errcode='42501'; end if;
  n:=btrim(p->>'nome');
  if n is null or char_length(n) not between 2 and 60 or n ~ '[[:cntrl:]]' or lower(n) in ('grupo elite','grupo geral','grupo pro','grupo livre') then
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
 if p_acao='detalhes' then
   if not eh_dono or tipo_sala<>'convite' then raise exception 'Apenas o responsável pode editar grupos privados' using errcode='42501'; end if;
   n:=btrim(p->>'nome'); body:=btrim(coalesce(p->>'descricao',''));
   if n is null or char_length(n) not between 2 and 60 or n ~ '[[:cntrl:]]' or lower(n) in ('grupo elite','grupo geral','grupo pro','grupo livre') or char_length(body)>240 or body ~ '[[:cntrl:]]' then raise exception 'Confira o nome e a descrição'; end if;
   perform pg_advisory_xact_lock(1194937841,2);
   if exists(select from mrg_comunidade_priv.salas_v1 where id<>g and lower(nome)=lower(n)) then raise exception 'Já existe um grupo com esse nome'; end if;
   update mrg_comunidade_priv.salas_v1 set nome=n,descricao=body where id=g and tipo='convite';
   return jsonb_build_object('nome',n,'descricao',body);
 end if;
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
    coalesce(mrg_comunidade_priv.nome_equipe(m.autor),np.apelido,'Associado'))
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
    where sala=g and id=(p->>'id')::bigint and (autor=u or eh_dono or mrg_comunidade_priv.grupo_moderador_v1(g,u)) and apagada is null returning id into mid;
 else raise exception 'Ação inválida';
 end if;
 if mid is null then raise exception 'Mensagem indisponível'; end if;
 return jsonb_build_object('id',mid);
end;
$function$
;
CREATE OR REPLACE FUNCTION mrg_comunidade_priv.nome_direto(p uuid)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(
   mrg_comunidade_priv.nome_equipe(p),
   (select n.apelido from mrg_comunidade_priv.nomes_chat n where n.perfil=p),
   'Associado')
$function$
;
-- No retroactive timestamps. Both events may arrive in the same confirmation batch.
CREATE FUNCTION public.mrg_info_grupo_v1(p_id bigint,p_sala uuid,p_movel boolean)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $info$
declare u uuid:=auth.uid(); ok boolean; retorno jsonb;
begin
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
  select leitor,entregue_em,visto_em from mrg_comunidade_priv.recibos where p_sala is null and mensagem=p_id
  union all
  select leitor,entregue_em,visto_em from mrg_comunidade_priv.salas_recibos_v2 where p_sala is not null and canal='sala' and mensagem=p_id
 )
 select coalesce(jsonb_agg(jsonb_build_object(
  'nome',coalesce(mrg_comunidade_priv.nome_equipe(e.leitor),nullif(trim(n.apelido),''),'Associado'),
  'foto',f.foto,'entregue',e.entregue_em,'visto',e.visto_em)
  order by coalesce(e.visto_em,e.entregue_em) desc),'[]'::jsonb) into retorno
 from eventos e left join mrg_comunidade_priv.nomes_chat n on n.perfil=e.leitor
 left join mrg_comunidade_priv.fotos_perfil f on f.perfil=e.leitor
 where e.leitor<>u and (e.entregue_em is not null or e.visto_em is not null)
 and case when p_sala is null then mrg_comunidade_priv.permitido(e.leitor)
 else mrg_comunidade_priv.salas_pode_v1(p_sala,e.leitor,now()) end;
 return retorno;
end;
$info$;
REVOKE ALL ON FUNCTION public.mrg_info_grupo_v1(bigint,uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mrg_info_grupo_v1(bigint,uuid,boolean) TO authenticated;
CREATE OR REPLACE FUNCTION public.mrg_comunidade_acao_v1(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  if c in ('sala','geral') and (
    coalesce(p->>'para','') not in ('sala','geral') or
    (c='geral' and p->>'para'='geral') or
    (p->>'para'='sala' and (dest is null or g is not distinct from dest or not coalesce(mrg_comunidade_priv.salas_pode_v1(dest,u,now()),false))) or
    (c='sala' and (p->>'para'<>'sala' or not exists(select from mrg_comunidade_priv.salas_v1 where id=dest and tipo='convite')
      or exists(select from mrg_comunidade_priv.salas_membros_v1 sm where sm.sala=dest and not coalesce(mrg_comunidade_priv.salas_pode_v1(g,sm.perfil,now()),false))))
    ) then raise exception 'Destino indisponível para este conteúdo' using errcode='42501'; end if;
  if not coalesce(case c
    when 'geral' then exists(select from mrg_comunidade_priv.msg where id=m and arquivo is null)
    when 'sala' then exists(select from mrg_comunidade_priv.salas_msg_v1 where id=m and sala=g and autor=u and arquivo is null and resposta is null)
    when 'direto' then exists(select from mrg_comunidade_priv.direto_msg x where id=m and autor=u and not exists(select from mrg_comunidade_priv.direto_arquivos where mensagem=x.id)) end,false)
   then raise exception 'Só é possível encaminhar texto próprio ou do Livre.';end if;
  txt:='↪ Encaminhada'||chr(10)||txt;
  if p->>'para'='direto' and dest is not null then return public.mrg_comunidade_direto('enviar',jsonb_build_object('id',dest,'texto',txt,'atalho',true));end if;
  if p->>'para'='geral' then return public.mrg_comunidade_piloto('enviar',jsonb_build_object('canal','geral','texto',txt,'atalho',true));end if;
  if p->>'para'='sala' and dest is not null then return public.mrg_comunidade_conversa_v2('enviar',jsonb_build_object('tipo','sala','sala',dest,'texto',txt,'atalho',true));end if;
 end if;
 raise exception 'Ação indisponível';
end;$function$
;
CREATE OR REPLACE FUNCTION public.mrg_comunidade_alertas_v3(p_acao text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 if cardinality(alvos)>0 and not todos then
  perform pg_advisory_xact_lock(38172812,hashtext(chave||u::text));
  if exists(select from mrg_comunidade_priv.alerta_mencoes_v3 a where a.conversa=chave and a.autor=u
   and a.alvo=any(alvos) and a.criada>now()-interval '5 seconds') then raise exception 'Aguarde antes de repetir a menção'; end if;
 end if;
 if todos then
  select count(*) into n from mrg_comunidade_priv.alerta_membros_v3(c,s);
  if n>32 and not (mrg_comunidade_priv.dono() or c='chat' and mrg_comunidade_priv.adm()) then raise exception 'Apenas a administração menciona todos neste grupo'; end if;
  if position('@todos' in lower(texto))=0 then raise exception 'Escolha @todos antes de enviar'; end if;
  perform pg_advisory_xact_lock(38172811,hashtext(chave));
  if exists(select from mrg_comunidade_priv.alerta_mencoes_v3 a where a.conversa=chave and a.autor=u and a.todos and a.criada>now()-interval '1 minute') then raise exception 'Aguarde um minuto antes de mencionar todos novamente'; end if;
 end if;
 if c='chat' then
   res:=public.mrg_comunidade_piloto('enviar',p);
   mid:=(res->>'id')::bigint;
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
$function$
;
CREATE TABLE mrg_comunidade_priv.fixacao_grupo_v1(
 chave text PRIMARY KEY, mensagem bigint NOT NULL, autor uuid NOT NULL, termina timestamptz);
ALTER TABLE mrg_comunidade_priv.fixacao_grupo_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON mrg_comunidade_priv.fixacao_grupo_v1 FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.mrg_fixacao_grupo_v1(p_sala uuid,p_acao text,p_id bigint,p_dias int,p_movel boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $pin$
declare u uuid:=auth.uid(); c text:=case when p_sala is null then 'geral' else 'sala' end;
 k text:=coalesce(p_sala::text,'geral'); r mrg_comunidade_priv.fixacao_grupo_v1%rowtype;
 autoriza boolean; t text;
begin
 if u is null or not coalesce(mrg_comunidade_priv.suporte_liberado(u)
  and mrg_comunidade_priv.sessao_chat_autorizada(coalesce(p_movel,true))
  and case when p_sala is null then mrg_comunidade_priv.permitido(u)
  else mrg_comunidade_priv.salas_pode_v1(p_sala,u,now()) end,false) then
   raise exception 'Sem acesso' using errcode='42501';
 end if;
 autoriza:=coalesce(mrg_comunidade_priv.dono() or mrg_comunidade_priv.grupo_moderador_v1(p_sala,u),false);
 if p_acao is distinct from 'ler' then
   if not autoriza then raise exception 'Sem acesso' using errcode='42501';end if;
   if p_acao='fixar' and p_dias in (0,1,7,30) and p_id is not null
    and mrg_comunidade_priv.texto_local_v1(c,p_sala,p_id) is not null then
    insert into mrg_comunidade_priv.fixacao_grupo_v1 values(k,p_id,u,case when p_dias>0 then now()+p_dias*interval '24 hours' end)
    on conflict(chave) do update set mensagem=excluded.mensagem,autor=excluded.autor,termina=excluded.termina;
   elsif p_acao='desafixar' then
    delete from mrg_comunidade_priv.fixacao_grupo_v1 where chave=k and mensagem=p_id;
   else raise exception 'Fixação inválida';end if;
 end if;
 select * into r from mrg_comunidade_priv.fixacao_grupo_v1 where chave=k and (termina is null or termina>now());
 if found then t:=mrg_comunidade_priv.texto_local_v1(c,p_sala,r.mensagem);end if;
 return jsonb_build_object('gerir',autoriza,'id',case when t is not null then r.mensagem end,
 'resumo',left(t,85),'segundos',extract(epoch from r.termina-now()));
end;$pin$;
REVOKE ALL ON FUNCTION public.mrg_fixacao_grupo_v1(uuid,text,bigint,int,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mrg_fixacao_grupo_v1(uuid,text,bigint,int,boolean) TO authenticated;
CREATE TABLE mrg_comunidade_priv.festas_lidas_v1(
 perfil uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
 dia date NOT NULL, confirmado_em timestamptz NOT NULL DEFAULT now(),PRIMARY KEY(perfil,dia));
ALTER TABLE mrg_comunidade_priv.festas_lidas_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON mrg_comunidade_priv.festas_lidas_v1 FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.mrg_festa_v1(p_perfil uuid,p_dia date,p_ok boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $f$
declare u uuid:=auth.uid(); local_br timestamp:=now() at time zone 'America/Sao_Paulo';
begin
 if u is null or p_perfil is distinct from u or p_dia is distinct from local_br::date
  or (to_char(p_dia,'MM-DD')='12-31' and local_br::time < time '06:00')
  then raise exception 'Indisponível' using errcode='42501';end if;
 if p_ok then
  insert into mrg_comunidade_priv.festas_lidas_v1(perfil,dia) values(u,p_dia) on conflict do nothing;
 end if;
 return exists(select from mrg_comunidade_priv.festas_lidas_v1 f where f.perfil=u and f.dia=p_dia);
end;$f$;
REVOKE ALL ON FUNCTION public.mrg_festa_v1(uuid,date,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mrg_festa_v1(uuid,date,boolean) TO authenticated;
-- Piloto privado. A lista começa vazia. Não preencher com e-mail ou com nomes de cadastro.
CREATE TABLE mrg_comunidade_priv.live_perfis_v1(
 perfil uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
 chave uuid UNIQUE NOT NULL DEFAULT gen_random_uuid(),
 apresentar boolean NOT NULL DEFAULT false, mao uuid
);
CREATE TABLE mrg_comunidade_priv.live_agenda_v1(
 unica boolean PRIMARY KEY DEFAULT true CHECK(unica), codigo uuid UNIQUE NOT NULL DEFAULT gen_random_uuid(),
 criador uuid NOT NULL, titulo text NOT NULL CHECK(length(titulo) between 2 and 72),
 publico text NOT NULL CHECK(publico in ('livre','pro','elite')), inicio timestamptz NOT NULL,
 aberta timestamptz, fim timestamptz
);
ALTER TABLE mrg_comunidade_priv.live_perfis_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE mrg_comunidade_priv.live_agenda_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON mrg_comunidade_priv.live_perfis_v1,mrg_comunidade_priv.live_agenda_v1 FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION mrg_comunidade_priv.sala_membro_auto_v2(g uuid, u uuid, t timestamp with time zone)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(
 select from mrg_comunidade_priv.salas_v1 s join public.perfis f on f.id=u
 where s.id=g and not coalesce(f.bloqueio_administrativo,false)
 and not coalesce(f.cadastro_inativo,false) and upper(coalesce(f.nivel_acesso,''))<>'BLOQUEADO'
 and (exists(select from mrg_comunidade_priv.administradores a where a.perfil=u and a.ativo and a.titular)
 or mrg_comunidade_priv.grupo_moderador_v1(g,u)
 or case s.tipo
 when 'pro' then (mrg_comunidade_priv.pro_chat_v1(u) or mrg_comunidade_priv.salas_elegivel_elite_v1(u,t))
 when 'elite' then mrg_comunidade_priv.salas_elegivel_elite_v1(u,t)
 when 'convite' then exists(select from mrg_comunidade_priv.salas_membros_v1 m where m.sala=g and m.perfil=u)
 else false end));
$function$
;

CREATE FUNCTION mrg_comunidade_priv.live_acesso_v1(u uuid,alvo text)
RETURNS boolean LANGUAGE sql STABLE SET search_path='' AS $ac$
 SELECT coalesce(mrg_comunidade_priv.suporte_liberado(u) AND mrg_comunidade_priv.permitido(u)
 AND EXISTS(SELECT FROM public.perfis p WHERE p.id=u AND NOT coalesce(p.bloqueio_administrativo,false)
 AND NOT coalesce(p.cadastro_inativo,false) AND upper(coalesce(p.nivel_acesso,''))<>'BLOQUEADO')
 AND (alvo='livre' OR EXISTS(SELECT FROM mrg_comunidade_priv.salas_v1 s
 WHERE s.tipo=alvo AND alvo in ('pro','elite') AND mrg_comunidade_priv.salas_pode_v1(s.id,u,now()))),false);
$ac$;
REVOKE ALL ON FUNCTION mrg_comunidade_priv.live_acesso_v1(uuid,text) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.mrg_live_v1(acao text, dados jsonb DEFAULT '{}'::jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $live$
declare u uuid:=auth.uid(); r mrg_comunidade_priv.live_agenda_v1%rowtype;
 p mrg_comunidade_priv.live_perfis_v1%rowtype; host boolean; sala uuid; chat boolean;
 msg_live text; nick text; inicio_evento timestamptz; lista jsonb; rodando boolean; alvo text;
begin
 select * into p from mrg_comunidade_priv.live_perfis_v1 where perfil=u;
 if not found or not mrg_comunidade_priv.live_acesso_v1(u,'livre')
 or not coalesce(mrg_comunidade_priv.sessao_chat_autorizada(false),false)
 then raise exception 'Live indisponível' using errcode='42501'; end if;
 host:=coalesce(p.apresentar and (mrg_comunidade_priv.dono() or
 (mrg_comunidade_priv.atendente_v1(u) and mrg_comunidade_priv.grupo_moderador_v1(null,u))),false);
 if acao is null then raise exception 'Ação inválida';end if;
 if acao in ('agendar','iniciar','encerrar') then
  if not host then raise exception 'Sem acesso' using errcode='42501';end if;
  perform pg_advisory_xact_lock(56378201);
 end if;
 select * into r from mrg_comunidade_priv.live_agenda_v1 where unica for share;
 if acao='agendar' then
  if r.codigo is not null and r.fim is null and coalesce(r.aberta,r.inicio)>now()-interval '60 minutes'
  then raise exception 'Existe uma live ativa ou marcada';end if;
  inicio_evento:=(dados->>'inicio')::timestamptz;alvo:=dados->>'publico';
  if inicio_evento not between now()-interval '1 minute' and now()+interval '90 days'
   or not mrg_comunidade_priv.live_acesso_v1(u,alvo) then raise exception 'Agenda inválida'; end if;
  insert into mrg_comunidade_priv.live_agenda_v1(criador,titulo,publico,inicio)
  values(u,btrim(dados->>'titulo'),alvo,inicio_evento)
  on conflict(unica) do update set codigo=excluded.codigo,criador=u,titulo=excluded.titulo,publico=alvo,inicio=inicio_evento,aberta=null,fim=null returning * into r;
 elsif acao is distinct from 'ler' and (r.codigo is null or r.codigo::text is distinct from dados->>'codigo') then
  raise exception 'Agenda desatualizada' using errcode='42501';
 end if;
 if r.codigo is null or r.fim is not null or coalesce(r.aberta,r.inicio)<=now()-interval '60 minutes'
 or not mrg_comunidade_priv.live_acesso_v1(u,r.publico) then
  if acao='ler' then return jsonb_build_object('gestor',host);end if;
  raise exception 'Sem acesso' using errcode='42501';
 end if;
 if acao='iniciar' then
  if r.inicio>now()+interval '5 minutes' or (r.aberta is not null and r.criador<>u) then raise exception 'Início indisponível';end if;
  update mrg_comunidade_priv.live_agenda_v1 set aberta=coalesce(aberta,now()),criador=u where unica returning * into r;
 elsif acao='encerrar' then
  update mrg_comunidade_priv.live_agenda_v1 set fim=now() where unica;
  return jsonb_build_object('gestor',host);
 elsif acao='mao' and r.aberta is not null and u<>r.criador then
  update mrg_comunidade_priv.live_perfis_v1 set mao=case when dados->>'pedir'='true' then r.codigo end where perfil=u;
 elsif acao='atender' and host and u=r.criador and r.aberta is not null then
  update mrg_comunidade_priv.live_perfis_v1 set mao=null where chave::text=dados->>'alvo' and mao=r.codigo;
 elsif acao not in ('agendar','ler','comentar') then raise exception 'Ação indisponível'; end if;
 if r.publico<>'livre' then select id into sala from mrg_comunidade_priv.salas_v1 where tipo=r.publico; end if;
 chat:=r.publico='livre' or (sala is not null and mrg_comunidade_priv.salas_pode_v1(sala,u,now()));
 if acao='comentar' then
  if not coalesce(chat,false) or r.aberta is null then raise exception 'Sem acesso' using errcode='42501';end if;
  msg_live:=btrim(coalesce(dados->>'texto',''));
  if length(msg_live) not between 1 and 600 then raise exception 'Comentário inválido';end if;
  if r.publico='livre' then
   perform pg_advisory_xact_lock(712265112);
   if (select count(*) from mrg_comunidade_priv.msg where autor=u and criado>now()-interval '1 minute')>=10 then raise exception 'Aguarde antes de comentar';end if;
   insert into mrg_comunidade_priv.msg(autor,destino,texto) values(u,null,msg_live);
  else
   perform pg_advisory_xact_lock(428912700);
   if ((select count(*) from mrg_comunidade_priv.salas_msg_v1 where autor=u and hora>=now()-interval '1 minute')+
    (select count(*) from mrg_comunidade_priv.atendimento_mensagens_v1 where autor=u and hora>=now()-interval '1 minute'))>=12 then raise exception 'Aguarde antes de comentar';end if;
   insert into mrg_comunidade_priv.salas_msg_v1(sala,autor,texto) values(sala,u,msg_live);
  end if;
  return jsonb_build_object('ok',true);
 end if;
 select coalesce(mrg_comunidade_priv.nome_equipe(u),nullif(btrim(n.apelido),''),'Associado') into nick
 from (values(u)) a(id) left join mrg_comunidade_priv.nomes_chat n on n.perfil=a.id;
 rodando:=r.aberta is not null;
 if host and u=r.criador and rodando then
  select coalesce(jsonb_agg(jsonb_build_object('id',q.chave,'mao',coalesce(q.mao=r.codigo,false))),'[]'::jsonb) into lista
  from mrg_comunidade_priv.live_perfis_v1 q where mrg_comunidade_priv.live_acesso_v1(q.perfil,r.publico);
 end if;
 return jsonb_build_object('gestor',host,'apresentador',host and u=r.criador,'id',p.chave,'nome',nick,
 'codigo',r.codigo,'inicio',r.inicio,'agora',now(),'aberta',rodando,'fim',r.aberta+interval '60 minutes',
 'titulo',r.titulo,'publico',r.publico,'sala',sala,'chat',chat,'autorizados',lista);
end;$live$;
REVOKE ALL ON FUNCTION public.mrg_live_v1(text,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mrg_live_v1(text,jsonb) TO authenticated;

COMMIT;
