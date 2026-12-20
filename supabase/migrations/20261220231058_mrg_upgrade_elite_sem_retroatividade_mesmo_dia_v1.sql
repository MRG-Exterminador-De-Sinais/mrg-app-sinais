-- Upgrade não autoriza pagamentos PRO anteriores, inclusive no mesmo dia.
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
   elsif not v_upgrade and not exists(select 1 from mrg_parceria_v1.recebimentos r where r.perfil_id=v_hist.perfil_id and r.ativacao and r.estornado_em is null and r.data_pagamento<=v_hist.data_pagamento and (not r.upgrade_elite or r.data_pagamento<v_hist.data_pagamento or r.historico_id<v_hist.id)) then return jsonb_build_object('ok',true,'status','SEM_VINCULO');end if;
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
   select historico_id into v_ativacao_id from mrg_parceria_v1.recebimentos where perfil_id=v_hist.perfil_id and ativacao and estornado_em is null and data_pagamento<=v_hist.data_pagamento and (not upgrade_elite or data_pagamento<v_hist.data_pagamento or historico_id<v_hist.id);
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
       exists(select 1 from mrg_parceria_v1.recebimentos r where r.perfil_id=h.perfil_id and r.ativacao and r.estornado_em is null and r.data_pagamento<=h.data_pagamento and (not r.upgrade_elite or r.data_pagamento<h.data_pagamento or r.historico_id<h.id)) ativado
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
