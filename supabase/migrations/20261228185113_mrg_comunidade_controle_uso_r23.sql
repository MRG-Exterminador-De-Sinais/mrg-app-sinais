BEGIN;
CREATE TABLE IF NOT EXISTS mrg_comunidade_priv.uso_chat_v1 (
  perfil uuid NOT NULL REFERENCES public.perfis(id) ON DELETE CASCADE,
  plataforma text NOT NULL CHECK(plataforma IN ('IOS','ANDROID','PC','OUTRO')),
  primeiro_em timestamptz NOT NULL DEFAULT now(),
  ultimo_em timestamptz NOT NULL DEFAULT now(),
  instalado_em timestamptz,
  ultima_forma text NOT NULL CHECK(ultima_forma IN ('ICONE','NAVEGADOR')),
  PRIMARY KEY(perfil,plataforma)
);
ALTER TABLE mrg_comunidade_priv.uso_chat_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON mrg_comunidade_priv.uso_chat_v1 FROM PUBLIC,anon,authenticated;

CREATE TABLE mrg_comunidade_priv.uso_chat_estado_v1 (
 perfil uuid PRIMARY KEY REFERENCES public.perfis(id) ON DELETE CASCADE,
 primeiro_em timestamptz NOT NULL, ultimo_em timestamptz NOT NULL
);
CREATE TABLE mrg_comunidade_priv.uso_chat_avisos_v1 (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 perfil uuid NOT NULL REFERENCES public.perfis(id) ON DELETE CASCADE,
 tipo text NOT NULL CHECK(tipo IN ('PRIMEIRO','RETORNO')),
 hora timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE mrg_comunidade_priv.uso_chat_avisos_lidos_v1 (
 aviso bigint NOT NULL REFERENCES mrg_comunidade_priv.uso_chat_avisos_v1(id) ON DELETE CASCADE,
 administrador uuid NOT NULL REFERENCES public.perfis(id) ON DELETE CASCADE,
 PRIMARY KEY(aviso,administrador)
);
ALTER TABLE mrg_comunidade_priv.uso_chat_estado_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE mrg_comunidade_priv.uso_chat_avisos_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE mrg_comunidade_priv.uso_chat_avisos_lidos_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON mrg_comunidade_priv.uso_chat_estado_v1,mrg_comunidade_priv.uso_chat_avisos_v1,mrg_comunidade_priv.uso_chat_avisos_lidos_v1 FROM PUBLIC,anon,authenticated;
-- Não reenviar avisos para quem já possui evidência anterior de uso.
WITH ev AS (
 SELECT perfil,ativada hora FROM mrg_comunidade_priv.sessoes_mobile
 UNION ALL SELECT perfil,ativada FROM mrg_comunidade_priv.push_inscricoes
 UNION ALL SELECT perfil,alterado FROM mrg_comunidade_priv.nomes_chat
 UNION ALL SELECT leitor,visto_em FROM mrg_comunidade_priv.recibos WHERE visto_em IS NOT NULL
 UNION ALL SELECT leitor,visto_em FROM mrg_comunidade_priv.salas_recibos_v2 WHERE visto_em IS NOT NULL
 UNION ALL SELECT autor,criado FROM mrg_comunidade_priv.msg
 UNION ALL SELECT autor,hora FROM mrg_comunidade_priv.salas_msg_v1
 UNION ALL SELECT autor,hora FROM mrg_comunidade_priv.direto_msg
 UNION ALL SELECT autor,hora FROM mrg_comunidade_priv.atendimento_mensagens_v1
)
INSERT INTO mrg_comunidade_priv.uso_chat_estado_v1(perfil,primeiro_em,ultimo_em)
SELECT e.perfil,min(e.hora),max(e.hora) FROM ev e JOIN public.perfis p ON p.id=e.perfil WHERE e.hora IS NOT NULL GROUP BY e.perfil;
CREATE OR REPLACE FUNCTION public.mrg_comunidade_registrar_uso_v1(p_plataforma text,p_forma text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE u uuid:=auth.uid(); t timestamptz:=now(); anterior timestamptz;
BEGIN
 IF u IS NULL OR NOT mrg_comunidade_priv.permitido(u) OR NOT mrg_comunidade_priv.sessao_chat_autorizada(false)
 OR NOT EXISTS (SELECT FROM auth.sessions s WHERE s.user_id=u AND s.id::text=auth.jwt()->>'session_id') THEN RETURN false; END IF;
 IF p_plataforma NOT IN ('IOS','ANDROID','PC','OUTRO') OR p_forma NOT IN ('ICONE','NAVEGADOR') OR p_plataforma IS NULL OR p_forma IS NULL THEN RETURN false; END IF;
 PERFORM pg_advisory_xact_lock(77123010,hashtext(u::text));
 SELECT ultimo_em INTO anterior FROM mrg_comunidade_priv.uso_chat_estado_v1 WHERE perfil=u;
 IF anterior IS NULL OR anterior<=t-interval '30 days' THEN
  INSERT INTO mrg_comunidade_priv.uso_chat_avisos_v1(perfil,tipo,hora) VALUES(u,CASE WHEN anterior IS NULL THEN 'PRIMEIRO' ELSE 'RETORNO' END,t);
 END IF;
 INSERT INTO mrg_comunidade_priv.uso_chat_estado_v1 AS e(perfil,primeiro_em,ultimo_em) VALUES(u,t,t)
 ON CONFLICT(perfil) DO UPDATE SET ultimo_em=excluded.ultimo_em WHERE e.ultimo_em<t-interval '5 minutes';
 INSERT INTO mrg_comunidade_priv.uso_chat_v1 AS a(perfil,plataforma,primeiro_em,ultimo_em,instalado_em,ultima_forma)
 VALUES(u,p_plataforma,t,t,CASE WHEN p_forma='ICONE' THEN t END,p_forma)
 ON CONFLICT(perfil,plataforma) DO UPDATE SET ultimo_em=excluded.ultimo_em,
  instalado_em=coalesce(a.instalado_em,excluded.instalado_em),ultima_forma=excluded.ultima_forma
 WHERE a.ultimo_em<t-interval '5 minutes' OR a.ultima_forma<>excluded.ultima_forma;
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION public.mrg_comunidade_registrar_uso_v1(text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mrg_comunidade_registrar_uso_v1(text,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.mrg_comunidade_controle_adm_v1()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE u uuid:=auth.uid(); r jsonb;
BEGIN
 IF u IS NULL OR NOT public.mrg_adm_3_admin_ok()
 OR NOT EXISTS(SELECT FROM auth.sessions s WHERE s.user_id=u AND s.id::text=auth.jwt()->>'session_id') THEN
 RAISE EXCEPTION 'Acesso restrito ao administrador.' USING ERRCODE='42501'; END IF;
 WITH evidencias AS (
 SELECT perfil,ativada hora FROM mrg_comunidade_priv.sessoes_mobile
 UNION ALL SELECT perfil,ativada FROM mrg_comunidade_priv.push_inscricoes
 UNION ALL SELECT perfil,alterado FROM mrg_comunidade_priv.nomes_chat
 UNION ALL SELECT leitor,visto_em FROM mrg_comunidade_priv.recibos WHERE visto_em IS NOT NULL
 UNION ALL SELECT leitor,visto_em FROM mrg_comunidade_priv.salas_recibos_v2 WHERE visto_em IS NOT NULL
 UNION ALL SELECT autor,criado FROM mrg_comunidade_priv.msg
 UNION ALL SELECT autor,hora FROM mrg_comunidade_priv.salas_msg_v1
 UNION ALL SELECT autor,hora FROM mrg_comunidade_priv.direto_msg
 UNION ALL SELECT autor,hora FROM mrg_comunidade_priv.atendimento_mensagens_v1
 UNION ALL SELECT perfil,ultimo_em FROM mrg_comunidade_priv.uso_chat_v1
 ), ev AS (SELECT perfil,max(hora) ultima,min(hora) primeira FROM evidencias GROUP BY perfil),
 push AS (SELECT perfil,bool_or(NOT pausada) ativo FROM mrg_comunidade_priv.push_inscricoes GROUP BY perfil),
 uso AS (SELECT perfil,max(ultimo_em) ultimo,max(instalado_em) instalado,
 jsonb_agg(jsonb_build_object('plataforma',plataforma,'forma',ultima_forma,'ultimo',ultimo_em,'instalado',instalado_em) ORDER BY ultimo_em DESC) dispositivos
 FROM mrg_comunidade_priv.uso_chat_v1 GROUP BY perfil),
 base AS (
 SELECT p.id,p.nome,p.email,n.apelido,mrg_comunidade_priv.permitido(p.id) liberado,
 coalesce(mrg_comunidade_priv.pro_chat_v1(p.id),false) pro,
 coalesce(mrg_comunidade_priv.salas_elegivel_elite_v1(p.id,now()),false) elite,
 ev.primeira,ev.ultima,uso.ultimo ultimo_exato,uso.instalado,coalesce(uso.dispositivos,'[]'::jsonb) dispositivos,
 coalesce(push.ativo,false) notificacoes
 FROM public.perfis p LEFT JOIN ev ON ev.perfil=p.id LEFT JOIN uso ON uso.perfil=p.id LEFT JOIN push ON push.perfil=p.id
 LEFT JOIN mrg_comunidade_priv.nomes_chat n ON n.perfil=p.id)
 SELECT coalesce(jsonb_agg(to_jsonb(base) ORDER BY nome),'[]'::jsonb) INTO r FROM base;
 RETURN r;
END $$;
REVOKE ALL ON FUNCTION public.mrg_comunidade_controle_adm_v1() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mrg_comunidade_controle_adm_v1() TO authenticated;

CREATE OR REPLACE FUNCTION public.mrg_comunidade_avisos_entrada_v1(p_lidos bigint[] DEFAULT '{}')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE u uuid:=auth.uid(); r jsonb;
BEGIN
 IF u IS NULL OR NOT mrg_comunidade_priv.permitido(u)
 OR NOT EXISTS(SELECT FROM auth.sessions s JOIN auth.users a ON a.id=s.user_id WHERE s.user_id=u AND s.id::text=auth.jwt()->>'session_id'
 AND lower(a.email) IN ('maiconrodrigoguth@gmail.com','maiconrodrigoguth3p@gmail.com') AND mrg_comunidade_priv.eh_adm(u)) THEN
 RAISE EXCEPTION 'Acesso restrito ao administrador.' USING ERRCODE='42501'; END IF;
 IF coalesce(cardinality(p_lidos),0)>100 THEN RAISE EXCEPTION 'Limite de avisos'; END IF;
 INSERT INTO mrg_comunidade_priv.uso_chat_avisos_lidos_v1(aviso,administrador)
 SELECT a.id,u FROM mrg_comunidade_priv.uso_chat_avisos_v1 a WHERE a.id=ANY(p_lidos) ON CONFLICT DO NOTHING;
 SELECT jsonb_build_object('naolidos',(SELECT count(*) FROM mrg_comunidade_priv.uso_chat_avisos_v1 a
 WHERE NOT EXISTS(SELECT FROM mrg_comunidade_priv.uso_chat_avisos_lidos_v1 l WHERE l.aviso=a.id AND l.administrador=u)),
 'avisos',coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id DESC),'[]'::jsonb)) INTO r
 FROM (SELECT a.id,a.tipo,a.hora,p.nome FROM mrg_comunidade_priv.uso_chat_avisos_v1 a JOIN public.perfis p ON p.id=a.perfil
 WHERE NOT EXISTS(SELECT FROM mrg_comunidade_priv.uso_chat_avisos_lidos_v1 l WHERE l.aviso=a.id AND l.administrador=u) ORDER BY a.id DESC LIMIT 100)x;
 RETURN r;
END $$;
REVOKE ALL ON FUNCTION public.mrg_comunidade_avisos_entrada_v1(bigint[]) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mrg_comunidade_avisos_entrada_v1(bigint[]) TO authenticated;
COMMIT;
