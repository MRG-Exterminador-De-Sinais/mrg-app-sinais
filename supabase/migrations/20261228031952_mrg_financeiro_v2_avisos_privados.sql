-- Rascunho de migração financeira aditiva; não executar diretamente sem homologação.
-- Valores em centavos; histórico antigo permanece intocado.
create table mrg_parceria_v1.tarifas_financeiro_v2 (
 id boolean primary key default true check(id),
 pro_cent bigint not null check(pro_cent>0),
 elite_cent bigint not null check(elite_cent>=35000),
 adesao_cent bigint not null check(adesao_cent>0),
 versao bigint not null default 1,
 pix_tipo text check(pix_tipo in ('CPF','CNPJ','EMAIL','TELEFONE','ALEATORIA')),
 pix_chave text,
 alterado_em timestamptz not null default now(),
 alterado_por uuid
);
insert into mrg_parceria_v1.tarifas_financeiro_v2(id,pro_cent,elite_cent,adesao_cent) values(true,20000,35000,28000);
create table mrg_parceria_v1.declaracoes_financeiro_v2(
 id bigint generated always as identity primary key,
 criado_por uuid not null, criado_em timestamptz not null default now(),
 nome text not null, email text not null, pago_em date not null,
 tipo text not null check(tipo in ('ADESAO','RENOVACAO','REINSCRICAO','UPGRADE_ELITE','MENTORIA')),
 plano text not null check(plano in ('PRO','ELITE','MENTORIA')),
 recebedor text not null check(recebedor in ('MRG','LEANDRO')),
 tarifa_versao bigint not null, mensal_incluso_cent bigint not null default 0, adesao_base bigint not null, mensal_base bigint not null,
 desconto_adesao numeric not null, desconto_mensal numeric not null,
 adesao_cent bigint not null, mensal_cent bigint not null,
 parte_leandro bigint not null, parte_mrg bigint not null,
 referencia text not null unique, comprovante text, mime text,
 status text not null default 'PENDENTE' check(status in ('PENDENTE','APROVADO','RECUSADO','VINCULADO')),
 perfil_id uuid, historico_id bigint unique, mentoria_id bigint unique, observacao text,
 aprovado_por uuid, aprovado_em timestamptz, vinculado_em timestamptz,
 check(parte_leandro+parte_mrg=adesao_cent+mensal_cent)
);
create table mrg_parceria_v1.repasses_financeiro_v2(
 id bigint generated always as identity primary key,
 declaracao_id bigint not null references mrg_parceria_v1.declaracoes_financeiro_v2(id),
 criado_por uuid not null, criado_em timestamptz not null default now(),
 valor_cent bigint not null check(valor_cent>0), data_repasse date not null,
 referencia text not null unique, comprovante text not null, mime text not null,
 confirmado_por uuid, confirmado_em timestamptz, contabilizado_em timestamptz
);
alter table mrg_parceria_v1.tarifas_financeiro_v2 enable row level security;
alter table mrg_parceria_v1.declaracoes_financeiro_v2 enable row level security;
alter table mrg_parceria_v1.repasses_financeiro_v2 enable row level security;
revoke all on mrg_parceria_v1.tarifas_financeiro_v2,mrg_parceria_v1.declaracoes_financeiro_v2,mrg_parceria_v1.repasses_financeiro_v2 from public,anon,authenticated;
-- O valor mínimo de upgrade é R$350. A tarifa selecionada é validada na declaração;
-- o valor histórico é congelado, portanto não depende de tarifa futura.
alter table mrg_parceria_v1.recebimentos drop constraint recebimentos_check1;
alter table mrg_parceria_v1.recebimentos add constraint recebimentos_check1 check(
 (ativacao and ativacao_id is null and ((adesao_cent>0 and not upgrade_elite) or (upgrade_elite and adesao_cent=0 and mensal_cent>=35000)))
 or (not ativacao and adesao_cent=0 and mensal_cent>0 and ativacao_id is not null and (not upgrade_elite or mensal_cent>=35000))
);
alter table mrg_parceria_v1.planos_pagamentos_v1 drop constraint planos_pagamentos_v1_tipo_check;
alter table mrg_parceria_v1.planos_pagamentos_v1 add constraint planos_pagamentos_v1_tipo_check check(tipo in ('ADESAO','REINSCRICAO','RENOVACAO','UPGRADE_ELITE','MENTORIA'));
create function mrg_parceria_v1.financeiro_prova_v2(p jsonb, obrigatoria boolean)
returns boolean language sql immutable set search_path='' as $$
 select case when nullif(p->>'comprovante','') is null then not obrigatoria
 else length(p->>'comprovante') between 4 and 933336
 and coalesce(p->>'mime','') in ('application/pdf','image/png','image/jpeg','image/webp')
 and (p->>'comprovante') ~ '^[A-Za-z0-9+/]+={0,2}$' end
$$;
-- Somente chamado via RPC antiga com autenticação, também revalidada aqui.
create function mrg_parceria_v1.financeiro_operar_v2(a text,d jsonb,u uuid)
returns jsonb language plpgsql set search_path='' as $$
declare
 adm boolean; parceiro boolean; c mrg_parceria_v1.tarifas_financeiro_v2%rowtype;
 x mrg_parceria_v1.declaracoes_financeiro_v2%rowtype;
 t mrg_parceria_v1.repasses_financeiro_v2%rowtype;
 dt date; h date:=(now() at time zone 'America/Sao_Paulo')::date;
 p text; k text; rec text; ref text; em text; nm text; c_a bigint; c_m bigint; v_a bigint; v_m bigint;
 da numeric; dm numeric; v bigint; le bigint; mr bigint; perfil uuid; r jsonb; ligado boolean; mid bigint; hid bigint; validade date;
begin
 if u is null or u is distinct from auth.uid() then raise exception 'Acesso restrito';end if;
 select exists(select 1 from auth.users where id=u and lower(email)='maiconrodrigoguth@gmail.com') into adm;
 select exists(select 1 from mrg_parceria_v1.acesso where usuario=u and ativo) into parceiro;
 if not(adm or parceiro) then raise exception 'Acesso restrito';end if;
 if a not in ('financeiro_visao_v2','financeiro_prova_v2','financeiro_tarifas_leitura_v2') then perform pg_catalog.pg_advisory_xact_lock(7261202607);end if;
 select * into strict c from mrg_parceria_v1.tarifas_financeiro_v2 where id;
 if a='financeiro_adm_registrar_v2' then
   if not adm then raise exception 'Somente administrador';end if;
   r:=mrg_parceria_v1.financeiro_operar_v2('financeiro_declarar_v2',d,u);
   perform mrg_parceria_v1.financeiro_operar_v2('financeiro_aprovar_v2',jsonb_build_object('id',r->>'id'),u);
   perform mrg_parceria_v1.financeiro_operar_v2('financeiro_vincular_v2',jsonb_build_object('id',r->>'id','perfil_email',lower(trim(d->>'email'))),u);
   return r;
 end if;
 if a='financeiro_tarifas_leitura_v2' then return jsonb_build_object('tarifas',to_jsonb(c)-'alterado_por'-'pix_chave','mentoria_cent',(select preco from mrg_mentoria_priv.config where id));end if;
 if a='financeiro_visao_v2' then
   return jsonb_build_object('tarifas',to_jsonb(c)-'alterado_por','mentoria_cent',(select preco from mrg_mentoria_priv.config where id),
   'vendas',(select coalesce(jsonb_agg(to_jsonb(y)-'comprovante'-'mime' order by y.id desc),'[]') from (select *,comprovante is not null tem_comprovante from mrg_parceria_v1.declaracoes_financeiro_v2 where adm or criado_por=u order by (status in ('PENDENTE','APROVADO')) desc,id desc limit 200)y),
   'repasses',(select coalesce(jsonb_agg(to_jsonb(y)-'comprovante'-'mime' order by y.id desc),'[]') from (select r.* from mrg_parceria_v1.repasses_financeiro_v2 r join mrg_parceria_v1.declaracoes_financeiro_v2 s on s.id=r.declaracao_id where adm or s.criado_por=u order by r.id desc limit 200)y));
 elsif a='financeiro_tarifas_v2' then
   if not adm then raise exception 'Somente administrador';end if;
   if (d->>'pro_cent')::bigint not between 1 and 100000000 or (d->>'elite_cent')::bigint not between 35000 and 100000000 or (d->>'adesao_cent')::bigint not between 1 and 100000000 or (d->>'mentoria_cent')::bigint not between 1 and 100000000 then raise exception 'Tarifas inválidas';end if;
   update mrg_parceria_v1.tarifas_financeiro_v2 set pro_cent=(d->>'pro_cent')::bigint,elite_cent=(d->>'elite_cent')::bigint,adesao_cent=(d->>'adesao_cent')::bigint,versao=versao+1,alterado_por=u,alterado_em=now() where id;
   perform mrg_mentoria_priv.operar('mentoria_preco',jsonb_build_object('valor',(d->>'mentoria_cent')::bigint),u);
   return jsonb_build_object('ok',true);
 elsif a='financeiro_pix_v2' then
   if not adm then raise exception 'Somente administrador';end if;
   if coalesce(d->>'tipo','') not in ('CPF','CNPJ','EMAIL','TELEFONE','ALEATORIA') or length(trim(coalesce(d->>'chave',''))) not between 3 and 150 then raise exception 'Chave inválida';end if;
   update mrg_parceria_v1.tarifas_financeiro_v2 set pix_tipo=d->>'tipo',pix_chave=trim(d->>'chave'),alterado_por=u,alterado_em=now() where id;
   return jsonb_build_object('ok',true);
 elsif a='financeiro_declarar_v2' then
   p:=d->>'plano';k:=d->>'tipo';rec:=d->>'recebedor';dt:=(d->>'data')::date;ref:=lower(trim(coalesce(d->>'referencia','')));
   nm:=trim(coalesce(d->>'nome',''));em:=lower(trim(coalesce(d->>'email','')));
   da:=(d->>'desconto_adesao')::numeric;dm:=(d->>'desconto_mensal')::numeric;
   if p is null or p not in ('PRO','ELITE','MENTORIA') or k is null or k not in ('ADESAO','RENOVACAO','REINSCRICAO','UPGRADE_ELITE','MENTORIA') or rec is null or rec not in ('MRG','LEANDRO') or dt is null or dt>h or dt<date '2026-12-07' or length(ref) not between 3 and 140 or length(nm) not between 2 and 150 or em !~ '^[^@ ]+@[^@ ]+\.[^@ ]+$' or d->>'real' is distinct from 'true' then raise exception 'Confira escolhas, recebimento, contato, data e referência';end if;
   if da is null or dm is null or da not between 0 and 99.99 or dm not between 0 and 99.99 or da<>round(da,2) or dm<>round(dm,2) then raise exception 'Descontos devem ser informados de 0 até 99,99%%. Cortesia integral usa o fluxo existente';end if;
   if (d->>'versao')::bigint is distinct from c.versao then raise exception 'Tarifas alteradas: atualize e confira o valor';end if;
   if exists(select 1 from mrg_parceria_v1.recebimentos where referencia=ref) or exists(select 1 from mrg_mentoria_priv.adesoes where referencia=ref) then raise exception 'Referência já registrada';end if;
   if p='MENTORIA' then
     if k<>'MENTORIA' or rec<>'LEANDRO' or dm<>0 then raise exception 'Mentoria é pacote único recebido pelo Leandro';end if;
     select preco into c_a from mrg_mentoria_priv.config where id;c_m:=0;
   else
     if k='MENTORIA' or (k='UPGRADE_ELITE' and (p<>'ELITE' or da<>0 or dm<>0)) then raise exception 'Escolha válida de plano e operação; upgrade Elite sem desconto';end if;
     c_a:=case when k in ('ADESAO','REINSCRICAO') then c.adesao_cent else 0 end;c_m:=case when p='PRO' then c.pro_cent else c.elite_cent end;
     if c_a=0 and da<>0 then raise exception 'Sem adesão nesta operação';end if;
   end if;
   v_a:=round(c_a*(100-da)/100);v_m:=round(c_m*(100-dm)/100);v:=v_a+v_m;
   if (p='MENTORIA' and v<c.elite_cent) or v<=10 or (c_a>0 and v_a=0) or (c_m>0 and v_m=0) or (d->>'recebido_cent')::bigint is distinct from v then raise exception 'Valor efetivo deve coincidir com o total calculado';end if;
   -- Renovação/reinscrição fora da parceria não cria novo vínculo de bônus.
   select id into perfil from public.perfis where lower(email)=em limit 1;
   ligado:=perfil is not null and exists(select 1 from mrg_parceria_v1.recebimentos where perfil_id=perfil and ativacao and estornado_em is null and data_pagamento<=dt);
   le:=case when p='MENTORIA' then v-round(v*0.30) when k='ADESAO' or k='UPGRADE_ELITE' or (k='RENOVACAO' and ligado) then round(v_a*0.30)+round(v_m*0.30) else 0 end;mr:=v-le;
   if not mrg_parceria_v1.financeiro_prova_v2(d,not adm) then raise exception 'Anexe comprovante válido (até 700 KB)';end if;
   insert into mrg_parceria_v1.declaracoes_financeiro_v2(criado_por,nome,email,pago_em,tipo,plano,recebedor,tarifa_versao,mensal_incluso_cent,adesao_base,mensal_base,desconto_adesao,desconto_mensal,adesao_cent,mensal_cent,parte_leandro,parte_mrg,referencia,comprovante,mime,observacao)
   values(u,nm,em,dt,k,p,rec,c.versao,case when p='MENTORIA' then c.elite_cent else 0 end,c_a,c_m,da,dm,v_a,v_m,le,mr,ref,nullif(d->>'comprovante',''),nullif(d->>'mime',''),left(d->>'observacao',500)) returning * into x;
   return jsonb_build_object('ok',true,'id',x.id);
 elsif a='financeiro_repasse_v2' then
   if adm or not parceiro then raise exception 'Somente o parceiro declara envio';end if;
   select * into strict x from mrg_parceria_v1.declaracoes_financeiro_v2 where id=(d->>'id')::bigint and criado_por=u for update;
   v:=(d->>'valor_cent')::bigint;dt:=(d->>'data')::date;ref:=lower(trim(coalesce(d->>'referencia','')));
   if x.recebedor<>'LEANDRO' or x.status='RECUSADO' or v is null or v<=0 or dt is null or dt<x.pago_em or dt>h or length(ref) not between 3 and 140 or d->>'real' is distinct from 'true' or not mrg_parceria_v1.financeiro_prova_v2(d,true) then raise exception 'Confira repasse efetivo e comprovante';end if;
   if v+(select coalesce(sum(valor_cent),0) from mrg_parceria_v1.repasses_financeiro_v2 where declaracao_id=x.id)>x.parte_mrg then raise exception 'Repasse superior ao pendente';end if;
   if exists(select 1 from mrg_parceria_v1.repasses where referencia=ref) or exists(select 1 from mrg_mentoria_priv.acertos where referencia=ref) then raise exception 'Repasse já registrado';end if;
   insert into mrg_parceria_v1.repasses_financeiro_v2(declaracao_id,criado_por,valor_cent,data_repasse,referencia,comprovante,mime) values(x.id,u,v,dt,ref,d->>'comprovante',d->>'mime');
   return jsonb_build_object('ok',true);
 elsif a='financeiro_prova_v2' then
   if d->>'tipo'='REPASSE' then
     select r.* into strict t from mrg_parceria_v1.repasses_financeiro_v2 r join mrg_parceria_v1.declaracoes_financeiro_v2 s on s.id=r.declaracao_id where r.id=(d->>'id')::bigint and (adm or s.criado_por=u);
     return jsonb_build_object('comprovante',t.comprovante,'mime',t.mime);
   end if;
   select * into strict x from mrg_parceria_v1.declaracoes_financeiro_v2 where id=(d->>'id')::bigint and (adm or criado_por=u);
   return jsonb_build_object('comprovante',x.comprovante,'mime',x.mime);
 end if;
 if not adm then raise exception 'Somente administrador';end if;
 if a='financeiro_confirmar_repasse_v2' then
   select * into strict t from mrg_parceria_v1.repasses_financeiro_v2 where id=(d->>'id')::bigint for update;
   select * into strict x from mrg_parceria_v1.declaracoes_financeiro_v2 where id=t.declaracao_id for update;
   if x.status='RECUSADO' or d->>'real' is distinct from 'true' then raise exception 'Confirme o repasse recebido';end if;
   update mrg_parceria_v1.repasses_financeiro_v2 set confirmado_por=coalesce(confirmado_por,u),confirmado_em=coalesce(confirmado_em,now()) where id=t.id;
 elsif a in ('financeiro_aprovar_v2','financeiro_recusar_v2','financeiro_vincular_v2') then
   select * into strict x from mrg_parceria_v1.declaracoes_financeiro_v2 where id=(d->>'id')::bigint for update;
   if a='financeiro_aprovar_v2' then
     if x.status<>'PENDENTE' then raise exception 'Declaração já decidida';end if;
     update mrg_parceria_v1.declaracoes_financeiro_v2 set status='APROVADO',aprovado_por=u,aprovado_em=now() where id=x.id;
     return jsonb_build_object('ok',true);
   elsif a='financeiro_recusar_v2' then
     if x.status<>'PENDENTE' or exists(select 1 from mrg_parceria_v1.repasses_financeiro_v2 where declaracao_id=x.id) then raise exception 'Declaração já decidida ou com repasse: revise antes';end if;
     update mrg_parceria_v1.declaracoes_financeiro_v2 set status='RECUSADO' where id=x.id;
     return jsonb_build_object('ok',true);
   end if;
   if x.status='VINCULADO' then return jsonb_build_object('ok',true,'ja_vinculado',true);end if;
   if x.status<>'APROVADO' then raise exception 'Aprove primeiro o pagamento e seus descontos';end if;
   select id into strict perfil from public.perfis where lower(email)=x.email;
   if (d->>'perfil_email') is distinct from x.email then raise exception 'Confirme o e-mail do cadastro';end if;
   if exists(select 1 from public.historico_financeiro hf where hf.perfil_id=perfil and hf.acao='PAGO' and hf.data_pagamento=x.pago_em and coalesce(hf.valor_total,hf.valor,0)=(x.adesao_cent+x.mensal_cent)::numeric/100) then raise exception 'Já existe pagamento desse valor nessa data; confira o histórico antes de vincular';end if;
   if x.plano='MENTORIA' then
     if x.recebedor<>'LEANDRO' then raise exception 'Mentoria recebida pelo Leandro';end if;
     -- O pacote inclui o mês ELITE. Registra uma única receita no histórico
     -- e usa a tabela de mentoria existente para a divisão invertida, sem bônus normal.
     select greatest(x.pago_em+30,coalesce(pro_ultimo_vencimento,validade_fim,x.pago_em+30)) into validade from public.perfis where id=perfil for update;
     r:=public.admin_mrg_registrar_pagamento_manual_com_p4(perfil,x.mensal_incluso_cent::numeric/100,(x.adesao_cent+x.mensal_cent-x.mensal_incluso_cent)::numeric/100,(x.adesao_cent+x.mensal_cent)::numeric/100,x.pago_em,validade,concat_ws(' | ','PACOTE MENTORIA PRO ELITE — mês incluso; 70% Leandro, 30% MRG; sem bonificação normal','Declaração #'||x.id,nullif(x.observacao,'')),false);
     hid:=(r->>'historico_id')::bigint;
     if hid is null then raise exception 'Não foi possível registrar pagamento do pacote';end if;
     insert into mrg_parceria_v1.planos_pagamentos_v1(historico_id,plano,tipo) values(hid,'ELITE','MENTORIA');
     insert into mrg_parceria_v1.revisoes(historico_id,motivo,revisado_por) values(hid,'Pacote de mentoria contabilizado na divisão própria 70/30',u);
     r:=mrg_mentoria_priv.operar('mentoria_adesao',jsonb_build_object('perfil',perfil,'valor',x.adesao_cent+x.mensal_cent,'data',x.pago_em,'referencia',x.referencia,'confirmado',true,'acerto','PENDENTE'),u);
     mid:=(r->>'id')::bigint;
     if mid is null then raise exception 'Não foi possível vincular mentoria';end if;
     update mrg_parceria_v1.declaracoes_financeiro_v2 set status='VINCULADO',perfil_id=perfil,historico_id=hid,mentoria_id=mid,vinculado_em=now() where id=x.id returning * into x;
   else
     r:=public.admin_mrg_registrar_pagamento_plano_v1(perfil,x.mensal_cent::numeric/100,x.adesao_cent::numeric/100,(x.mensal_cent+x.adesao_cent)::numeric/100,x.pago_em,x.pago_em+30,concat_ws(' | ','Declaração financeira #'||x.id,nullif(x.observacao,'')),x.plano,true,x.recebedor,x.referencia,x.tipo='ADESAO');
     if r->>'tipo_pagamento' is distinct from x.tipo then raise exception 'O histórico não corresponde ao tipo escolhido; nenhum lançamento efetuado';end if;
     if x.parte_leandro>0 and r->'parceria'->>'status' is distinct from 'APURADO' then raise exception 'Vínculo de bonificação não confirmado; revise o cadastro';end if;
     if x.parte_leandro=0 and r->'parceria'->>'status'='APURADO' then raise exception 'Elegibilidade mudou; revise antes do lançamento';end if;
     update mrg_parceria_v1.declaracoes_financeiro_v2 set status='VINCULADO',perfil_id=perfil,historico_id=(r->>'historico_id')::bigint,vinculado_em=now() where id=x.id returning * into x;
   end if;
 else raise exception 'Ação desconhecida';end if;
 -- Confirmar repasse antes do cadastro não altera saldo: contabilização só após vínculo.
 if x.status='VINCULADO' then
   for t in select * from mrg_parceria_v1.repasses_financeiro_v2 where declaracao_id=x.id and confirmado_em is not null and contabilizado_em is null for update loop
     if x.mentoria_id is not null then
       perform mrg_mentoria_priv.operar('mentoria_repasse',jsonb_build_object('id',x.mentoria_id,'valor',t.valor_cent,'referencia',t.referencia,'confirmado',true),u);
     elsif x.parte_leandro>0 then
       perform public.mrg_parceria_v1('repasse',jsonb_build_object('data',t.data_repasse,'centavos',t.valor_cent,'direcao','LEANDRO_MRG','referencia',t.referencia,'nota','Declaração #'||x.id,'comprovante',t.comprovante,'mime',t.mime,'real',true));
     end if;
     -- Fora da parceria, o comprovante e o acerto ficam neste registro, sem inflar saldo de bônus.
     update mrg_parceria_v1.repasses_financeiro_v2 set contabilizado_em=now() where id=t.id;
   end loop;
 end if;
 return jsonb_build_object('ok',true);
end;
$$;
revoke all on function mrg_parceria_v1.financeiro_operar_v2(text,jsonb,uuid) from public,anon,authenticated;
revoke all on function mrg_parceria_v1.financeiro_prova_v2(jsonb,boolean) from public,anon,authenticated;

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
 if left(p_acao,11)='financeiro_' then return mrg_parceria_v1.financeiro_operar_v2(p_acao,p_dados,u); end if;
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
   if exists(select 1 from mrg_parceria_v1.planos_pagamentos_v1 where historico_id=v_id and tipo='MENTORIA') then return jsonb_build_object('ok',true,'status','MENTORIA_SEPARADA');end if;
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
   if exists(select 1 from mrg_parceria_v1.planos_pagamentos_v1 where historico_id=v_id and tipo='MENTORIA') then raise exception 'Pacote de mentoria usa a divisão própria';end if;
   if exists(select 1 from mrg_parceria_v1.revisoes where historico_id=v_id) then raise exception 'Reabra a revisao antes de confirmar'; end if;
   if coalesce(v_hist.valor_inscricao,0)<0 or coalesce(v_hist.valor_mensalidade,0)<0 or coalesce(v_hist.valor_total,v_hist.valor,0)<>coalesce(v_hist.valor_inscricao,0)+coalesce(v_hist.valor_mensalidade,0) or coalesce(v_hist.valor_total,v_hist.valor,0)<=0 or coalesce(v_hist.valor_total,v_hist.valor,0)<>round(coalesce(v_hist.valor_total,v_hist.valor,0),2) or coalesce(v_hist.valor_inscricao,0)<>round(coalesce(v_hist.valor_inscricao,0),2) or coalesce(v_hist.valor_mensalidade,0)<>round(coalesce(v_hist.valor_mensalidade,0),2) then raise exception 'Composicao financeira inconsistente: revisar'; end if;
   v_adesao:=round(coalesce(v_hist.valor_inscricao,0)*100); v_mensal:=round(coalesce(v_hist.valor_mensalidade,0)*100);
   select exists(select 1 from mrg_parceria_v1.planos_pagamentos_v1 pp where pp.historico_id=v_id and pp.plano='ELITE' and pp.tipo='UPGRADE_ELITE') into v_upgrade;
   if v_upgrade and (v_adesao<>0 or v_mensal<35000) then raise exception 'Upgrade Elite precisa de mensalidade de pelo menos R$ 350 e adesão zero';end if;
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
   if admin then v_result:=v_result||jsonb_build_object('financeiro_declaracoes_pendentes',(select count(*) from mrg_parceria_v1.declaracoes_financeiro_v2 where status='PENDENTE'),'financeiro_aguardando_cadastro',(select count(*) from mrg_parceria_v1.declaracoes_financeiro_v2 where status='APROVADO'),'financeiro_repasses_pendentes',(select count(*) from mrg_parceria_v1.repasses_financeiro_v2 where confirmado_em is null));end if;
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
CREATE OR REPLACE FUNCTION public.admin_mrg_registrar_pagamento_plano_v1(p_perfil_id uuid, p_valor_mensalidade numeric, p_valor_inscricao numeric, p_valor_total numeric, p_data_pagamento date, p_validade_fim date, p_observacao text, p_plano text, p_real boolean, p_recebedor text, p_referencia text, p_primeira boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  IF p_valor_inscricao<>0 OR p_valor_mensalidade<350 OR p_valor_total<>p_valor_mensalidade THEN RAISE EXCEPTION 'Upgrade PRO para Elite: adesão R$ 0 e mensalidade de pelo menos R$ 350';END IF;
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
$function$
;
-- Financeiro MRG: caixa de avisos privada dentro da Comunidade existente.
-- A sala usa os mesmos mecanismos de mensagens não lidas, recibos e push.
-- Não muda a elegibilidade nem os grupos existentes.
insert into mrg_comunidade_priv.salas_v1(id,nome,tipo,descricao)
values('df902bbc-2fdf-4938-b598-c8785f51c5bc','Avisos do Financeiro MRG','convite','Avisos automáticos privados de saques, confirmações e comprovantes. Somente contas autorizadas.')
;
CREATE OR REPLACE FUNCTION mrg_comunidade_priv.sala_membro_auto_v2(g uuid, u uuid, t timestamp with time zone)
 RETURNS boolean
 LANGUAGE sql STABLE SET search_path TO ''
AS $function$
 select case when g='df902bbc-2fdf-4938-b598-c8785f51c5bc'::uuid then exists(
  select 1 from auth.users a join public.perfis f on f.id=a.id
  where a.id=u and a.deleted_at is null
   and not coalesce(f.bloqueio_administrativo,false)
   and not coalesce(f.cadastro_inativo,false) and upper(coalesce(f.nivel_acesso,''))<>'BLOQUEADO'
   and ((lower(a.email) in ('maiconrodrigoguth@gmail.com','maiconrodrigoguth3p@gmail.com')
         and mrg_comunidade_priv.eh_adm(u))
      or (lower(a.email)='boydosboy@hotmail.com' and exists(select 1 from mrg_parceria_v1.acesso q where q.usuario=u and q.ativo)))
 ) else exists(
 select from mrg_comunidade_priv.salas_v1 s join public.perfis f on f.id=u
 where s.id=g and not coalesce(f.bloqueio_administrativo,false)
 and not coalesce(f.cadastro_inativo,false) and upper(coalesce(f.nivel_acesso,''))<>'BLOQUEADO'
 and (exists(select from mrg_comunidade_priv.administradores a where a.perfil=u and a.ativo and a.titular)
 or mrg_comunidade_priv.grupo_moderador_v1(g,u)
 or case s.tipo
 when 'pro' then (mrg_comunidade_priv.pro_chat_v1(u) or mrg_comunidade_priv.salas_elegivel_elite_v1(u,t))
 when 'elite' then mrg_comunidade_priv.salas_elegivel_elite_v1(u,t)
 when 'convite' then exists(select from mrg_comunidade_priv.salas_membros_v1 m where m.sala=g and m.perfil=u)
 else false end)) end;
$function$;
create table mrg_parceria_v1.avisos_chat_financeiro_v1(
 tipo text not null check(tipo in ('SAQUE_SOLICITADO','SAQUE_PAGO','COMPROVANTE_ENVIADO')),
 registro bigint not null,
 autor uuid not null,
 criado_em timestamptz not null default now(),
 mensagem_id bigint unique,
 tentativas int not null default 0,
 proxima_tentativa timestamptz not null default now(),
 erro text,
 primary key(tipo,registro)
);
create index avisos_chat_financeiro_pendentes_v1 on mrg_parceria_v1.avisos_chat_financeiro_v1(proxima_tentativa) where mensagem_id is null;
alter table mrg_parceria_v1.avisos_chat_financeiro_v1 enable row level security;
revoke all on mrg_parceria_v1.avisos_chat_financeiro_v1 from public,anon,authenticated;
create function mrg_parceria_v1.processar_avisos_chat_financeiro_v1()
 returns integer language plpgsql security definer set search_path='' as $$
 declare x mrg_parceria_v1.avisos_chat_financeiro_v1%rowtype; v_mid bigint; sala_id constant uuid:='df902bbc-2fdf-4938-b598-c8785f51c5bc'; corpo text; ids uuid[]; n int:=0;
 begin
 for x in select * from mrg_parceria_v1.avisos_chat_financeiro_v1 where mensagem_id is null and proxima_tentativa<=now() order by proxima_tentativa,criado_em limit 20 for update skip locked loop
  begin
   -- Revalida o autor e o destino. Nunca usa texto, valor, chave Pix ou comprovante do cliente na notificação.
   if not mrg_comunidade_priv.sala_membro_auto_v2(sala_id,x.autor,now()) then raise exception 'Autor financeiro não autorizado';end if;
   if x.tipo='SAQUE_SOLICITADO' then
    corpo:='🔔 Aviso automático MRG: Leandro registrou a solicitação de saque #'||x.registro||'. Acesse o Financeiro do ADM para conferir.';
   elsif x.tipo='SAQUE_PAGO' then
    corpo:='✅ Aviso automático MRG: Pix confirmado para a solicitação de saque #'||x.registro||'. Consulte o comprovante e a situação no Financeiro.';
   else
    corpo:='📎 Aviso automático MRG: Leandro enviou o comprovante do repasse #'||x.registro||'. Confira o Pix no Financeiro do ADM.';
   end if;
   -- O autor é a conta que realizou a ação financeira, e o texto identifica a geração automática.
   insert into mrg_comunidade_priv.salas_msg_v1(sala,autor,texto) values(sala_id,x.autor,corpo) returning id into v_mid;
   -- A captura padrão depende da sessão atual; também fixa corretamente os alvos na tentativa automatizada.
   select coalesce(array_agg(a.id),'{}'::uuid[]) into ids
    from auth.users a where lower(a.email) in ('maiconrodrigoguth@gmail.com','maiconrodrigoguth3p@gmail.com','boydosboy@hotmail.com') and a.id<>x.autor and mrg_comunidade_priv.sala_membro_auto_v2(sala_id,a.id,now());
   insert into mrg_comunidade_priv.entrega_v4(c,mid,alvos) values('sala',v_mid,ids)
    on conflict(c,mid) do update set alvos=excluded.alvos;
   update mrg_parceria_v1.avisos_chat_financeiro_v1 set mensagem_id=v_mid,erro=null where tipo=x.tipo and registro=x.registro;
   n:=n+1;
  exception when others then
   -- A eventual falha do chat jamais invalida uma solicitação ou pagamento.
   update mrg_parceria_v1.avisos_chat_financeiro_v1 set tentativas=tentativas+1,proxima_tentativa=now()+interval '10 minutes',erro=sqlstate where tipo=x.tipo and registro=x.registro;
  end;
 end loop;
 return n;
 end $$;
revoke all on function mrg_parceria_v1.processar_avisos_chat_financeiro_v1() from public,anon,authenticated;
create function mrg_parceria_v1.acionar_avisos_chat_financeiro_v1()
 returns trigger language plpgsql security definer set search_path='' as $$
 declare evento text; autor_evento uuid; registro_evento bigint;
 begin
 if tg_table_name='solicitacoes_saque' then
    if tg_op='INSERT' and new.status='PENDENTE' then evento:='SAQUE_SOLICITADO';autor_evento:=new.usuario;
    elsif tg_op='UPDATE' and old.status is distinct from 'PAGO' and new.status='PAGO' and new.repasse_id is not null
      and exists(select 1 from mrg_parceria_v1.repasses r where r.id=new.repasse_id and r.direcao='MRG_LEANDRO' and r.valor_cent=new.valor_cent and r.estornado_em is null)
    then evento:='SAQUE_PAGO';autor_evento:=new.decidido_por;end if;
    if not exists(select 1 from auth.users a where a.id=new.usuario and lower(a.email)='boydosboy@hotmail.com' and a.deleted_at is null) then return new;end if;
    registro_evento:=new.id;
 elsif tg_table_name='repasses_financeiro_v2' then
    if nullif(new.comprovante,'') is not null then evento:='COMPROVANTE_ENVIADO';autor_evento:=new.criado_por;registro_evento:=new.id;end if;
    if not exists(select 1 from auth.users a where a.id=autor_evento and lower(a.email)='boydosboy@hotmail.com' and a.deleted_at is null) then return new;end if;
 end if;
 if evento is null or autor_evento is null then return new;end if;
 insert into mrg_parceria_v1.avisos_chat_financeiro_v1(tipo,registro,autor)
 values(evento,registro_evento,autor_evento) on conflict(tipo,registro) do nothing;
 if found then perform mrg_parceria_v1.processar_avisos_chat_financeiro_v1();end if;
 return new;
 exception when others then
  raise warning 'Falha ao enfileirar aviso financeiro MRG (%)',sqlstate;
  return new;
 end $$;
revoke all on function mrg_parceria_v1.acionar_avisos_chat_financeiro_v1() from public,anon,authenticated;
create trigger mrg_avisar_saque_chat_v1 after insert or update of status on mrg_parceria_v1.solicitacoes_saque for each row execute function mrg_parceria_v1.acionar_avisos_chat_financeiro_v1();
create trigger mrg_avisar_repasse_chat_v1 after insert on mrg_parceria_v1.repasses_financeiro_v2 for each row execute function mrg_parceria_v1.acionar_avisos_chat_financeiro_v1();
-- As chamadas seguintes só verificam a pequena fila indexada, como proteção para falha excepcional.

CREATE OR REPLACE FUNCTION public.mrg_comunidade_salas_v1(p_acao text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); g uuid; alvo uuid; mid bigint; n text; body text; ret jsonb; eh_dono boolean; tipo_sala text;
begin
 if p->>'sala' is not null then perform mrg_comunidade_priv.guarda_v5((p->>'sala')::uuid,p_acao in ('enviar','editar'));end if;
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
 if g='df902bbc-2fdf-4938-b598-c8785f51c5bc'::uuid and p_acao<>'ler' then raise exception 'Conversa de avisos automáticos: somente leitura';end if;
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

CREATE OR REPLACE FUNCTION public.mrg_comunidade_conversa_v2(p_acao text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); c text:=p->>'tipo'; d uuid; chefe boolean; agente boolean; texto text; k text; t text; ar mrg_comunidade_priv.salas_arquivos_v2%rowtype; mime text; tam bigint; mid bigint; limite bigint; antes bigint; ret jsonb;
begin
 if c='sala' then perform mrg_comunidade_priv.guarda_v5((p->>'sala')::uuid,p_acao in ('enviar','reservar','editar_minha'));end if;
 if u is null or not mrg_comunidade_priv.sessao_chat_autorizada(p_acao in ('enviar','reservar','editar_minha') or (p_acao='apagar_uma' and not mrg_comunidade_priv.dono())) then
  raise exception 'Sessão móvel inválida' using errcode='42501'; end if;
 chefe:=mrg_comunidade_priv.salas_atd_chefe_v2(u);
 agente:=mrg_comunidade_priv.atendente_v1(u);
 if c='sala' then d:=nullif(p->>'sala','')::uuid;
 elsif c='atendimento' then d:=case when chefe or agente then nullif(p->>'associado','')::uuid else u end;
 else raise exception 'Canal desconhecido'; end if;
 if not mrg_comunidade_priv.salas_contexto_v2(c,d,u) then
  raise exception 'Você não tem mais acesso a este grupo ou atendimento' using errcode='42501'; end if;
 if c='sala' and d='df902bbc-2fdf-4938-b598-c8785f51c5bc'::uuid and p_acao not in ('ler','confirmar') then raise exception 'Conversa de avisos automáticos: somente leitura';end if;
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
    'apagada',x.apagada is not null,'por_adm',(select z.por_adm from mrg_comunidade_priv.entrega_v4 z where z.c='sala' and p->>'tipo'='sala' and z.mid=x.id),'coletivo',exists(select from mrg_comunidade_priv.entrega_v4 z where z.c='sala' and p->>'tipo'='sala' and z.mid=x.id),'editada',x.editada is not null,'revisao',coalesce(x.apagada,x.editada)::text,
    'nome_rev',n.alterado::text,'extras',case when c='sala' and x.apagada is null then mrg_comunidade_priv.extras_v1('sala',d,x.id,x.resposta) end,
    'nome',case x.papel when 'orientacao' then 'MRG Atendimento e Orientação' when 'admin' then 'MRG Suporte Técnico'
     else coalesce(mrg_comunidade_priv.nome_equipe(x.autor),nullif(n.apelido,''),case when c='atendimento' then nullif(split_part(btrim(coalesce(pf.nome,'')),' ',1),'') end,'Associado') end,
    'email_adm',case when c='atendimento' and chefe then au.email end,'selo_adm',false,
    'recibo',case when x.autor=u then coalesce(mrg_comunidade_priv.agregado_v4(c,x.id),(select max(rc.estado) from mrg_comunidade_priv.salas_recibos_v2 rc where rc.canal=c and rc.mensagem=x.id),1) else 0 end,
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
     case when c='sala' and p->>'eventos'='1' and max(it.estado)=2 then statement_timestamp() end,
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

-- Proteção de reenvio esporádico (sem consultas adicionais no cliente).
select cron.schedule('mrg-financeiro-avisos-v1','*/10 * * * *','select mrg_parceria_v1.processar_avisos_chat_financeiro_v1()');
