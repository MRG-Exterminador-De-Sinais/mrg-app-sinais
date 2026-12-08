-- ETAPA ISOLADA: autorização de alertas de Possível Rosa.
-- NÃO executar em produção antes de integrar e testar o transporte Android.
BEGIN;
CREATE TABLE public.mrg_rosa_alertas_permissoes (
  perfil_id uuid PRIMARY KEY REFERENCES public.perfis(id) ON DELETE CASCADE,
  autorizado_em timestamptz NOT NULL DEFAULT now(),
  autorizado_por uuid NOT NULL
);
ALTER TABLE public.mrg_rosa_alertas_permissoes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.mrg_rosa_alertas_permissoes FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.mrg_rosa_alertas_permissoes TO service_role;

CREATE FUNCTION public.admin_mrg_rosa_alertas_listar()
RETURNS uuid[] LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.mrg_adm_3_admin_ok() THEN
    RAISE EXCEPTION 'APENAS_ADMINISTRADOR' USING ERRCODE='42501';
  END IF;
  RETURN coalesce((SELECT array_agg(p.perfil_id) FROM public.mrg_rosa_alertas_permissoes p), ARRAY[]::uuid[]);
END; $$;
CREATE FUNCTION public.admin_mrg_rosa_alertas_definir(p_perfil_id uuid, p_autorizado boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.mrg_adm_3_admin_ok() THEN
    RAISE EXCEPTION 'APENAS_ADMINISTRADOR' USING ERRCODE='42501';
  END IF;
  IF p_perfil_id IS NULL OR p_autorizado IS NULL THEN RAISE EXCEPTION 'PARAMETROS_INVALIDOS'; END IF;
  PERFORM 1 FROM public.perfis WHERE id=p_perfil_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PERFIL_INEXISTENTE'; END IF;
  IF p_autorizado THEN
    INSERT INTO public.mrg_rosa_alertas_permissoes(perfil_id,autorizado_por)
      VALUES(p_perfil_id,auth.uid()) ON CONFLICT (perfil_id) DO NOTHING;
  ELSE
    DELETE FROM public.mrg_rosa_alertas_permissoes WHERE perfil_id=p_perfil_id;
  END IF;
  RETURN p_autorizado;
END; $$;
CREATE FUNCTION public.mrg_rosa_alertas_autorizado()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS(
    SELECT 1 FROM public.mrg_rosa_alertas_permissoes a JOIN public.perfis p ON p.id=a.perfil_id
    WHERE a.perfil_id=auth.uid() AND NOT coalesce(p.bloqueio_administrativo,false)
      AND NOT coalesce(p.cadastro_inativo,false)
  );
$$;
REVOKE ALL ON FUNCTION public.admin_mrg_rosa_alertas_listar() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.admin_mrg_rosa_alertas_definir(uuid,boolean) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mrg_rosa_alertas_autorizado() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mrg_rosa_alertas_listar() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mrg_rosa_alertas_definir(uuid,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.mrg_rosa_alertas_autorizado() TO authenticated;
COMMIT;
