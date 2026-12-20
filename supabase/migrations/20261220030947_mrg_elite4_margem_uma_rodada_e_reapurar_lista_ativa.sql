-- Regras apenas da Aposta Boom. Expande as bordas em uma rodada; mantém a prioridade de rosa e não reabre listas encerradas.
create or replace function mrg_lista_elite4_priv.candidatos_roxa_v2(p_minuto timestamptz)
returns table(id_ref text,dh timestamptz,mult numeric)
language sql stable security invoker set search_path to ''
as $roxa$
  select a.numero_rodada,a.data_hora,a.multiplicador
  from (select v.numero_rodada,v.data_hora,v.multiplicador from mrg_lista_elite4_priv.velas v
        where v.data_hora<p_minuto-interval '20 seconds'
        order by v.data_hora desc,v.id desc limit 1) a
  union all
  select v.numero_rodada,v.data_hora,v.multiplicador
  from mrg_lista_elite4_priv.velas v
  where v.data_hora between p_minuto-interval '20 seconds' and p_minuto+interval '80 seconds'
  union all
  select a.numero_rodada,a.data_hora,a.multiplicador
  from (select v.numero_rodada,v.data_hora,v.multiplicador from mrg_lista_elite4_priv.velas v
        where v.data_hora>p_minuto+interval '80 seconds'
        order by v.data_hora asc,v.id asc limit 1) a
$roxa$;
revoke all on function mrg_lista_elite4_priv.candidatos_roxa_v2(timestamptz) from public,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION mrg_lista_elite4_priv.candidatos_sinal(p_minuto timestamp with time zone)
 RETURNS TABLE(id_ref text, dh timestamp with time zone, mult numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- Ultimas QUATRO rodadas encerradas antes de T, sem limite artificial de minuto.
  select b.id_ref, b.dh, b.mult from (
    select v.numero_rodada as id_ref, v.data_hora::timestamptz as dh,
           v.multiplicador::numeric as mult
    from mrg_lista_elite4_priv.velas v
    where v.data_hora::timestamptz < p_minuto
    order by v.data_hora::timestamptz desc, v.id desc limit 4
  ) b
  union all
  -- Todas as rodadas ENCERRADAS no minuto previsto.
  select v.numero_rodada, v.data_hora::timestamptz, v.multiplicador::numeric
  from mrg_lista_elite4_priv.velas v
  where v.data_hora::timestamptz >= p_minuto
    and v.data_hora::timestamptz < p_minuto + interval '1 minute'
  union all
  -- Primeiras QUATRO rodadas ENCERRADAS apos o fim do minuto T.
  -- Uma vela longa pode terminar dois ou mais minutos depois: nao cortar por relogio.
  select a.id_ref, a.dh, a.mult from (
    select v.numero_rodada as id_ref, v.data_hora::timestamptz as dh,
           v.multiplicador::numeric as mult
    from mrg_lista_elite4_priv.velas v
    where v.data_hora::timestamptz >= p_minuto + interval '1 minute'
    order by v.data_hora::timestamptz asc, v.id asc limit 4
  ) a;
$function$;

CREATE OR REPLACE FUNCTION mrg_lista_elite4_priv.janela_observavel(p_minuto timestamp with time zone)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
SELECT 
 (SELECT count(*) FROM (SELECT 1 FROM mrg_lista_elite4_priv.velas WHERE data_hora < p_minuto ORDER BY data_hora DESC LIMIT 4) q)=4
 AND (SELECT count(*) FROM (SELECT 1 FROM mrg_lista_elite4_priv.velas WHERE data_hora >= p_minuto+interval '1 minute' ORDER BY data_hora LIMIT 4) q)=4
 AND EXISTS(SELECT 1 FROM mrg_lista_elite4_priv.velas WHERE data_hora>p_minuto+interval '80 seconds');
$function$;

CREATE OR REPLACE FUNCTION mrg_lista_elite4_priv.processar()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_lista record;
  v_sinal record;
  v_escolha record;
  v_depois integer;
  v_pendentes integer;
  v_usadas text[];
  v_resultado text;
  v_processadas integer := 0;
begin
  for v_lista in
    select * from mrg_lista_elite4_priv.listas
    where status = 'ACOMPANHANDO'
    order by id
    for update
  loop
    if not exists (select 1 from mrg_lista_elite4_priv.sinais s where s.lista_id=v_lista.id
       and s.resultado_status='PENDENTE' and s.previsto_em<=now()-interval '80 seconds'
       and mrg_lista_elite4_priv.janela_observavel(s.previsto_em)) then
      continue;
    end if;
    -- Na lista ativa, recalcular somente sinais com a janela ja observavel.
    -- Sinais sem cobertura minima continuam PENDENTES (nunca viram erro cedo).
    for v_sinal in
      select id, previsto_em
      from mrg_lista_elite4_priv.sinais
      where lista_id = v_lista.id
      order by ordem
    loop
      -- A janela SO encerra com as quatro primeiras rodadas pos-minuto
      -- efetivamente registradas, mesmo que o terceiro voo dure varios minutos.
      -- Nao concluir apenas porque chegou outro minuto no relogio.
      if not mrg_lista_elite4_priv.janela_observavel(v_sinal.previsto_em) then
        update mrg_lista_elite4_priv.sinais
        set resultado_status = 'PENDENTE', rodada_ref = null,
            rodada_data_hora = null, multiplicador = null,
            rosa_compartilhada = false, resolvido_em = null
        where id = v_sinal.id;
      else
        update mrg_lista_elite4_priv.sinais
        set resultado_status = 'SEM_RESULTADO', rodada_ref = null,
            rodada_data_hora = null, multiplicador = null,
            rosa_compartilhada = false, resolvido_em = now()
        where id = v_sinal.id;
      end if;
    end loop;

    v_usadas := array[]::text[];

    -- PASSO 1: dar rosas distintas aos respectivos minutos exatos.
    for v_sinal in
      select id, previsto_em
      from mrg_lista_elite4_priv.sinais
      where lista_id = v_lista.id and resultado_status = 'SEM_RESULTADO'
      order by previsto_em, id
    loop
      select c.id_ref, c.dh, c.mult into v_escolha
      from mrg_lista_elite4_priv.candidatos_sinal(v_sinal.previsto_em) c
      where c.mult > 9.99
        and c.dh >= v_sinal.previsto_em
        and c.dh < v_sinal.previsto_em + interval '1 minute'
        and not (c.id_ref = any(v_usadas))
      order by abs(extract(epoch from (c.dh - (v_sinal.previsto_em + interval '30 seconds')))),
               c.dh, c.id_ref
      limit 1;
      if found then
        update mrg_lista_elite4_priv.sinais
        set resultado_status = 'ROSA', rodada_ref = v_escolha.id_ref,
            rodada_data_hora = v_escolha.dh, multiplicador = v_escolha.mult,
            rosa_compartilhada = false, resolvido_em = now()
        where id = v_sinal.id;
        v_usadas := array_append(v_usadas, v_escolha.id_ref);
      end if;
    end loop;

    -- PASSO 2: demais rosas distintas, priorizando o minuto e a proximidade.
    for v_sinal in
      select id, previsto_em
      from mrg_lista_elite4_priv.sinais
      where lista_id = v_lista.id and resultado_status = 'SEM_RESULTADO'
      order by previsto_em, id
    loop
      select c.id_ref, c.dh, c.mult into v_escolha
      from mrg_lista_elite4_priv.candidatos_sinal(v_sinal.previsto_em) c
      where c.mult > 9.99 and not (c.id_ref = any(v_usadas))
      order by case when c.dh >= v_sinal.previsto_em
                          and c.dh < v_sinal.previsto_em + interval '1 minute'
                    then 0 else 1 end,
               abs(extract(epoch from (c.dh - (v_sinal.previsto_em + interval '30 seconds')))),
               c.dh, c.id_ref
      limit 1;
      if found then
        update mrg_lista_elite4_priv.sinais
        set resultado_status = 'ROSA', rodada_ref = v_escolha.id_ref,
            rodada_data_hora = v_escolha.dh, multiplicador = v_escolha.mult,
            rosa_compartilhada = false, resolvido_em = now()
        where id = v_sinal.id;
        v_usadas := array_append(v_usadas, v_escolha.id_ref);
      end if;
    end loop;

    -- PASSO 3: sem outra rosa distinta, a mesma rosa pode atender sinal
    -- vizinho elegivel, identificada como COMPARTILHADA (nao novo evento).
    for v_sinal in
      select id, previsto_em
      from mrg_lista_elite4_priv.sinais
      where lista_id = v_lista.id and resultado_status = 'SEM_RESULTADO'
      order by previsto_em, id
    loop
      select c.id_ref, c.dh, c.mult into v_escolha
      from mrg_lista_elite4_priv.candidatos_sinal(v_sinal.previsto_em) c
      where c.mult > 9.99 and c.id_ref = any(v_usadas)
      order by case when c.dh >= v_sinal.previsto_em
                          and c.dh < v_sinal.previsto_em + interval '1 minute'
                    then 0 else 1 end,
               abs(extract(epoch from (c.dh - (v_sinal.previsto_em + interval '30 seconds')))),
               c.dh, c.id_ref
      limit 1;
      if found then
        update mrg_lista_elite4_priv.sinais
        set resultado_status = 'ROSA', rodada_ref = v_escolha.id_ref,
            rodada_data_hora = v_escolha.dh, multiplicador = v_escolha.mult,
            rosa_compartilhada = true, resolvido_em = now()
        where id = v_sinal.id;
      end if;
    end loop;

    -- PASSO 4: maior roxa >4 e <=9.99 na margem de 20s, mais uma rodada por borda; rosa tem prioridade.
    for v_sinal in
      select id, previsto_em
      from mrg_lista_elite4_priv.sinais
      where lista_id = v_lista.id and resultado_status = 'SEM_RESULTADO'
      order by previsto_em, id
    loop
      select c.id_ref, c.dh, c.mult into v_escolha
      from mrg_lista_elite4_priv.candidatos_roxa_v2(v_sinal.previsto_em) c
      where c.mult > 4 and c.mult <= 9.99
      order by c.mult desc,
               case when c.dh >= v_sinal.previsto_em
                          and c.dh < v_sinal.previsto_em + interval '1 minute'
                    then 0 else 1 end,
               abs(extract(epoch from (c.dh - (v_sinal.previsto_em + interval '30 seconds')))),
               c.dh, c.id_ref
      limit 1;
      if found then
        update mrg_lista_elite4_priv.sinais
        set resultado_status = 'ROXA', rodada_ref = v_escolha.id_ref,
            rodada_data_hora = v_escolha.dh, multiplicador = v_escolha.mult,
            rosa_compartilhada = false, resolvido_em = now()
        where id = v_sinal.id;
      end if;
    end loop;

    select count(*) into v_pendentes
    from mrg_lista_elite4_priv.sinais
    where lista_id = v_lista.id and resultado_status = 'PENDENTE';

    if v_pendentes = 0 then
      select 'RESULTADO DA LISTA ELITE 4 — APOSTABOOM' || E'\n' ||
             'Data: ' || to_char(v_lista.data_lista, 'DD/MM/YYYY') ||
             ' | Lista: #' || lpad(v_lista.numero_dia::text, 2, '0') || E'\n\n' ||
             string_agg(
               to_char(previsto_em at time zone 'America/Sao_Paulo', 'HH24:MI') || ' | ' ||
               case resultado_status
                 when 'ROSA' then
                   (case when rosa_compartilhada then '🔗 🌹 ' else '✅ 🌹 ' end) ||
                   replace(to_char(multiplicador, 'FM999999990.00'), '.', ',') || 'x'
                 when 'ROXA' then
                   '🟣 ' || replace(to_char(multiplicador, 'FM999999990.00'), '.', ',') || 'x'
                 else '❌'
               end,
               E'\n' order by ordem
             ) ||
             case when bool_or(rosa_compartilhada) then
               E'\n\n🔗 = mesma rosa compartilhada; nao representa outra rodada independente.'
             else '' end ||
             case when count(*) filter (where resultado_status='ROXA') >
                       count(distinct rodada_ref) filter (where resultado_status='ROXA')
               then E'\n\nUma mesma vela roxa pode constar em janelas sobrepostas; não representa outra rodada independente.'
               else '' end
      into v_resultado
      from mrg_lista_elite4_priv.sinais
      where lista_id = v_lista.id;

      update mrg_lista_elite4_priv.listas
      set status = 'RESULTADO_PRONTO', concluida_em = now(), resultado_texto = v_resultado
      where id = v_lista.id and status = 'ACOMPANHANDO';
      v_processadas := v_processadas + 1;
    end if;
  end loop;
  return v_processadas;
end;
$function$;

-- Reapuração única da lista ativa observada: força o cálculo normal da lista
-- inteira (inclui todos os resultados já observáveis) na mesma transação.
do $revisao$
begin
 if exists (
   select 1 from mrg_lista_elite4_priv.listas
   where id=1 and numero_dia=1 and status='ACOMPANHANDO'
     and criada_em between '2026-12-19 23:12:40-03'::timestamptz and '2026-12-19 23:13:20-03'::timestamptz
 ) then
   update mrg_lista_elite4_priv.sinais set resultado_status='PENDENTE'
     where lista_id=1 and ordem=4 and resultado_status='SEM_RESULTADO';
   if found then perform mrg_lista_elite4_priv.processar(); end if;
 end if;
end
$revisao$;
