-- Pagamento de plano e vínculo de upgrade: preserva todos os registros existentes.
CREATE TABLE mrg_parceria_v1.planos_pagamentos_v1 (
 historico_id bigint PRIMARY KEY REFERENCES public.historico_financeiro(id) ON DELETE RESTRICT,
 plano text NOT NULL CHECK (plano IN ('PRO','ELITE')),
 tipo text NOT NULL CHECK (tipo IN ('ADESAO','REINSCRICAO','RENOVACAO','UPGRADE_ELITE')),
 criado_em timestamptz NOT NULL DEFAULT now(),
 CHECK(tipo<>'UPGRADE_ELITE' OR plano='ELITE')
);
ALTER TABLE mrg_parceria_v1.planos_pagamentos_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE mrg_parceria_v1.planos_pagamentos_v1 FROM PUBLIC,anon,authenticated;

ALTER TABLE mrg_parceria_v1.recebimentos ADD COLUMN upgrade_elite boolean NOT NULL DEFAULT false;
ALTER TABLE mrg_parceria_v1.recebimentos DROP CONSTRAINT recebimentos_check1;
ALTER TABLE mrg_parceria_v1.recebimentos ADD CONSTRAINT recebimentos_check1 CHECK (
 (ativacao AND ativacao_id IS NULL AND (
   (adesao_cent>0 AND NOT upgrade_elite) OR (upgrade_elite AND adesao_cent=0 AND mensal_cent=35000)
 ))
 OR (NOT ativacao AND adesao_cent=0 AND mensal_cent>0 AND ativacao_id IS NOT NULL
     AND (NOT upgrade_elite OR mensal_cent=35000))
);
ALTER TABLE public.mrg_elite_acessos_milionaria DROP CONSTRAINT mrg_elite_acessos_milionaria_tipo_check;
ALTER TABLE public.mrg_elite_acessos_milionaria ADD CONSTRAINT mrg_elite_acessos_milionaria_tipo_check CHECK (tipo IN ('FILA','TESTE','DIRETO','ASSINATURA'));
ALTER TABLE public.perfis DROP CONSTRAINT perfis_elite_milionaria_tipo_check;
ALTER TABLE public.perfis ADD CONSTRAINT perfis_elite_milionaria_tipo_check CHECK (elite_milionaria_tipo IS NULL OR elite_milionaria_tipo IN ('FILA','TESTE','DIRETO','ASSINATURA'));

CREATE FUNCTION public.admin_mrg_planos_estado_v1()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
 SELECT CASE WHEN auth.uid() IS NOT NULL AND EXISTS(SELECT 1 FROM auth.users u WHERE u.id=auth.uid() AND lower(u.email)='maiconrodrigoguth@gmail.com')
 THEN (SELECT coalesce(jsonb_agg(jsonb_build_object(
 'perfil_id',p.id,'plano',coalesce(t.plano,'PRO'),
 'registrado',t.plano IS NOT NULL,
 'pro_pago_vigente',p.liberado IS TRUE AND NOT coalesce(p.bloqueio_administrativo,false) AND
 coalesce(p.pro_ultimo_vencimento,p.validade_fim)>=(now() AT TIME ZONE 'America/Sao_Paulo')::date AND
 EXISTS(SELECT 1 FROM public.historico_financeiro h WHERE h.perfil_id=p.id AND h.acao='PAGO' AND coalesce(h.valor_total,h.valor,0)>0.10),
 'vinculado',EXISTS(SELECT 1 FROM mrg_parceria_v1.recebimentos r WHERE r.perfil_id=p.id AND r.ativacao AND r.estornado_em IS NULL)
 )),'[]'::jsonb) FROM public.perfis p LEFT JOIN LATERAL (
 SELECT pp.plano FROM mrg_parceria_v1.planos_pagamentos_v1 pp JOIN public.historico_financeiro h ON h.id=pp.historico_id
 WHERE h.perfil_id=p.id ORDER BY h.id DESC LIMIT 1
 ) t ON true) ELSE NULL END;
$$;
REVOKE ALL ON FUNCTION public.admin_mrg_planos_estado_v1() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mrg_planos_estado_v1() TO authenticated;

CREATE OR REPLACE FUNCTION public.mrg_parceria_v1(p_acao text DEFAULT 'resumo'::text, p_dados jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 u uuid := auth.uid(); admin boolean; parceiro boolean; v_hist public.historico_financeiro%rowtype; v_ativacao_id bigint; v_id bigint; v_ref text; v_motivo text; v_upgrade boolean := false; v_data date; v_dir text; v_cent bigint; v_adesao bigint; v_mensal bigint; v_result jsonb; v_saque mrg_parceria_v1.solicitacoes_saque%rowtype; v_disponivel bigint; v_reservado bigint; v_repasse_id bigint; v_pedido uuid; v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
 select exists(select 1 from auth.users where id=u and lower(email)='maiconrodrigoguth@gmail.com') into admin;
 select exists(select 1 from mrg_parceria_v1.acesso where usuario=u and ativo) into parceiro;
 if u is null or not (admin or parceiro) then raise exception 'Acesso restrito'; end if;
 if left(p_acao,9)='mentoria_' then return mrg_mentoria_priv.operar(p_acao,p_dados,u); end if;
 if p_acao not in ('resumo','visao','solicitar_saque','cancelar_saque') and not admin then raise exception 'Somente administrador'; end if;
 if p_acao in ('confirmar','ignorar','reabrir','estornar_recebimento','repasse','estornar_repasse','solicitar_saque','cancelar_saque','pagar_saque','recusar_saque','registrar_recebimento_adm') then
   perform pg_catalog.pg_advisory_xact_lock(7261202607);
 end if;
 if p_acao='solicitar_saque' then
   if admin or not parceiro then raise exception 'Somente o parceiro pode solicitar saque';end if;
   v_cent:=(p_dados->>'centavos')::bigint;v_pedido:=(p_dados->>'pedido_id')::uuid;
   if v_pedido is null or v_cent is null or v_cent<=0 then raise exception 'Valor ou pedido inválido';end if;
   select * into v_saque from mrg_parceria_v1.solicitacoes_saque where pedido_id=v_pedido and usuario=u;
   if found then return jsonb_build_object('ok',true,'id',v_saque.id);end if;
   select coalesce(sum(bonus-direto-enviado+devolvido),0)::bigint-mrg_mentoria_priv.total_abatido() into v_disponivel from mrg_parceria_v1.eventos;
   select coalesce(sum(valor_cent),0)::bigint into v_reservado from mrg_parceria_v1.solicitacoes_saque where status='PENDENTE';
   if v_cent>greatest(0,v_disponivel-v_reservado) then raise exception 'Valor acima do saldo disponível para saque';end if;
   insert into mrg_parceria_v1.solicitacoes_saque(usuario,pedido_id,valor_cent,tipo_pix,chave_pix)
   values(u,v_pedido,v_cent,p_dados->>'tipo_pix',trim(p_dados->>'chave_pix')) returning id into v_id;
   return jsonb_build_object('ok',true,'id',v_id);
 elsif p_acao in ('cancelar_saque','recusar_saque','pagar_saque') then
   v_id:=(p_dados->>'id')::bigint;
   select * into v_saque from mrg_parceria_v1.solicitacoes_saque where id=v_id for update;
   if not found or v_saque.status<>'PENDENTE' then raise exception 'Solicitação não está pendente';end if;
   if p_acao='cancelar_saque' then
     if admin or v_saque.usuario<>u then raise exception 'Somente o solicitante pode cancelar';end if;
     update mrg_parceria_v1.solicitacoes_saque set status='CANCELADO',decidido_em=now(),decidido_por=u where id=v_id;
   elsif p_acao='recusar_saque' then
     v_motivo:=trim(coalesce(p_dados->>'motivo',''));
     if length(v_motivo)<3 then raise exception 'Informe o motivo';end if;
     update mrg_parceria_v1.solicitacoes_saque set status='RECUSADO',motivo=left(v_motivo,500),decidido_em=now(),decidido_por=u where id=v_id;
   else
     v_data:=(p_dados->>'data')::date;v_ref:=lower(trim(coalesce(p_dados->>'referencia','')));
     if p_dados->>'real' is distinct from 'true' or v_data is null or v_data>v_hoje or v_data<(v_saque.solicitado_em at time zone 'America/Sao_Paulo')::date then raise exception 'Confirme o Pix efetivamente realizado e sua data';end if;
     select coalesce(sum(bonus-direto-enviado+devolvido),0)::bigint-mrg_mentoria_priv.total_abatido() into v_disponivel from mrg_parceria_v1.eventos;
     if v_saque.valor_cent>greatest(v_disponivel,0) then raise exception 'Saldo alterado; confira antes de confirmar o pagamento';end if;
     insert into mrg_parceria_v1.repasses(data_repasse,valor_cent,direcao,referencia,nota,comprovante,mime,registrado_por)
     values(v_data,v_saque.valor_cent,'MRG_LEANDRO',v_ref,'Saque solicitado # '||v_id,nullif(p_dados->>'comprovante',''),nullif(p_dados->>'mime',''),u) returning id into v_repasse_id;
     update mrg_parceria_v1.solicitacoes_saque set status='PAGO',repasse_id=v_repasse_id,decidido_em=now(),decidido_por=u where id=v_id;
   end if;
   return jsonb_build_object('ok',true);
 elsif p_acao='saques_admin' then
   return (select coalesce(jsonb_agg(to_jsonb(x) order by x.solicitado_em desc),'[]'::jsonb) from (select id,valor_cent,tipo_pix,chave_pix,solicitado_em,status,decidido_em,repasse_id,motivo from mrg_parceria_v1.solicitacoes_saque) x);
 elsif p_acao='registrar_recebimento_adm' then
   if p_dados->>'real' is distinct from 'true' then raise exception 'Confirme o recebimento real';end if;
   v_id:=(p_dados->>'id')::bigint;
   select * into v_hist from public.historico_financeiro where id=v_id and acao='PAGO';
   if not found or v_hist.data_pagamento is null or v_hist.data_pagamento<date '2026-12-07' then return jsonb_build_object('ok',true,'status','FORA_CORTE');end if;
   if exists(select 1 from mrg_parceria_v1.recebimentos where historico_id=v_id) then return jsonb_build_object('ok',true,'status','JA_REGISTRADO');end if;
   if coalesce(v_hist.valor_total,v_hist.valor,0) in (0.01,0.10) then return jsonb_build_object('ok',true,'status','SIMBOLICO');end if;
   select exists(select 1 from mrg_parceria_v1.planos_pagamentos_v1 pp where pp.historico_id=v_id and pp.tipo='UPGRADE_ELITE') into v_upgrade;
   if coalesce(v_hist.valor_inscricao,0)>0 then
     if exists(select 1 from mrg_parceria_v1.recebimentos r where r.perfil_id=v_hist.perfil_id and r.ativacao and r.estornado_em is null) then return jsonb_build_object('ok',true,'status','REVISAR_REINSCRICAO');end if;
     if p_dados->>'primeira' is distinct from 'true' then return jsonb_build_object('ok',true,'status','REVISAR_ADESAO');end if;
   elsif not v_upgrade and not exists(select 1 from mrg_parceria_v1.recebimentos r where r.perfil_id=v_hist.perfil_id and r.ativacao and r.estornado_em is null and r.data_pagamento<=v_hist.data_pagamento) then return jsonb_build_object('ok',true,'status','SEM_VINCULO');end if;
   perform public.mrg_parceria_v1('confirmar',p_dados);
   return jsonb_build_object('ok',true,'status','APURADO');
 elsif p_acao='confirmar' then
   v_id := (p_dados->>'id')::bigint; v_ref := lower(trim(coalesce(p_dados->>'referencia','')));
   select * into v_hist from public.historico_financeiro where id=v_id and acao='PAGO';
   if not found or v_hist.perfil_id is null or v_hist.data_pagamento is null or v_hist.data_pagamento<date '2026-12-07' or v_hist.data_pagamento>v_hoje then raise exception 'Registro sem data elegivel'; end if;
   if p_dados->>'real' is distinct from 'true' then raise exception 'Confirme o recebimento real'; end if;
   if exists(select 1 from mrg_parceria_v1.revisoes where historico_id=v_id) then raise exception 'Reabra a revisao antes de confirmar'; end if;
   if coalesce(v_hist.valor_inscricao,0)<0 or coalesce(v_hist.valor_mensalidade,0)<0 or coalesce(v_hist.valor_total,v_hist.valor,0)<>coalesce(v_hist.valor_inscricao,0)+coalesce(v_hist.valor_mensalidade,0) or coalesce(v_hist.valor_total,v_hist.valor,0)<=0 or coalesce(v_hist.valor_total,v_hist.valor,0)<>round(coalesce(v_hist.valor_total,v_hist.valor,0),2) or coalesce(v_hist.valor_inscricao,0)<>round(coalesce(v_hist.valor_inscricao,0),2) or coalesce(v_hist.valor_mensalidade,0)<>round(coalesce(v_hist.valor_mensalidade,0),2) then raise exception 'Composicao financeira inconsistente: revisar'; end if;
   v_adesao:=round(coalesce(v_hist.valor_inscricao,0)*100); v_mensal:=round(coalesce(v_hist.valor_mensalidade,0)*100);
   select exists(select 1 from mrg_parceria_v1.planos_pagamentos_v1 pp where pp.historico_id=v_id and pp.plano='ELITE' and pp.tipo='UPGRADE_ELITE') into v_upgrade;
   if v_upgrade and (v_adesao<>0 or v_mensal<>35000) then raise exception 'Upgrade Elite precisa de mensalidade R$ 350 e adesão zero';end if;
   if v_adesao+v_mensal in (1,10) then raise exception 'Lancamento simbolico: revisar sem bonificacao'; end if;
   if exists(select 1 from mrg_parceria_v1.recebimentos where historico_id=v_id or referencia=v_ref) then raise exception 'Origem ou referencia ja registrada'; end if;
   if v_hist.cobranca_id is not null and exists(select 1 from mrg_parceria_v1.recebimentos r join public.historico_financeiro hh on hh.id=r.historico_id where hh.cobranca_id=v_hist.cobranca_id) then raise exception 'Cobranca ja registrada'; end if;
   select historico_id into v_ativacao_id from mrg_parceria_v1.recebimentos where perfil_id=v_hist.perfil_id and ativacao and estornado_em is null and data_pagamento<=v_hist.data_pagamento;
   if v_adesao>0 then
     if v_ativacao_id is not null or exists(select 1 from mrg_parceria_v1.recebimentos where perfil_id=v_hist.perfil_id and ativacao and estornado_em is null) then raise exception 'Associado ja possui adesao confirmada'; end if;
     if p_dados->>'primeira' is distinct from 'true' then raise exception 'Confirme que esta e a primeira adesao real, nao uma reinscricao'; end if;
   elsif v_upgrade and v_ativacao_id is null and exists(select 1 from mrg_parceria_v1.recebimentos where perfil_id=v_hist.perfil_id and ativacao and estornado_em is null) then raise exception 'Vínculo posterior ao pagamento; revise a data';
   elsif v_ativacao_id is null and not v_upgrade then raise exception 'Mensalidade sem primeira adesao elegivel ou upgrade'; end if;
   insert into mrg_parceria_v1.recebimentos(historico_id,perfil_id,data_pagamento,adesao_cent,mensal_cent,ativacao,ativacao_id,recebedor,referencia,confirmado_por,upgrade_elite)
   values(v_id,v_hist.perfil_id,v_hist.data_pagamento,v_adesao,v_mensal,(v_adesao>0 or (v_upgrade and v_ativacao_id is null)),case when v_adesao>0 then null else v_ativacao_id end,p_dados->>'recebedor',v_ref,u,v_upgrade);
   return jsonb_build_object('ok',true);
 elsif p_acao='ignorar' then
   v_id:=(p_dados->>'id')::bigint;v_motivo:=trim(coalesce(p_dados->>'motivo',''));
   if length(v_motivo)<3 or exists(select 1 from mrg_parceria_v1.recebimentos where historico_id=v_id) or not exists(select 1 from public.historico_financeiro where id=v_id and acao='PAGO') then raise exception 'Revisao invalida';end if;
   insert into mrg_parceria_v1.revisoes(historico_id,motivo,revisado_por) values(v_id,v_motivo,u);
   return jsonb_build_object('ok',true);
 elsif p_acao='reabrir' then
   delete from mrg_parceria_v1.revisoes where historico_id=(p_dados->>'id')::bigint;return jsonb_build_object('ok',true);
 elsif p_acao='estornar_recebimento' or p_acao='estornar_repasse' then
   v_id:=(p_dados->>'id')::bigint;v_motivo:=trim(coalesce(p_dados->>'motivo',''));
   if length(v_motivo)<5 then raise exception 'Informe o motivo e confirme o estorno real';end if;
   if p_acao='estornar_repasse' and exists(select 1 from mrg_parceria_v1.solicitacoes_saque where repasse_id=v_id and status='PAGO') then raise exception 'Repasse de saque: corrija por procedimento administrativo de conciliação';end if;
   if p_acao='estornar_recebimento' then
      update mrg_parceria_v1.recebimentos set estornado_em=clock_timestamp(),estornado_por=u,motivo_estorno=v_motivo where historico_id=v_id and estornado_em is null;
   else
      update mrg_parceria_v1.repasses set estornado_em=clock_timestamp(),estornado_por=u,motivo_estorno=v_motivo where id=v_id and estornado_em is null;
   end if;
   if not found then raise exception 'Registro inexistente ou ja estornado';end if;return jsonb_build_object('ok',true);
 elsif p_acao='repasse' then
   v_data:=(p_dados->>'data')::date;v_cent:=(p_dados->>'centavos')::bigint;v_dir:=p_dados->>'direcao';v_ref:=lower(trim(coalesce(p_dados->>'referencia','')));
   if v_data is null or v_data>v_hoje or v_cent<=0 or p_dados->>'real' is distinct from 'true' then raise exception 'Confirme transferencia real e data';end if;
   insert into mrg_parceria_v1.repasses(data_repasse,valor_cent,direcao,referencia,nota,comprovante,mime,registrado_por) values(v_data,v_cent,v_dir,v_ref,nullif(left(p_dados->>'nota',500),''),nullif(p_dados->>'comprovante',''),nullif(p_dados->>'mime',''),u);
   return jsonb_build_object('ok',true);
 elsif p_acao='comprovante' then
   select jsonb_build_object('mime',mime,'comprovante',comprovante) into v_result from mrg_parceria_v1.repasses where id=(p_dados->>'id')::bigint;return v_result;
 elsif p_acao='revisao' then
   select coalesce(jsonb_agg(to_jsonb(x) order by x.data_pagamento nulls last,x.id),'[]'::jsonb) into v_result from (
      select h.id,p.nome,h.data_pagamento,h.valor_inscricao,h.valor_mensalidade,coalesce(h.valor_total,h.valor) total,h.cobranca_id,rv.motivo,pp.plano,pp.tipo tipo_pagamento,
       (select count(*) from public.historico_financeiro hp where hp.perfil_id=h.perfil_id and hp.acao='PAGO' and (hp.data_pagamento<date '2026-12-07' or hp.data_pagamento is null)) registros_anteriores,
       exists(select 1 from mrg_parceria_v1.recebimentos r where r.perfil_id=h.perfil_id and r.ativacao and r.estornado_em is null and r.data_pagamento<=h.data_pagamento) ativado
      from public.historico_financeiro h join public.perfis p on p.id=h.perfil_id
      left join mrg_parceria_v1.revisoes rv on rv.historico_id=h.id
      left join mrg_parceria_v1.planos_pagamentos_v1 pp on pp.historico_id=h.id
      where h.acao='PAGO' and (h.data_pagamento>=date '2026-12-07' or h.data_pagamento is null and h.criado_em>=timestamptz '2026-12-07 00:00-03')
      and not exists(select 1 from mrg_parceria_v1.recebimentos r where r.historico_id=h.id)
      order by h.data_pagamento nulls last,h.id limit 500
   ) x;return v_result;
 elsif p_acao in ('resumo','visao') then
   select jsonb_build_object('recebido',coalesce(sum(recebido),0),'bonus',coalesce(sum(bonus),0),'direto',coalesce(sum(direto),0),'enviado',coalesce(sum(enviado),0),'devolvido',coalesce(sum(devolvido),0),'saldo',coalesce(sum(bonus-direto-enviado+devolvido),0)-mrg_mentoria_priv.total_abatido(),'mentoria_abatida',mrg_mentoria_priv.total_abatido(),'mes_bonus',coalesce(sum(bonus) filter(where date_trunc('month',dia::timestamp)=date_trunc('month',v_hoje::timestamp)),0)) into v_result from mrg_parceria_v1.eventos;
   select coalesce(sum(valor_cent),0)::bigint into v_reservado from mrg_parceria_v1.solicitacoes_saque where status='PENDENTE';
   v_result:=v_result || jsonb_build_object('saques_pendentes',(select count(*) from mrg_parceria_v1.solicitacoes_saque where status='PENDENTE'),'saques_reservados',v_reservado,'saldo_disponivel',greatest(0,(v_result->>'saldo')::bigint-v_reservado));
   v_result:=v_result || jsonb_build_object('mentoria',(
     select jsonb_build_object('recebido_leandro',coalesce(sum(valor),0),
       'ganho_leandro',coalesce(sum(valor-maicon),0),
       'recebido_maicon',coalesce(sum(repassado),0),
       'abatido_maicon',coalesce(sum(abatido),0),
       'pendente_maicon',coalesce(sum(maicon-repassado-abatido),0))
     from mrg_mentoria_priv.adesoes));
   if p_acao='resumo' then return v_result;end if;
   return v_result || jsonb_build_object(
     'saques',(select coalesce(jsonb_agg(to_jsonb(x) order by x.solicitado_em desc),'[]'::jsonb) from (select id,valor_cent,tipo_pix,solicitado_em,status,decidido_em,repasse_id from mrg_parceria_v1.solicitacoes_saque where admin or usuario=u) x),
     'meses',(select coalesce(jsonb_agg(to_jsonb(x) order by x.mes desc),'[]'::jsonb) from (select to_char(dia,'YYYY-MM') mes,sum(recebido) recebido,sum(bonus) bonus,sum(direto) direto,sum(enviado) enviado,sum(devolvido) devolvido,sum(bonus-direto-enviado+devolvido) saldo from mrg_parceria_v1.eventos group by 1) x),
     'associados',(select coalesce(jsonb_agg(to_jsonb(x) order by x.cadastro desc),'[]'::jsonb) from (select codigo,nome,cadastro,categoria,situacao,elegibilidade,acesso_atual,teste_ate,revisao_adesao from mrg_parceria_v1.classificacao_associados) x),
     'recebimentos',(select coalesce(jsonb_agg(to_jsonb(x) order by x.data desc,x.id desc),'[]'::jsonb) from (select r.historico_id id,left(r.perfil_id::text,8) codigo,r.data_pagamento data,r.adesao_cent adesao,r.mensal_cent mensal,r.bonus_cent bonus,r.recebedor,r.estornado_em,r.upgrade_elite,pp.plano,pp.tipo tipo_pagamento,case when r.estornado_em is not null or a.estornado_em is not null then 0 else r.bonus_cent end bonus_vigente from mrg_parceria_v1.recebimentos r left join mrg_parceria_v1.recebimentos a on a.historico_id=r.ativacao_id left join mrg_parceria_v1.planos_pagamentos_v1 pp on pp.historico_id=r.historico_id) x),
     'repasses',(select coalesce(jsonb_agg(to_jsonb(x) order by x.data desc,x.id desc),'[]'::jsonb) from (select id,data_repasse data,valor_cent valor,direcao,estornado_em,comprovante is not null tem_comprovante from mrg_parceria_v1.repasses) x));
 else raise exception 'Acao desconhecida'; end if;
end;
$function$
;
CREATE OR REPLACE VIEW mrg_parceria_v1.classificacao_associados AS
 WITH base AS (
         SELECT p.id,
            p.nome,
            p.criado_em,
            p.nivel_acesso,
            p.liberado,
            p.validade_fim,
            p.free_ciclo_fim,
            p.validade_free,
            p.bloqueio_administrativo,
            p.cadastro_inativo,
            p.free_encerrado_definitivo,
            (now() AT TIME ZONE 'America/Sao_Paulo'::text)::date AS hoje,
            COALESCE(h.adesao_antiga, false) AS adesao_antiga,
            COALESCE(h.pagamento_antigo, false) AS pagamento_antigo,
            COALESCE(h.simbolico, false) AS simbolico,
            (EXISTS ( SELECT 1
                   FROM mrg_parceria_v1.recebimentos r
                  WHERE r.perfil_id = p.id AND r.ativacao AND r.estornado_em IS NULL)) AS parceiro_ativo,
            ( SELECT max(t.fim_em) AS max
                   FROM mrg_cortesia_priv.iniciais t
                  WHERE t.perfil_id = p.id AND mrg_cortesia_priv.vigente(p.id)) AS cortesia_fim
           FROM perfis p
             LEFT JOIN LATERAL ( SELECT bool_or(COALESCE(h_1.valor_inscricao, 0::numeric) > 0::numeric AND COALESCE(h_1.valor_total, h_1.valor, 0::numeric) > 0::numeric AND (COALESCE(h_1.valor_total, h_1.valor, 0::numeric) <> ALL (ARRAY[0.01, 0.10])) AND (h_1.data_pagamento < '2026-12-07'::date OR h_1.data_pagamento IS NULL AND h_1.criado_em < '2026-12-07 03:00:00+00'::timestamp with time zone)) AS adesao_antiga,
                    bool_or(COALESCE(h_1.valor_total, h_1.valor, 0::numeric) > 0::numeric AND (COALESCE(h_1.valor_total, h_1.valor, 0::numeric) <> ALL (ARRAY[0.01, 0.10])) AND (h_1.data_pagamento < '2026-12-07'::date OR h_1.data_pagamento IS NULL AND h_1.criado_em < '2026-12-07 03:00:00+00'::timestamp with time zone)) AS pagamento_antigo,
                    bool_or(COALESCE(h_1.valor_total, h_1.valor, 0::numeric) = ANY (ARRAY[0.01, 0.10])) AS simbolico
                   FROM historico_financeiro h_1
                  WHERE h_1.perfil_id = p.id AND h_1.acao = 'PAGO'::text) h ON true
        ), class AS (
         SELECT b.id,
            b.nome,
            b.criado_em,
            b.nivel_acesso,
            b.liberado,
            b.validade_fim,
            b.free_ciclo_fim,
            b.validade_free,
            b.bloqueio_administrativo,
            b.cadastro_inativo,
            b.free_encerrado_definitivo,
            b.hoje,
            b.adesao_antiga,
            b.pagamento_antigo,
            b.simbolico,
            b.parceiro_ativo,
            b.cortesia_fim,
                CASE
                    WHEN b.parceiro_ativo THEN 'PARCERIA'::text
                    WHEN b.adesao_antiga OR b.pagamento_antigo THEN 'JA_ATIVOS'::text
                    WHEN b.cortesia_fim IS NOT NULL OR NOT COALESCE(b.bloqueio_administrativo, false) AND NOT COALESCE(b.cadastro_inativo, false) AND NOT COALESCE(b.free_encerrado_definitivo, false) AND b.liberado IS TRUE AND (b.nivel_acesso = 'FREE'::text AND (b.free_ciclo_fim >= b.hoje OR b.validade_free >= b.hoje) OR b.simbolico AND (b.nivel_acesso = ANY (ARRAY['PRO_ATIVO'::text, 'PRO_CARENCIA'::text])) AND b.validade_fim >= b.hoje) THEN 'TESTE_FREE'::text
                    ELSE 'AGUARDANDO_ADESAO'::text
                END AS categoria
           FROM base b
        )
 SELECT id,
    "left"(id::text, 8) AS codigo,
        CASE
            WHEN nome IS NOT NULL AND strpos(nome, '@'::text) = 0 THEN NULLIF("left"(TRIM(BOTH FROM nome), 120), ''::text)
            ELSE NULL::text
        END AS nome,
    (criado_em AT TIME ZONE 'America/Sao_Paulo'::text)::date AS cadastro,
    categoria,
        CASE categoria
            WHEN 'PARCERIA'::text THEN 'Ativo da parceria'::text
            WHEN 'JA_ATIVOS'::text THEN
            CASE
                WHEN adesao_antiga THEN 'Já ativo - adesão anterior registrada'::text
                ELSE 'Já ativo - pagamento anterior registrado (revisar adesão)'::text
            END
            WHEN 'TESTE_FREE'::text THEN 'Em teste FREE / cortesia'::text
            ELSE 'Aguardando adesão'::text
        END AS situacao,
        CASE
            WHEN categoria = 'JA_ATIVOS'::text THEN 'Sem bonificação; histórico anterior sujeito a revisão'::text
            WHEN categoria = 'PARCERIA'::text THEN CASE WHEN EXISTS (
 SELECT 1 FROM mrg_parceria_v1.recebimentos r WHERE r.perfil_id=class.id AND r.ativacao AND r.upgrade_elite AND r.estornado_em IS NULL
 ) THEN 'Elegível - upgrade PRO para Elite (adesão já paga)'::text ELSE 'Elegível - adesão confirmada'::text END
            ELSE 'Potencial - somente após primeira adesão real confirmada'::text
        END AS elegibilidade,
        CASE
            WHEN COALESCE(bloqueio_administrativo, false) OR COALESCE(cadastro_inativo, false) THEN 'Inativo'::text
            WHEN nivel_acesso = 'PRO_ATIVO'::text AND validade_fim >= hoje THEN CASE WHEN (
 SELECT pp.plano FROM mrg_parceria_v1.planos_pagamentos_v1 pp JOIN public.historico_financeiro h ON h.id=pp.historico_id WHERE h.perfil_id=class.id ORDER BY h.id DESC LIMIT 1
 ) = 'ELITE' THEN 'Elite vigente'::text ELSE 'PRO vigente'::text END
            WHEN nivel_acesso = 'PRO_CARENCIA'::text THEN 'Em carência'::text
            WHEN categoria = 'TESTE_FREE'::text THEN 'Teste vigente'::text
            ELSE 'Sem PRO vigente'::text
        END AS acesso_atual,
        CASE
            WHEN categoria = 'TESTE_FREE'::text THEN COALESCE((cortesia_fim AT TIME ZONE 'America/Sao_Paulo'::text)::date,
            CASE
                WHEN nivel_acesso = 'FREE'::text THEN GREATEST(free_ciclo_fim, validade_free)
                ELSE validade_fim
            END)
            ELSE NULL::date
        END AS teste_ate,
    categoria = 'JA_ATIVOS'::text AND NOT adesao_antiga AS revisao_adesao
   FROM class;
CREATE FUNCTION public.admin_mrg_registrar_pagamento_plano_v1(
 p_perfil_id uuid,p_valor_mensalidade numeric,p_valor_inscricao numeric,p_valor_total numeric,
 p_data_pagamento date,p_validade_fim date,p_observacao text,p_plano text,
 p_real boolean,p_recebedor text,p_referencia text,p_primeira boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_p public.perfis%ROWTYPE; v_anterior text; v_tipo text; v_hoje date:=(now() AT TIME ZONE 'America/Sao_Paulo')::date;
 v_ativo boolean; v_vinculado boolean; v_simbolico boolean; v_observacao text;
 v_r jsonb; v_part jsonb; v_hid bigint; v_ref text; v_ini timestamptz; v_fim timestamptz;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=auth.uid() AND lower(u.email)='maiconrodrigoguth@gmail.com') THEN
 RAISE EXCEPTION 'Somente administrador' USING ERRCODE='42501';END IF;
 IF p_plano IS NULL OR p_plano NOT IN ('PRO','ELITE') OR p_valor_mensalidade IS NULL OR p_valor_inscricao IS NULL OR p_valor_total IS NULL
 OR p_valor_mensalidade<0 OR p_valor_inscricao<0 OR p_valor_total<=0 OR p_valor_total<>p_valor_mensalidade+p_valor_inscricao
 OR p_valor_total<>round(p_valor_total,2) OR p_valor_mensalidade<>round(p_valor_mensalidade,2) OR p_valor_inscricao<>round(p_valor_inscricao,2)
 OR p_data_pagamento IS NULL OR p_data_pagamento>v_hoje OR p_validade_fim IS NULL OR p_validade_fim<p_data_pagamento THEN
 RAISE EXCEPTION 'Valores, plano ou datas inválidos';END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(7261202607);
 SELECT * INTO STRICT v_p FROM public.perfis WHERE id=p_perfil_id FOR UPDATE;
 SELECT pp.plano INTO v_anterior FROM mrg_parceria_v1.planos_pagamentos_v1 pp JOIN public.historico_financeiro h ON h.id=pp.historico_id WHERE h.perfil_id=p_perfil_id ORDER BY h.id DESC LIMIT 1;
 v_anterior:=coalesce(v_anterior,'PRO');
 v_ativo:=v_p.liberado IS TRUE AND NOT coalesce(v_p.bloqueio_administrativo,false)
 AND coalesce(v_p.pro_ultimo_vencimento,v_p.validade_fim)>=v_hoje
 AND coalesce(v_p.pro_ultimo_vencimento,v_p.validade_fim)>=p_data_pagamento
 AND EXISTS(SELECT 1 FROM public.historico_financeiro h WHERE h.perfil_id=p_perfil_id AND h.acao='PAGO' AND coalesce(h.valor_total,h.valor,0)>0.10 AND h.data_pagamento<=p_data_pagamento);
 v_vinculado:=EXISTS(SELECT 1 FROM mrg_parceria_v1.recebimentos r WHERE r.perfil_id=p_perfil_id AND r.ativacao AND r.estornado_em IS NULL AND r.data_pagamento<=p_data_pagamento);
 v_simbolico:=p_valor_total IN (0.01,0.10);
 IF p_plano='ELITE' AND (v_simbolico OR p_valor_mensalidade<=0) THEN RAISE EXCEPTION 'Assinatura Elite exige mensalidade real';END IF;
 IF p_plano='ELITE' AND v_anterior='PRO' AND coalesce(v_ativo,false) THEN
  IF p_valor_inscricao<>0 OR p_valor_mensalidade<>350 OR p_valor_total<>350 THEN RAISE EXCEPTION 'Upgrade PRO para Elite: adesão R$ 0 e mensalidade R$ 350';END IF;
  IF p_validade_fim<coalesce(v_p.pro_ultimo_vencimento,v_p.validade_fim) THEN RAISE EXCEPTION 'O upgrade não pode reduzir a validade já paga';END IF;
  IF p_data_pagamento<date '2026-12-07' THEN RAISE EXCEPTION 'Data anterior ao início da parceria';END IF;
  v_tipo:='UPGRADE_ELITE';
 ELSIF p_plano='ELITE' AND v_anterior='PRO' AND p_valor_inscricao=0 THEN
  RAISE EXCEPTION 'Upgrade sem adesão exige PRO pago e vigente; revise a situação deste associado';
 ELSIF p_valor_inscricao>0 THEN
  v_tipo:=CASE WHEN EXISTS(SELECT 1 FROM public.historico_financeiro h WHERE h.perfil_id=p_perfil_id AND h.acao='PAGO' AND coalesce(h.valor_inscricao,0)>0 AND coalesce(h.valor_total,h.valor,0)>0.10) THEN 'REINSCRICAO' ELSE 'ADESAO' END;
 ELSE v_tipo:='RENOVACAO';
 END IF;
 IF NOT v_simbolico AND (v_tipo='UPGRADE_ELITE' OR (v_vinculado AND p_valor_mensalidade>0 AND p_valor_inscricao=0)) AND p_real IS DISTINCT FROM true THEN
  RAISE EXCEPTION 'Confirme o recebimento real para apuração automática da parceria';END IF;
 IF NOT v_simbolico AND p_real IS TRUE THEN
  v_ref:=lower(trim(coalesce(p_referencia,'')));
  IF length(v_ref)<3 OR length(v_ref)>200 OR p_recebedor IS NULL OR p_recebedor NOT IN ('MRG','LEANDRO') THEN RAISE EXCEPTION 'Informe recebedor e referência única do pagamento';END IF;
  IF EXISTS(SELECT 1 FROM mrg_parceria_v1.recebimentos WHERE referencia=v_ref) THEN RAISE EXCEPTION 'Referência financeira já registrada; nenhum novo pagamento foi lançado';END IF;
 END IF;
 v_observacao:=CASE WHEN v_simbolico THEN p_observacao ELSE concat_ws(' | ',
  CASE v_tipo WHEN 'UPGRADE_ELITE' THEN 'UPGRADE PRO → ELITE — adesão já paga (R$ 0)' WHEN 'ADESAO' THEN 'ADESÃO — PLANO '||p_plano WHEN 'REINSCRICAO' THEN 'REINSCRIÇÃO — PLANO '||p_plano ELSE 'RENOVAÇÃO — PLANO '||p_plano END,
  nullif(trim(coalesce(p_observacao,'')),''))
 END;
 v_r:=public.admin_mrg_registrar_pagamento_manual_com_p4(p_perfil_id,p_valor_mensalidade,p_valor_inscricao,p_valor_total,p_data_pagamento,p_validade_fim,v_observacao,false);
 v_hid:=(v_r->>'historico_id')::bigint;
 IF v_hid IS NULL THEN RAISE EXCEPTION 'Pagamento sem identificador';END IF;
 IF NOT v_simbolico THEN
  INSERT INTO mrg_parceria_v1.planos_pagamentos_v1(historico_id,plano,tipo) VALUES(v_hid,p_plano,v_tipo);
  IF p_plano='ELITE' THEN
   -- A assinatura tem prazo próprio vinculado à mesma validade/carência PRO; não mexe na chave da P4 ou permissões de piloto.
   v_ini:=p_data_pagamento::timestamp AT TIME ZONE 'America/Sao_Paulo';
   v_fim:=((coalesce((v_r->>'carencia_ate')::date,p_validade_fim)+1)::timestamp AT TIME ZONE 'America/Sao_Paulo');
   UPDATE public.mrg_elite_acessos_milionaria SET status='REVOGADO',atualizado_em=now()
    WHERE usuario_id=p_perfil_id AND tipo='ASSINATURA' AND status IN ('ATIVO','AGENDADO');
   INSERT INTO public.mrg_elite_acessos_milionaria(usuario_id,tipo,inicio_em,fim_em,status,observacao_admin,criado_por)
    VALUES(p_perfil_id,'ASSINATURA',v_ini,v_fim,CASE WHEN v_fim<=now() THEN 'ENCERRADO' ELSE 'ATIVO' END,v_observacao,auth.uid());
   UPDATE public.perfis SET elite_milionaria_inicio=v_ini,elite_milionaria_fim=v_fim,elite_milionaria_tipo='ASSINATURA',
    elite_milionaria_liberado_por=auth.uid(),elite_milionaria_observacao=v_observacao WHERE id=p_perfil_id;
  ELSIF v_anterior='ELITE' THEN
   UPDATE public.mrg_elite_acessos_milionaria SET status='REVOGADO',atualizado_em=now()
    WHERE usuario_id=p_perfil_id AND tipo='ASSINATURA' AND status IN ('ATIVO','AGENDADO');
   UPDATE public.perfis SET elite_milionaria_inicio=NULL,elite_milionaria_fim=NULL,elite_milionaria_tipo=NULL,
    elite_milionaria_liberado_por=auth.uid(),elite_milionaria_observacao='Migração para PRO'
    WHERE id=p_perfil_id AND elite_milionaria_tipo='ASSINATURA';
  END IF;
  IF p_real IS TRUE THEN
   v_part:=public.mrg_parceria_v1('registrar_recebimento_adm',jsonb_build_object('id',v_hid,'referencia',v_ref,'recebedor',p_recebedor,'real',true,'primeira',coalesce(p_primeira,false)));
   IF (v_tipo='UPGRADE_ELITE' OR (v_vinculado AND p_valor_mensalidade>0 AND p_valor_inscricao=0)) AND v_part->>'status' IS DISTINCT FROM 'APURADO' THEN
    RAISE EXCEPTION 'Não foi possível apurar a parceria (%); pagamento desfeito',coalesce(v_part->>'status','sem confirmação');END IF;
  END IF;
 END IF;
 RETURN v_r||jsonb_build_object('plano',p_plano,'tipo_pagamento',CASE WHEN v_simbolico THEN 'SIMBOLICO' ELSE v_tipo END,
 'parceria',coalesce(v_part,jsonb_build_object('status',CASE WHEN v_simbolico THEN 'SIMBOLICO' ELSE 'NAO_CONFIRMADO' END)));
END;
$$;
REVOKE ALL ON FUNCTION public.admin_mrg_registrar_pagamento_plano_v1(uuid,numeric,numeric,numeric,date,date,text,text,boolean,text,text,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mrg_registrar_pagamento_plano_v1(uuid,numeric,numeric,numeric,date,date,text,text,boolean,text,text,boolean) TO authenticated;
