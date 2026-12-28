CREATE OR REPLACE FUNCTION mrg_parceria_v1.financeiro_operar_v2(a text, d jsonb, u uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 adm boolean; parceiro boolean; visor uuid; previa boolean:=false; c mrg_parceria_v1.tarifas_financeiro_v2%rowtype;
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
   visor:=u; previa:=adm and coalesce(d->>'modo_parceiro'='true',false);
   if previa then
     select q.usuario into strict visor from mrg_parceria_v1.acesso q join auth.users au on au.id=q.usuario
      where q.ativo and au.deleted_at is null and lower(au.email)='boydosboy@hotmail.com';
   end if;
   return jsonb_build_object('tarifas',to_jsonb(c)-'alterado_por','mentoria_cent',(select preco from mrg_mentoria_priv.config where id),
   'mentoria_meses',(
     with vendas as (
       select to_char(a.pago_em,'YYYY-MM') mes,sum(a.valor) recebido_leandro,
         sum(a.valor-a.maicon) ganho_leandro,sum(a.maicon-a.repassado-a.abatido) pendente_maicon
       from mrg_mentoria_priv.adesoes a group by 1
     ), acertos as (
       select to_char(coalesce((
         select rep0.data_repasse from mrg_parceria_v1.repasses_financeiro_v2 rep0
         join mrg_parceria_v1.declaracoes_financeiro_v2 dec0 on dec0.id=rep0.declaracao_id
         where rep0.referencia=ac.referencia and rep0.confirmado_em is not null and dec0.mentoria_id=ac.adesao
         limit 1
       ),(ac.registrado_em at time zone 'America/Sao_Paulo')::date),'YYYY-MM') mes,
       sum(ac.valor) filter(where ac.tipo='REPASSE') recebido_maicon,
       sum(ac.valor) filter(where ac.tipo='ABATIMENTO') abatido_maicon
       from mrg_mentoria_priv.acertos ac group by 1
     )
     select coalesce(jsonb_agg(jsonb_build_object(
       'mes',coalesce(v.mes,a.mes),'recebido_leandro',coalesce(v.recebido_leandro,0),
       'ganho_leandro',coalesce(v.ganho_leandro,0),'pendente_maicon',coalesce(v.pendente_maicon,0),
       'recebido_maicon',coalesce(a.recebido_maicon,0),'abatido_maicon',coalesce(a.abatido_maicon,0)
     ) order by coalesce(v.mes,a.mes) desc),'[]'::jsonb)
     from vendas v full join acertos a using(mes)
   ),
   'anos_financeiro',case when adm and not previa then (
     with bruto as (
       select coalesce(extract(year from h.data_pagamento)::int,extract(year from h.criado_em at time zone 'America/Sao_Paulo')::int) ano,
         round(sum(coalesce(h.valor_total,h.valor,0))*100)::bigint bruto_historico_cent,
         count(*) pagamentos,count(*) filter(where h.data_pagamento is null) sem_data
       from public.historico_financeiro h where h.acao='PAGO' and coalesce(h.valor_total,h.valor,0)>0.10 group by 1
     ), par as (
       select extract(year from e.dia)::int ano,sum(e.recebido) parceria_bruto,sum(e.bonus) parceria_bonus
       from mrg_parceria_v1.eventos e group by 1
     ), ment as (
       select extract(year from a.pago_em)::int ano,sum(a.valor) mentoria_bruto,sum(a.valor-a.maicon) mentoria_leandro,sum(a.maicon) mentoria_mrg
       from mrg_mentoria_priv.adesoes a group by 1
     ), anos as (select ano from bruto union select ano from par union select ano from ment)
     select coalesce(jsonb_agg(jsonb_build_object('ano',y.ano,
       'bruto_historico_cent',coalesce(b.bruto_historico_cent,0),'pagamentos',coalesce(b.pagamentos,0),'sem_data',coalesce(b.sem_data,0),
       'parceria_bruto',coalesce(p.parceria_bruto,0),'parceria_bonus',coalesce(p.parceria_bonus,0),
       'mentoria_bruto',coalesce(m.mentoria_bruto,0),'mentoria_leandro',coalesce(m.mentoria_leandro,0),'mentoria_mrg',coalesce(m.mentoria_mrg,0)
     ) order by y.ano desc),'[]'::jsonb) from anos y left join bruto b using(ano) left join par p using(ano) left join ment m using(ano)
   ) else '[]'::jsonb end,
   'vendas',(select coalesce(jsonb_agg(to_jsonb(y)-'comprovante'-'mime' order by y.id desc),'[]') from (select *,comprovante is not null tem_comprovante from mrg_parceria_v1.declaracoes_financeiro_v2 where (adm and not previa) or criado_por=visor order by (status in ('PENDENTE','APROVADO')) desc,id desc limit 200)y),
   'repasses',(select coalesce(jsonb_agg(to_jsonb(y)-'comprovante'-'mime' order by y.id desc),'[]') from (select r.* from mrg_parceria_v1.repasses_financeiro_v2 r join mrg_parceria_v1.declaracoes_financeiro_v2 s on s.id=r.declaracao_id where (adm and not previa) or s.criado_por=visor order by r.id desc limit 200)y));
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
$function$
;
