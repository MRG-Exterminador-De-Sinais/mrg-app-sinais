CREATE OR REPLACE FUNCTION mrg_comunidade_priv.registrar_entrada_comunidade()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_nome text; v_fone text; v_liberado uuid;
BEGIN
 IF TG_OP='INSERT' THEN
   -- A origem é capturada exclusivamente na criação da conta, nunca a partir de metadados atualizados ou JWT.
   IF coalesce(NEW.raw_user_meta_data->>'origem_cadastro','') <> 'mrg_pre_cadastro_v1' THEN RETURN NEW; END IF;
   IF NOT coalesce((SELECT novos_cadastros_abertos FROM public.configuracao_acesso_mrg WHERE id=1),false) THEN
     RAISE EXCEPTION 'CADASTRO_MRG_FECHADO';
   END IF;
   v_nome:=btrim(coalesce(NEW.raw_user_meta_data->>'nome',''));
   v_fone:=coalesce(NEW.raw_user_meta_data->>'telefone','');
   IF char_length(v_nome)>120 OR v_nome !~ '^[[:alpha:]][[:alpha:]''’-]*( [[:alpha:]][[:alpha:]''’-]*)+$' THEN
     RAISE EXCEPTION 'NOME_MRG_INVALIDO';
   END IF;
   IF v_fone !~ '^[1-9][0-9]9[0-9]{8}$' OR NEW.email IS NULL OR NEW.email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' THEN
     RAISE EXCEPTION 'CONTATO_MRG_INVALIDO';
   END IF;
   -- Impede duplicação acidental no novo fluxo sem bloquear pessoas com nomes iguais
   -- ou famílias que compartilham um telefone. A checagem é interna e não expõe perfis.
   PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('mrg-cadastro:' || v_fone,0));
   IF EXISTS (
      SELECT 1 FROM public.perfis p
       WHERE p.id <> NEW.id
         AND pg_catalog.lower(pg_catalog.regexp_replace(pg_catalog.btrim(coalesce(p.nome,'')), '[[:space:]]+', ' ', 'g')) = pg_catalog.lower(v_nome)
         AND (CASE WHEN length(pg_catalog.regexp_replace(coalesce(p.telefone,''),'[^0-9]','','g'))=13
                        AND left(pg_catalog.regexp_replace(coalesce(p.telefone,''),'[^0-9]','','g'),2)='55'
                   THEN right(pg_catalog.regexp_replace(coalesce(p.telefone,''),'[^0-9]','','g'),11)
                   ELSE pg_catalog.regexp_replace(coalesce(p.telefone,''),'[^0-9]','','g') END)=v_fone
   ) THEN
      RAISE EXCEPTION 'CADASTRO_MRG_NAO_CONCLUIDO';
   END IF;
   INSERT INTO mrg_comunidade_priv.cadastros_entrada(perfil) VALUES(NEW.id);
 END IF;
 -- Com autoconfirmação atual, ativa quando Auth marca a conta confirmada.
 -- Se futuramente Confirm Email for habilitado, espera a verificação normal.
 IF NEW.email_confirmed_at IS NOT NULL THEN
   UPDATE mrg_comunidade_priv.cadastros_entrada
     SET ativado_em=now()
     WHERE perfil=NEW.id AND ativado_em IS NULL
     RETURNING perfil INTO v_liberado;
   IF v_liberado IS NOT NULL THEN
     INSERT INTO mrg_comunidade_priv.piloto(perfil,ativo)
       SELECT p.id,true FROM public.perfis p WHERE p.id=NEW.id
       AND NOT coalesce(p.bloqueio_administrativo,false) AND NOT coalesce(p.cadastro_inativo,false)
       AND upper(coalesce(p.nivel_acesso,''))='CADASTRADO'
       ON CONFLICT(perfil) DO NOTHING;
   END IF;
 END IF;
 RETURN NEW;
END $function$
;
