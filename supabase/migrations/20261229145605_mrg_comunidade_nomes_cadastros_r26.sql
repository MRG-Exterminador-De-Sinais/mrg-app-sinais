CREATE OR REPLACE FUNCTION mrg_comunidade_priv.nome_equipe_exibicao(p uuid)
RETURNS text LANGUAGE sql STABLE SET search_path TO '' AS $func$
 SELECT CASE WHEN r.rotulo IS NULL THEN NULL WHEN nullif(btrim(n.apelido),'') IS NULL THEN r.rotulo ELSE n.apelido||' · '||r.rotulo END
 FROM (SELECT mrg_comunidade_priv.nome_equipe(p) AS rotulo) r
 LEFT JOIN mrg_comunidade_priv.nomes_chat n ON n.perfil=p
$func$;
REVOKE ALL ON FUNCTION mrg_comunidade_priv.nome_equipe_exibicao(uuid) FROM PUBLIC,anon,authenticated;

DO $patch$
DECLARE r record; f text; a text; b text;
BEGIN
 FOR r IN SELECT value AS d FROM jsonb_array_elements($json$[["public.mrg_comunidade_piloto(text,jsonb)","'apelido',coalesce(mrg_comunidade_priv.nome_equipe(u),(select apelido from mrg_comunidade_priv.nomes_chat where perfil=u),''),","'apelido',coalesce((select apelido from mrg_comunidade_priv.nomes_chat where perfil=u),''),'rotulo_equipe',mrg_comunidade_priv.nome_equipe(u),"],["public.mrg_comunidade_piloto(text,jsonb)","   if mrg_comunidade_priv.nome_equipe(u) is not null then\n     raise exception 'Esta conta usa o nome oficial da equipe MRG.';\n   end if;\n   n:=trim(regexp_replace(coalesce(p->>'nome',''),'[[:space:]]+',' ','g'));","   -- Identidade oficial permanece separada da preferência pública editável.\n   n:=trim(regexp_replace(coalesce(p->>'nome',''),'[[:space:]]+',' ','g'));"],["public.mrg_comunidade_piloto(text,jsonb)","     insert into mrg_comunidade_priv.nomes_chat(perfil,apelido) values(u,n)","     if regexp_replace(translate(lower(n),'áàãâéêíóôõúüç','aaaaeeiooouuc'),'[^[:alnum:]]+','','g') in ('mrg','mrgexterminadordesinais','exterminadordesinais','mrgexterminadordesinaissuporte','mrgatendimentoeorientacao','atendimentoeorientacao','mrgsuportetecnico','suportetecnico','mrgcomunicacaoeanalise','comunicacaoeanalise','mrganaliseeintegracoes','analiseeintegracoes') then\n       raise exception 'Nome reservado à identificação da equipe. Escolha outro.';\n     end if;\n     insert into mrg_comunidade_priv.nomes_chat(perfil,apelido) values(u,n)"],["public.mrg_comunidade_piloto(text,jsonb)","'nome',coalesce(n,nc.apelido,'Associado'),","'nome',coalesce(mrg_comunidade_priv.nome_equipe_exibicao(v),nc.apelido,'Associado'),"],["public.mrg_comunidade_piloto(text,jsonb)","coalesce(marca.nome_equipe,nc.apelido,case when d is not null then nullif(pf.nome,'') end,'Associado') as nome,","coalesce(mrg_comunidade_priv.nome_equipe_exibicao(m.autor),nc.apelido,case when d is not null then nullif(pf.nome,'') end,'Associado') as nome,"],["mrg_comunidade_priv.nome_direto(uuid)","mrg_comunidade_priv.nome_equipe(p),","mrg_comunidade_priv.nome_equipe_exibicao(p),"],["mrg_comunidade_priv.alerta_membros_v3(text,uuid)","mrg_comunidade_priv.nome_equipe(a.id)","mrg_comunidade_priv.nome_equipe_exibicao(a.id)"],["public.mrg_comunidade_integrantes_v1(uuid)","mrg_comunidade_priv.nome_equipe(c.id)","mrg_comunidade_priv.nome_equipe_exibicao(c.id)"],["public.mrg_comunidade_salas_v1(text,jsonb)","mrg_comunidade_priv.nome_equipe(m.autor)","mrg_comunidade_priv.nome_equipe_exibicao(m.autor)"],["public.mrg_info_grupo_v1(bigint,uuid,boolean)","mrg_comunidade_priv.nome_equipe(e.leitor)","mrg_comunidade_priv.nome_equipe_exibicao(e.leitor)"],["public.mrg_comunidade_conversa_v2(text,jsonb)","case x.papel when 'orientacao' then 'MRG Atendimento e Orientação' when 'admin' then 'MRG Suporte Técnico'","case x.papel when 'orientacao' then coalesce(nullif(n.apelido,'')||' · MRG Atendimento e Orientação','MRG Atendimento e Orientação') when 'admin' then coalesce(nullif(n.apelido,'')||' · MRG Suporte Técnico','MRG Suporte Técnico')"],["public.mrg_comunidade_conversa_v2(text,jsonb)","mrg_comunidade_priv.nome_equipe(x.autor)","mrg_comunidade_priv.nome_equipe_exibicao(x.autor)"],["public.mrg_comunidade_atendimento_v1(text,jsonb)","case t.papel when 'orientacao' then 'MRG Atendimento e Orientação' when 'admin' then 'MRG Suporte Técnico'","case t.papel when 'orientacao' then coalesce(nullif(n.apelido,'')||' · MRG Atendimento e Orientação','MRG Atendimento e Orientação') when 'admin' then coalesce(nullif(n.apelido,'')||' · MRG Suporte Técnico','MRG Suporte Técnico')"]]$json$::jsonb) LOOP
  f:=pg_get_functiondef((r.d->>0)::regprocedure); a:=r.d->>1; b:=r.d->>2;
  IF (length(f)-length(replace(f,a,'')))/length(a)<>1 THEN
    RAISE EXCEPTION 'MRG: trecho não encontrado ou ambíguo em %', r.d->>0;
  END IF;
  EXECUTE replace(f,a,b);
 END LOOP;
END $patch$;

create table if not exists mrg_comunidade_priv.cadastro_avisos_adm_v1 (
 perfil uuid not null references public.perfis(id) on delete cascade,
 destinatario_email text not null check (destinatario_email in ('maiconrodrigoguth@gmail.com','maiconrodrigoguth3p@gmail.com')),
 criado_em timestamptz not null default now(),
 proxima_tentativa timestamptz not null default now(),
 mensagem_id bigint,
 cancelado_em timestamptz,
 tentativas integer not null default 0,
 erro text,
 primary key(perfil,destinatario_email)
);
alter table mrg_comunidade_priv.cadastro_avisos_adm_v1 enable row level security;
revoke all on mrg_comunidade_priv.cadastro_avisos_adm_v1 from public,anon,authenticated;
create index if not exists cadastro_avisos_adm_v1_pendentes on mrg_comunidade_priv.cadastro_avisos_adm_v1(proxima_tentativa,criado_em) where mensagem_id is null and cancelado_em is null;

create or replace function mrg_comunidade_priv.cadastro_pendente_adm_v1(p_id uuid)
returns boolean language sql stable security definer set search_path to '' as $$
 select exists(select 1 from public.perfis p where p.id=p_id
  and upper(coalesce(nullif(p.nivel_acesso,''),'CADASTRADO'))='CADASTRADO'
  and not coalesce(p.cadastro_inativo,false)
  and not coalesce(p.bloqueio_administrativo,false)
  and not coalesce(p.free_encerrado_definitivo,false)
  and not coalesce(mrg_cortesia_priv.vigente(p.id),false));
$$;
revoke all on function mrg_comunidade_priv.cadastro_pendente_adm_v1(uuid) from public,anon,authenticated;

create or replace function mrg_comunidade_priv.processar_avisos_cadastro_adm_v1(p_perfil uuid default null)
returns integer language plpgsql security definer set search_path to '' set lock_timeout to '1s' as $$
declare x mrg_comunidade_priv.cadastro_avisos_adm_v1%rowtype; emissor uuid; destinatario uuid; convo uuid; mid bigint; nome text; corpo text; n integer:=0;
begin
 for x in select q.* from mrg_comunidade_priv.cadastro_avisos_adm_v1 q
  where q.mensagem_id is null and q.cancelado_em is null and q.proxima_tentativa<=now()
    and (p_perfil is null or q.perfil=p_perfil)
  order by q.proxima_tentativa,q.criado_em,q.perfil,q.destinatario_email limit 20 for update skip locked
 loop
  begin
   if not mrg_comunidade_priv.cadastro_pendente_adm_v1(x.perfil) then
    update mrg_comunidade_priv.cadastro_avisos_adm_v1 q set cancelado_em=now(),erro=null where q.perfil=x.perfil and q.destinatario_email=x.destinatario_email;
    continue;
   end if;
   select p.id into strict emissor from public.perfis p join auth.users a on a.id=p.id where lower(a.email)='exterminadorsinais@gmail.com' and lower(p.email)='exterminadorsinais@gmail.com';
   select p.id into strict destinatario from public.perfis p join auth.users a on a.id=p.id where lower(a.email)=x.destinatario_email and lower(p.email)=x.destinatario_email;
   if emissor=destinatario or not coalesce(mrg_comunidade_priv.eh_adm(destinatario),false) or not coalesce(mrg_comunidade_priv.permitido(emissor),false) or not coalesce(mrg_comunidade_priv.permitido(destinatario),false) or not coalesce(mrg_comunidade_priv.suporte_liberado(emissor),false) or not coalesce(mrg_comunidade_priv.suporte_liberado(destinatario),false) then raise exception 'Destino de aviso privado indisponível'; end if;
   select d.id into strict convo from mrg_comunidade_priv.direto_conversa d where d.menor=least(emissor,destinatario) and d.maior=greatest(emissor,destinatario) and d.estado='aceito' for update;
   select left(btrim(coalesce(p.nome,'')),100) into nome from public.perfis p where p.id=x.perfil;
   corpo:='🔔 Novo cadastro aguardando liberação'||case when nullif(nome,'') is not null then ': '||nome else '' end||'. Acesse o ADM, Clientes → Aguardando, para conferir.';
   insert into mrg_comunidade_priv.direto_msg(conversa,autor,texto) values(convo,emissor,corpo) returning id into mid;
   update mrg_comunidade_priv.direto_conversa set atualizado=greatest(atualizado,now()) where id=convo;
   update mrg_comunidade_priv.cadastro_avisos_adm_v1 q set mensagem_id=mid,erro=null where q.perfil=x.perfil and q.destinatario_email=x.destinatario_email;
   n:=n+1;
  exception when others then
   update mrg_comunidade_priv.cadastro_avisos_adm_v1 q set tentativas=q.tentativas+1,proxima_tentativa=now()+interval '15 minutes',erro=sqlstate where q.perfil=x.perfil and q.destinatario_email=x.destinatario_email;
  end;
 end loop;
 return n;
end $$;
revoke all on function mrg_comunidade_priv.processar_avisos_cadastro_adm_v1(uuid) from public,anon,authenticated;

create or replace function mrg_comunidade_priv.cadastro_aviso_adm_trigger_v1()
returns trigger language plpgsql security definer set search_path to '' set lock_timeout to '1s' as $$
begin
 begin
  if mrg_comunidade_priv.cadastro_pendente_adm_v1(new.id) then
   insert into mrg_comunidade_priv.cadastro_avisos_adm_v1(perfil,destinatario_email)
    values(new.id,'maiconrodrigoguth@gmail.com'),(new.id,'maiconrodrigoguth3p@gmail.com') on conflict do nothing;
  else return new;
  end if;
 exception when others then
  raise warning 'Fila do aviso de cadastro indisponível (%).',sqlstate;
  return new;
 end;
 begin
  perform mrg_comunidade_priv.processar_avisos_cadastro_adm_v1(new.id);
 exception when others then
  raise warning 'Aviso de cadastro será tentado novamente (%).',sqlstate;
 end;
 return new;
end $$;
revoke all on function mrg_comunidade_priv.cadastro_aviso_adm_trigger_v1() from public,anon,authenticated;
-- Future profiles only; deferred until the final state is known in the signup transaction. No old rows copied.
drop trigger if exists zz_mrg_cadastro_aviso_adm_v1 on public.perfis;
create constraint trigger zz_mrg_cadastro_aviso_adm_v1 after insert on public.perfis deferrable initially deferred for each row execute function mrg_comunidade_priv.cadastro_aviso_adm_trigger_v1();
select cron.schedule('mrg-cadastro-avisos-adm-v1','*/15 * * * *','select mrg_comunidade_priv.processar_avisos_cadastro_adm_v1(null::uuid);');
