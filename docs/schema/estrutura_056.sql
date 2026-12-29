-- Retrato da estrutura do banco (schema public) em 2026-12-29, com as
-- migrações 001 a 056 aplicadas. Só estrutura, nenhum dado.
-- Serve para criar um banco novo (ex.: de testes): rode este arquivo num
-- projeto Supabase vazio e depois as migrações a partir da 057.
-- Não rode no banco de produção.

--
-- PostgreSQL database dump
--


-- Dumped from database version 17.6
-- Dumped by pg_dump version 19.0

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS public;


--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA public IS 'standard public schema';


--
-- Name: _card_due_for(integer, integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public._card_due_for(p_closing_day integer, p_due_day integer, p_date date) RETURNS date
    LANGUAGE plpgsql IMMUTABLE
    AS $$
declare
  v_close_month date;
  v_due_month   date;
begin
  if extract(day from p_date)::int >= p_closing_day then
    v_close_month := (date_trunc('month', p_date) + interval '1 month')::date;
  else
    v_close_month := date_trunc('month', p_date)::date;
  end if;
  if p_due_day >= p_closing_day then
    v_due_month := v_close_month;
  else
    v_due_month := (v_close_month + interval '1 month')::date;
  end if;
  return make_date(extract(year from v_due_month)::int, extract(month from v_due_month)::int,
                   least(p_due_day, extract(day from (v_due_month + interval '1 month - 1 day'))::int));
end;
$$;


--
-- Name: _cycle_due_date(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public._cycle_due_date(p_closing_day integer, p_due_day integer) RETURNS date
    LANGUAGE plpgsql STABLE
    AS $$
declare
  v_closing_date date := _cycle_start(p_closing_day);
  v_ref_month date;
  v_max_day int;
begin
  if p_due_day >= p_closing_day then
    v_ref_month := date_trunc('month', v_closing_date)::date;
  else
    v_ref_month := (date_trunc('month', v_closing_date) + interval '1 month')::date;
  end if;
  v_max_day := extract(day from (v_ref_month + interval '1 month - 1 day'))::int;
  return make_date(extract(year from v_ref_month)::int, extract(month from v_ref_month)::int,
                    least(p_due_day, v_max_day));
end;
$$;


--
-- Name: _cycle_start(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public._cycle_start(p_closing_day integer) RETURNS date
    LANGUAGE plpgsql STABLE
    AS $$
declare
  v_today date := current_date;
  v_month_start date := date_trunc('month', v_today)::date;
  v_max_day int := extract(day from (v_month_start + interval '1 month - 1 day'))::int;
  v_prev_month_start date;
  v_prev_max_day int;
begin
  if extract(day from v_today)::int >= p_closing_day then
    if p_closing_day <= v_max_day then
      return make_date(extract(year from v_today)::int, extract(month from v_today)::int, p_closing_day);
    else
      return make_date(extract(year from v_today)::int, extract(month from v_today)::int, 1);
    end if;
  end if;

  v_prev_month_start := (v_month_start - interval '1 month')::date;
  v_prev_max_day := extract(day from (v_month_start - interval '1 day'))::int;
  return v_prev_month_start + (least(p_closing_day, v_prev_max_day) - 1);
end;
$$;


--
-- Name: _days_until(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public._days_until(p_target_day integer) RETURNS integer
    LANGUAGE plpgsql STABLE
    AS $$
declare
  v_today date := current_date;
  v_next_month_start date;
  v_max_day int;
  v_next date;
begin
  if extract(day from v_today)::int <= p_target_day then
    return p_target_day - extract(day from v_today)::int;
  end if;

  v_next_month_start := (date_trunc('month', v_today) + interval '1 month')::date;
  v_max_day := extract(day from (v_next_month_start + interval '1 month - 1 day'))::int;
  v_next := v_next_month_start + (least(p_target_day, v_max_day) - 1);
  return (v_next - v_today);
end;
$$;


--
-- Name: _days_until_renewal(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public._days_until_renewal(p_renewal_day integer) RETURNS integer
    LANGUAGE plpgsql STABLE
    AS $$
declare
  v_today date := current_date;
  v_d date := _renewal_date(extract(year from v_today)::int, extract(month from v_today)::int, p_renewal_day);
  v_y int; v_m int;
begin
  if v_d <= v_today then
    if extract(month from v_today)::int = 12 then
      v_y := extract(year from v_today)::int + 1; v_m := 1;
    else
      v_y := extract(year from v_today)::int; v_m := extract(month from v_today)::int + 1;
    end if;
    v_d := _renewal_date(v_y, v_m, p_renewal_day);
  end if;
  return (v_d - v_today);
end;
$$;


--
-- Name: _last_business_day(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public._last_business_day(p_year integer, p_month integer) RETURNS date
    LANGUAGE sql IMMUTABLE
    AS $$
  select d - case extract(isodow from d)::int when 6 then 1 when 7 then 2 else 0 end
  from (select (make_date(p_year, p_month, 1) + interval '1 month - 1 day')::date as d) x
$$;


--
-- Name: _last_occurrence(integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public._last_occurrence(p_renewal_day integer, p_ref date) RETURNS date
    LANGUAGE plpgsql STABLE
    AS $$
declare
  v_d date := _renewal_date(extract(year from p_ref)::int, extract(month from p_ref)::int, p_renewal_day);
  v_y int; v_m int;
begin
  if v_d <= p_ref then
    return v_d;
  end if;
  if extract(month from p_ref)::int = 1 then
    v_y := extract(year from p_ref)::int - 1; v_m := 12;
  else
    v_y := extract(year from p_ref)::int; v_m := extract(month from p_ref)::int - 1;
  end if;
  return _renewal_date(v_y, v_m, p_renewal_day);
end;
$$;


--
-- Name: _next_cycle_due_date(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public._next_cycle_due_date(p_closing_day integer, p_due_day integer) RETURNS date
    LANGUAGE plpgsql STABLE
    AS $$
declare
  v_open_start      date := _cycle_start(p_closing_day);
  v_next_month_base date := (date_trunc('month', v_open_start) + interval '1 month')::date;
  v_next_max_day    int  := extract(day from (v_next_month_base + interval '1 month - 1 day'))::int;
  v_closing_date    date := v_next_month_base + (least(p_closing_day, v_next_max_day) - 1);
  v_ref_month       date;
  v_max_day         int;
begin
  if p_due_day >= p_closing_day then
    v_ref_month := date_trunc('month', v_closing_date)::date;
  else
    v_ref_month := (date_trunc('month', v_closing_date) + interval '1 month')::date;
  end if;
  v_max_day := extract(day from (v_ref_month + interval '1 month - 1 day'))::int;
  return make_date(extract(year from v_ref_month)::int, extract(month from v_ref_month)::int,
                    least(p_due_day, v_max_day));
end;
$$;


--
-- Name: _renewal_date(integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public._renewal_date(p_year integer, p_month integer, p_renewal_day integer) RETURNS date
    LANGUAGE sql STABLE
    AS $$
  select make_date(
    p_year, p_month,
    least(p_renewal_day,
          extract(day from (make_date(p_year, p_month, 1) + interval '1 month - 1 day'))::int)
  );
$$;


--
-- Name: add_goal_contribution(bigint, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.add_goal_contribution(p_goal_id bigint, p_amount numeric) RETURNS numeric
    LANGUAGE plpgsql
    AS $$
declare
  v_new numeric;
begin
  update goals
  set saved_amount = greatest(0, saved_amount + p_amount)
  where id = p_goal_id
  returning saved_amount into v_new;
  return v_new;
end;
$$;


--
-- Name: add_goal_installments(bigint, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.add_goal_installments(p_goal_id bigint, p_installments jsonb) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
  v_item jsonb;
begin
  for v_item in select * from jsonb_array_elements(coalesce(p_installments, '[]'::jsonb))
  loop
    insert into goal_installments (goal_id, user_id, installment_number, amount, due_year, due_month, due_day)
    values (
      p_goal_id, auth.uid(),
      (v_item->>'number')::int,
      (v_item->>'amount')::numeric,
      (v_item->>'year')::int,
      (v_item->>'month')::int,
      nullif(v_item->>'day', '')::int
    );
  end loop;
end;
$$;


--
-- Name: add_transaction(bigint, text, text, numeric, text, bigint, bigint, boolean, bigint, text, date, time without time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.add_transaction(p_month_id bigint, p_type text, p_description text, p_amount numeric, p_category text DEFAULT 'Outros'::text, p_card_id bigint DEFAULT NULL::bigint, p_benefit_id bigint DEFAULT NULL::bigint, p_is_expectation boolean DEFAULT false, p_debit_card_id bigint DEFAULT NULL::bigint, p_payment_method text DEFAULT NULL::text, p_payment_date date DEFAULT NULL::date, p_payment_time time without time zone DEFAULT NULL::time without time zone) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_id bigint;
begin
  insert into transactions (
    month_id, user_id, type, description, amount, category,
    card_id, benefit_id, is_expectation, debit_card_id, payment_method,
    payment_date, payment_time
  ) values (
    p_month_id, auth.uid(), p_type, p_description, p_amount,
    coalesce(p_category, 'Outros'), p_card_id, p_benefit_id,
    coalesce(p_is_expectation, false), p_debit_card_id, p_payment_method,
    p_payment_date, p_payment_time
  )
  returning id into v_id;

  if p_benefit_id is not null and not coalesce(p_is_expectation, false) then
    update benefit_cards set balance = balance - p_amount where id = p_benefit_id;
  end if;

  return v_id;
end;
$$;


--
-- Name: apply_all_due_renewals(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.apply_all_due_renewals() RETURNS json
    LANGUAGE plpgsql
    AS $$
declare
  v_benefit record;
  v_today date := current_date;
  v_last date;
  v_balance numeric;
  v_recharge numeric;
  v_mode text;
  v_y int; v_m int;
  v_nxt date;
  v_before numeric;
  v_count int;
  v_total numeric;
  v_balance_after numeric;
  v_summary json[] := array[]::json[];
begin
  for v_benefit in
    select * from benefit_cards where archived_at is null
  loop
    if v_benefit.last_renewal is null then
      continue;
    end if;

    v_last     := v_benefit.last_renewal;
    v_balance  := v_benefit.balance;
    v_recharge := coalesce(v_benefit.recharge_amount, 0);
    v_mode     := coalesce(v_benefit.recharge_mode, 'acumula');
    v_count    := 0;
    v_total    := 0;
    v_y        := extract(year from v_last)::int;
    v_m        := extract(month from v_last)::int;

    loop
      if v_m = 12 then v_y := v_y + 1; v_m := 1; else v_m := v_m + 1; end if;
      v_nxt := _renewal_date(v_y, v_m, v_benefit.renewal_day);
      exit when v_nxt > v_today;

      v_before := v_balance;
      v_balance := case when v_mode = 'zera' then v_recharge else v_balance + v_recharge end;

      insert into benefit_renewals (benefit_id, user_id, renewed_at, amount, balance_before, balance_after)
      values (v_benefit.id, v_benefit.user_id, v_nxt, v_recharge, v_before, v_balance);

      v_count := v_count + 1;
      v_total := v_total + v_recharge;
      v_balance_after := v_balance;
      v_last := v_nxt;
    end loop;

    if v_count > 0 then
      update benefit_cards set balance = v_balance, last_renewal = v_last where id = v_benefit.id;
      v_summary := v_summary || json_build_object(
        'name', v_benefit.name,
        'benefit_type', v_benefit.benefit_type,
        'total', v_total,
        'count', v_count,
        'balance_after', v_balance_after
      );
    end if;
  end loop;

  return coalesce(array_to_json(v_summary), '[]'::json);
end;
$$;


--
-- Name: billing_month(date, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.billing_month(p_date date, p_cutoff_day integer) RETURNS TABLE(y integer, m integer)
    LANGUAGE plpgsql IMMUTABLE
    AS $$
declare
  v_year  int := extract(year from p_date)::int;
  v_month int := extract(month from p_date)::int;
  v_day   int := extract(day from p_date)::int;
  v_days_in_month     int;
  v_effective_cutoff  int;
begin
  if p_cutoff_day <= 1 then
    y := v_year; m := v_month;
    return next;
    return;
  end if;

  v_days_in_month := extract(day from (date_trunc('month', p_date) + interval '1 month - 1 day'))::int;
  v_effective_cutoff := least(p_cutoff_day, v_days_in_month);

  if v_day >= v_effective_cutoff then
    v_month := v_month + 1;
    if v_month > 12 then
      v_month := 1;
      v_year := v_year + 1;
    end if;
  end if;

  y := v_year; m := v_month;
  return next;
end;
$$;


--
-- Name: contribute_goal_installment(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.contribute_goal_installment(p_inst_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
  v_inst goal_installments;
begin
  select * into v_inst from goal_installments where id = p_inst_id;
  if not found or v_inst.contributed_at is not null then return; end if;

  update goal_installments set contributed_at = now() where id = p_inst_id;
  update goals set saved_amount = greatest(0, saved_amount + v_inst.amount) where id = v_inst.goal_id;
end;
$$;


--
-- Name: create_benefit(text, text, numeric, integer, numeric, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_benefit(p_name text, p_benefit_type text, p_balance numeric, p_renewal_day integer, p_recharge_amount numeric, p_recharge_mode text, p_color text) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_id bigint;
begin
  insert into benefit_cards (
    user_id, name, benefit_type, balance, renewal_day,
    recharge_amount, recharge_mode, color, last_renewal
  ) values (
    auth.uid(), p_name, p_benefit_type, p_balance, p_renewal_day,
    p_recharge_amount, p_recharge_mode, p_color,
    _last_occurrence(p_renewal_day, current_date)
  )
  returning id into v_id;
  return v_id;
end;
$$;


--
-- Name: create_card_purchase(bigint, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_card_purchase(p_card_id bigint, p_description text, p_category text, p_installments jsonb) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_purchase_id bigint;
  v_total       numeric := 0;
  v_count       int := 0;
  v_item        jsonb;
  v_month_id    bigint;
  v_number      int := 0;
  v_today       date := current_date;
  v_is_future   boolean;
begin
  select count(*), coalesce(sum((x->>'amount')::numeric), 0)
    into v_count, v_total
    from jsonb_array_elements(coalesce(p_installments, '[]'::jsonb)) x;

  insert into card_purchases (user_id, card_id, description, category, total_amount, installment_count)
  values (auth.uid(), p_card_id, p_description, coalesce(p_category, 'Outros'), v_total, v_count)
  returning id into v_purchase_id;

  for v_item in select * from jsonb_array_elements(coalesce(p_installments, '[]'::jsonb))
  loop
    v_number := v_number + 1;
    v_month_id := ensure_month((v_item->>'year')::int, (v_item->>'month')::int);
    v_is_future := (v_item->>'year')::int * 12 + (v_item->>'month')::int
                 > extract(year from v_today)::int * 12 + extract(month from v_today)::int;

    insert into transactions (
      month_id, user_id, type, description, amount, category,
      card_id, payment_method, is_expectation, payment_date,
      card_purchase_id, installment_number, installment_total
    ) values (
      v_month_id, auth.uid(), 'saida_variavel', p_description, (v_item->>'amount')::numeric,
      coalesce(p_category, 'Outros'), p_card_id, 'credito', v_is_future,
      make_date((v_item->>'year')::int, (v_item->>'month')::int, 1),
      v_purchase_id, v_number, v_count
    );
  end loop;

  return v_purchase_id;
end;
$$;


--
-- Name: create_custom_goal(text, numeric, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_custom_goal(p_name text, p_target_amount numeric, p_installments jsonb) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_goal_id bigint;
  v_item    jsonb;
begin
  insert into goals (user_id, name, target_amount, saved_amount, monthly_amount, schedule_type)
  values (auth.uid(), p_name, p_target_amount, 0, null, 'custom')
  returning id into v_goal_id;

  for v_item in select * from jsonb_array_elements(coalesce(p_installments, '[]'::jsonb))
  loop
    insert into goal_installments (goal_id, user_id, installment_number, amount, due_year, due_month, due_day)
    values (
      v_goal_id, auth.uid(),
      (v_item->>'number')::int,
      (v_item->>'amount')::numeric,
      (v_item->>'year')::int,
      (v_item->>'month')::int,
      nullif(v_item->>'day', '')::int
    );
  end loop;

  return v_goal_id;
end;
$$;


--
-- Name: create_debt(text, text, numeric, text, text, jsonb, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_debt(p_description text, p_creditor text, p_total_amount numeric, p_category text, p_notes text, p_installments jsonb, p_interest_rate numeric DEFAULT NULL::numeric) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_debt_id bigint;
  v_item    jsonb;
begin
  insert into debts (user_id, description, creditor, total_amount, category, notes, interest_rate)
  values (auth.uid(), p_description, p_creditor, p_total_amount,
          coalesce(p_category, 'Dívidas'), p_notes, p_interest_rate)
  returning id into v_debt_id;

  for v_item in select * from jsonb_array_elements(coalesce(p_installments, '[]'::jsonb))
  loop
    insert into debt_installments (
      debt_id, user_id, installment_number, amount, due_year, due_month
    ) values (
      v_debt_id, auth.uid(),
      (v_item->>'number')::int,
      (v_item->>'amount')::numeric,
      (v_item->>'year')::int,
      (v_item->>'month')::int
    );
  end loop;

  return v_debt_id;
end;
$$;


--
-- Name: create_fixed_bill(text, numeric, integer, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_fixed_bill(p_name text, p_amount numeric, p_due_day integer, p_category text, p_payment_method text) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_id bigint;
begin
  insert into fixed_bills (user_id, name, expected_amount, due_day, category, payment_method)
  values (auth.uid(), p_name, p_amount, p_due_day, coalesce(p_category, 'Moradia'), p_payment_method)
  returning id into v_id;
  return v_id;
end;
$$;


--
-- Name: create_investment(text, text, bigint, numeric, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_investment(p_name text, p_category text, p_month_id bigint, p_amount numeric, p_note text DEFAULT NULL::text) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_inv_id bigint;
begin
  insert into investments (user_id, name, category)
  values (auth.uid(), p_name, p_category)
  returning id into v_inv_id;

  insert into investment_movements (investment_id, user_id, month_id, movement_type, amount, note)
  values (v_inv_id, auth.uid(), p_month_id, 'aporte_inicial', p_amount, p_note);

  return v_inv_id;
end;
$$;


--
-- Name: create_mock_portfolio_bulk(text, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_mock_portfolio_bulk(p_name text, p_source text, p_value_mode text, p_items jsonb) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_id bigint;
begin
  insert into mock_portfolios (user_id, name, source, value_mode)
  values (auth.uid(), p_name, p_source, p_value_mode)
  returning id into v_id;

  insert into mock_portfolio_items (mock_portfolio_id, user_id, asset_class, label, value)
  select v_id, auth.uid(), x.asset_class, x.label, x.value
  from jsonb_to_recordset(p_items) as x(asset_class text, label text, value numeric);

  return v_id;
end;
$$;


--
-- Name: create_month(text, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_month(p_name text, p_year integer, p_month integer) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_id       bigint;
  v_prev_id  bigint;
begin
  select id into v_id from months where name = p_name;
  if v_id is not null then
    return v_id;
  end if;

  select id into v_prev_id from months order by year desc, month desc limit 1;

  insert into months (user_id, name, year, month)
  values (auth.uid(), p_name, p_year, p_month)
  returning id into v_id;

  if v_prev_id is not null then
    insert into transactions (month_id, user_id, type, description, amount, category, card_id, imported)
    select v_id, auth.uid(), t.type, t.description, t.amount, t.category, t.card_id, t.imported
    from transactions t
    join credit_cards c on c.id = t.card_id
    where t.month_id = v_prev_id
      and t.type = 'saida_variavel'
      and t.card_id is not null
      and coalesce(t.is_expectation, false) = false
      and extract(day from t.created_at::date)::int > c.closing_day;
  end if;

  return v_id;
end;
$$;


--
-- Name: create_recurring_goal(text, numeric, numeric, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_recurring_goal(p_name text, p_target_amount numeric, p_monthly_amount numeric, p_installments jsonb) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_goal_id bigint;
  v_item    jsonb;
begin
  insert into goals (user_id, name, target_amount, saved_amount, monthly_amount)
  values (auth.uid(), p_name, p_target_amount, 0, p_monthly_amount)
  returning id into v_goal_id;

  for v_item in select * from jsonb_array_elements(coalesce(p_installments, '[]'::jsonb))
  loop
    insert into goal_installments (goal_id, user_id, installment_number, amount, due_year, due_month)
    values (
      v_goal_id, auth.uid(),
      (v_item->>'number')::int,
      (v_item->>'amount')::numeric,
      (v_item->>'year')::int,
      (v_item->>'month')::int
    );
  end loop;

  return v_goal_id;
end;
$$;


--
-- Name: delete_debt(bigint, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_debt(p_debt_id bigint, p_delete_expenses boolean DEFAULT false) RETURNS void
    LANGUAGE plpgsql
    AS $$
begin
  if p_delete_expenses then
    delete from transactions
    where id in (
      select expense_id from debt_installments
      where debt_id = p_debt_id and expense_id is not null
    );
  end if;
  delete from debts where id = p_debt_id;   -- cascade remove as parcelas
end;
$$;


--
-- Name: delete_fixed_bill(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_fixed_bill(p_bill_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
begin
  delete from fixed_bills where id = p_bill_id;
end;
$$;


--
-- Name: delete_goal_installment(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_goal_installment(p_inst_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
  v_inst  goal_installments;
  v_goal  goals;
  v_total numeric;
begin
  select * into v_inst from goal_installments where id = p_inst_id;
  if not found then return; end if;

  delete from goal_installments where id = p_inst_id;

  select * into v_goal from goals where id = v_inst.goal_id;
  if v_inst.contributed_at is not null then
    update goals set saved_amount = greatest(0, saved_amount - v_inst.amount) where id = v_inst.goal_id;
  end if;
  if v_goal.target_amount is not null and v_goal.schedule_type is distinct from 'custom' then
    select coalesce(sum(amount), 0) into v_total from goal_installments where goal_id = v_inst.goal_id;
    update goals set target_amount = v_total where id = v_inst.goal_id;
  end if;
end;
$$;


--
-- Name: delete_installment(bigint, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_installment(p_inst_id bigint, p_delete_expense boolean DEFAULT false) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
  v_inst            debt_installments;
  v_remaining_count int;
  v_remaining_total numeric;
begin
  select * into v_inst from debt_installments where id = p_inst_id;
  if not found then return; end if;

  if p_delete_expense and v_inst.expense_id is not null then
    delete from transactions where id = v_inst.expense_id;
  end if;

  delete from debt_installments where id = p_inst_id;

  select count(*), coalesce(sum(amount), 0) into v_remaining_count, v_remaining_total
  from debt_installments where debt_id = v_inst.debt_id;

  if v_remaining_count > 0 then
    update debts set total_amount = v_remaining_total where id = v_inst.debt_id;
  else
    delete from debts where id = v_inst.debt_id;
  end if;
end;
$$;


--
-- Name: delete_investment(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_investment(p_investment_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
begin
  delete from investment_movements where investment_id = p_investment_id;
  delete from investments where id = p_investment_id;
end;
$$;


--
-- Name: delete_remaining_card_purchase_installments(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_remaining_card_purchase_installments(p_purchase_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
begin
  delete from transactions
  where card_purchase_id = p_purchase_id and is_expectation = true;
end;
$$;


--
-- Name: delete_transaction(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_transaction(p_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
  v_old transactions;
begin
  select * into v_old from transactions where id = p_id;
  if not found then return; end if;

  if v_old.benefit_id is not null and not coalesce(v_old.is_expectation, false) then
    update benefit_cards set balance = balance + v_old.amount where id = v_old.benefit_id;
  end if;

  delete from transactions where id = p_id;
end;
$$;


--
-- Name: ensure_fixed_bill_instances(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ensure_fixed_bill_instances(p_year integer, p_month integer) RETURNS void
    LANGUAGE plpgsql
    AS $$
begin
  insert into fixed_bill_instances (bill_id, user_id, due_year, due_month, amount)
  select b.id, auth.uid(), p_year, p_month, b.expected_amount
  from fixed_bills b
  where b.user_id = auth.uid() and b.active
    and not exists (
      select 1 from fixed_bill_instances i
      where i.bill_id = b.id and i.due_year = p_year and i.due_month = p_month
    );
end;
$$;


--
-- Name: ensure_month(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ensure_month(p_year integer, p_month integer) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_id   bigint;
  v_name text;
  v_months text[] := array['Janeiro','Fevereiro','Março','Abril','Maio','Junho',
                           'Julho','Agosto','Setembro','Outubro','Novembro','Dezembro'];
begin
  v_name := v_months[p_month] || ' ' || p_year;
  select id into v_id from months where name = v_name;
  if v_id is not null then
    return v_id;
  end if;
  insert into months (user_id, name, year, month)
  values (auth.uid(), v_name, p_year, p_month)
  returning id into v_id;
  return v_id;
end;
$$;


--
-- Name: ensure_month(text, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ensure_month(p_name text, p_year integer, p_month integer) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_id bigint;
begin
  select id into v_id from months where name = p_name;
  if v_id is not null then
    return v_id;
  end if;
  insert into months (user_id, name, year, month)
  values (auth.uid(), p_name, p_year, p_month)
  returning id into v_id;
  return v_id;
end;
$$;


--
-- Name: get_balance_projection(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_balance_projection(p_month_id bigint) RETURNS json
    LANGUAGE plpgsql STABLE
    AS $$
declare
  v_year            int;
  v_month           int;
  v_today           date := current_date;
  v_end             date := (date_trunc('month', current_date) + interval '1 month - 1 day')::date;
  v_balance         numeric;
  v_first_date      date;
  v_first_balance   numeric;
  v_next_income_day int;
  r                 record;
begin
  select year, month into v_year, v_month
  from months
  where id = p_month_id and user_id = auth.uid();

  if v_year is null
     or v_year  <> extract(year from v_today)::int
     or v_month <> extract(month from v_today)::int then
    return null;
  end if;

  v_balance := get_saldo_acumulado(p_month_id);

  for r in
    select d::date as day,
           coalesce(sum(case when e.is_income then e.amount else 0 end), 0) as inc,
           coalesce(sum(case when e.is_income then 0 else e.amount end), 0) as outg
    from generate_series(v_today, v_end, interval '1 day') d
    left join get_calendar_events(v_today, v_end) e on e.event_date = d::date
    group by d
    order by d
  loop
    v_balance := v_balance + r.inc - r.outg;
    if v_balance < 0 and v_first_date is null then
      v_first_date    := r.day;
      v_first_balance := v_balance;
    end if;
  end loop;

  if v_first_date is null then
    return null;
  end if;

  select extract(day from min(e.event_date))::int into v_next_income_day
  from get_calendar_events(v_today, v_end) e
  where e.is_income and e.event_date > v_first_date;

  return json_build_object(
    'day', extract(day from v_first_date)::int,
    'balance', v_first_balance,
    'next_income_day', v_next_income_day
  );
end;
$$;


--
-- Name: get_benefit_balance_total(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_benefit_balance_total() RETURNS numeric
    LANGUAGE sql STABLE
    AS $$
  select coalesce(sum(balance), 0)
  from benefit_cards
  where archived_at is null;
$$;


--
-- Name: get_benefits_overview(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_benefits_overview() RETURNS TABLE(id bigint, name text, benefit_type text, balance numeric, renewal_day integer, recharge_amount numeric, recharge_mode text, color text, days_until_renewal integer)
    LANGUAGE sql STABLE
    AS $$
  select b.id, b.name, b.benefit_type, b.balance, b.renewal_day,
         b.recharge_amount, b.recharge_mode, b.color,
         _days_until_renewal(b.renewal_day)
  from benefit_cards b
  where b.archived_at is null
  order by b.created_at;
$$;


--
-- Name: get_calendar_events(date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_calendar_events(p_start date, p_end date) RETURNS TABLE(event_date date, source text, ref_table text, ref_id bigint, label text, amount numeric, is_income boolean, status text, raw_date date)
    LANGUAGE sql STABLE
    AS $$
  with months_span as (
    select m::date as m
    from generate_series(
      date_trunc('month', greatest(p_start, current_date)),
      date_trunc('month', p_end),
      interval '1 month') m
    where p_end >= current_date
  ),
  last_plan_before as (
    select ms.m,
      (select mp2.id
         from monthly_plans mp2
         join months mo2 on mo2.id = mp2.month_id
        where mp2.user_id = auth.uid()
          and make_date(mo2.year, mo2.month, 1) < ms.m
          and exists (select 1 from plan_income_items p3 where p3.plan_id = mp2.id)
        order by mo2.year desc, mo2.month desc
        limit 1) as plan_id
    from months_span ms
    where not exists (
      select 1
        from plan_income_items p4
        join monthly_plans mp4 on mp4.id = p4.plan_id
        join months mo4 on mo4.id = mp4.month_id
       where p4.user_id = auth.uid()
         and mo4.year = extract(year from ms.m)::int
         and mo4.month = extract(month from ms.m)::int)
  ),
  income_raw as (
    -- Entradas do plano do próprio mês
    select
      case when pii.is_last_business_day then _last_business_day(m.year, m.month)
           else make_date(m.year, m.month, least(pii.expected_day,
                  extract(day from (make_date(m.year, m.month, 1) + interval '1 month - 1 day'))::int))
      end as raw_date,
      'income'::text as source, pii.id as ref_id,
      case when pii.is_last_business_day then 'Entrada prevista (último dia útil)'
           else 'Entrada prevista' end as label,
      pii.amount as amount
    from plan_income_items pii
    join monthly_plans mp on mp.id = pii.plan_id
    join months m on m.id = mp.month_id
    where pii.user_id = auth.uid()

    union all
    -- Entradas repetidas do último plano (mês sem planejamento de renda)
    select
      case when pii.is_last_business_day
             then _last_business_day(extract(year from lp.m)::int, extract(month from lp.m)::int)
           else make_date(extract(year from lp.m)::int, extract(month from lp.m)::int, least(pii.expected_day,
                  extract(day from (lp.m + interval '1 month - 1 day'))::int))
      end,
      'income_projected', pii.id,
      case when pii.is_last_business_day then 'Entrada prevista (último dia útil, repete o último plano)'
           else 'Entrada prevista (repete o último plano)' end,
      pii.amount
    from last_plan_before lp
    join plan_income_items pii on pii.plan_id = lp.plan_id
  ),
  income_open as (
    -- Tira a entrada prevista que já foi recebida (lançamento real parecido,
    -- até 7 dias antes ou depois); a atrasada há até 7 dias vai pra hoje.
    select
      case when ir.raw_date < current_date then current_date else ir.raw_date end as raw_date,
      ir.source, ir.ref_id, ir.label, ir.amount,
      ir.raw_date < current_date as late,
      ir.raw_date as orig_date
    from income_raw ir
    where not exists (
        select 1 from transactions t
         where t.user_id = auth.uid()
           and coalesce(t.is_expectation, false) = false
           and coalesce(t.is_investment_movement, false) = false
           and t.type in ('entrada_fixa', 'entrada_variavel')
           and t.payment_date between ir.raw_date - 7 and ir.raw_date + 7
           and t.amount between ir.amount * 0.8 and ir.amount * 1.2)
      and (ir.raw_date >= current_date - 7)
      and not exists (
        select 1 from plan_income_receipts rc
         where rc.user_id = auth.uid() and rc.expected_date = ir.raw_date
           and abs(rc.amount - ir.amount) < 0.01)
    union all
    -- Entrada antiga (mais de 7 dias), sem lançamento: fica na data original
    select ir.raw_date, ir.source, ir.ref_id, ir.label, ir.amount, false, ir.raw_date
    from income_raw ir
    where ir.raw_date < current_date - 7
      and not exists (
        select 1 from plan_income_receipts rc
         where rc.user_id = auth.uid() and rc.expected_date = ir.raw_date
           and abs(rc.amount - ir.amount) < 0.01)
      and not exists (
        select 1 from transactions t
         where t.user_id = auth.uid()
           and coalesce(t.is_expectation, false) = false
           and coalesce(t.is_investment_movement, false) = false
           and t.type in ('entrada_fixa', 'entrada_variavel')
           and t.payment_date between ir.raw_date - 7 and ir.raw_date + 7
           and t.amount between ir.amount * 0.8 and ir.amount * 1.2)
  ),
  raw as (
    -- Contas fixas pendentes (instância já criada)
    select
      make_date(fbi.due_year, fbi.due_month, least(fb.due_day,
        extract(day from (make_date(fbi.due_year, fbi.due_month, 1) + interval '1 month - 1 day'))::int)) as raw_date,
      'fixed_bill'::text as source, 'fixed_bill_instances'::text as ref_table,
      fbi.id as ref_id, fb.name as label, fbi.amount as amount, false as is_income
    from fixed_bill_instances fbi
    join fixed_bills fb on fb.id = fbi.bill_id
    where fbi.user_id = auth.uid() and fbi.paid_at is null

    union all
    -- Contas fixas projetadas (mês sem instância criada ainda)
    select
      make_date(extract(year from ms.m)::int, extract(month from ms.m)::int, least(fb.due_day,
        extract(day from (ms.m + interval '1 month - 1 day'))::int)),
      'fixed_bill_projected', 'fixed_bills', fb.id, fb.name, fb.expected_amount, false
    from months_span ms
    join fixed_bills fb on fb.user_id = auth.uid() and fb.active
      and date_trunc('month', fb.created_at)::date <= ms.m
    where not exists (
      select 1 from fixed_bill_instances i
       where i.bill_id = fb.id
         and i.due_year = extract(year from ms.m)::int
         and i.due_month = extract(month from ms.m)::int)

    union all
    -- Parcelas de dívida (dia da dívida, ou dia 1)
    select
      make_date(di.due_year, di.due_month, least(coalesce(d.due_day, 1),
        extract(day from (make_date(di.due_year, di.due_month, 1) + interval '1 month - 1 day'))::int)),
      'debt', 'debt_installments', di.id, d.description, di.amount, false
    from debt_installments di
    join debts d on d.id = di.debt_id
    where di.user_id = auth.uid() and di.paid_at is null

    union all
    -- Parcelas de meta (dia da parcela, senão dia da meta, senão dia 1)
    select
      make_date(gi.due_year, gi.due_month, least(coalesce(gi.due_day, g.due_day, 1),
        extract(day from (make_date(gi.due_year, gi.due_month, 1) + interval '1 month - 1 day'))::int)),
      'goal', 'goal_installments', gi.id, g.name, gi.amount, false
    from goal_installments gi
    join goals g on g.id = gi.goal_id
    where gi.user_id = auth.uid() and gi.contributed_at is null

    union all
    -- Fatura de cartão já fechada, ainda não paga
    select x.due_date, 'card_invoice', 'credit_cards', c.id, c.name || ' (fatura)', x.total, false
    from credit_cards c
    cross join lateral (
      select
        coalesce((select sum(t.amount) from transactions t
                  where t.user_id = auth.uid() and t.card_id = c.id
                    and t.type = 'saida_variavel' and coalesce(t.is_expectation, false) = false
                    and t.invoice_id is null and t.payment_date < _cycle_start(c.closing_day)), 0) as total,
        _cycle_due_date(c.closing_day, c.due_day) as due_date
    ) x
    where c.user_id = auth.uid() and x.total > 0

    union all
    -- Fatura do ciclo ainda aberto, no vencimento projetado
    select x.due_date, 'card_invoice_open', 'credit_cards', c.id, c.name || ' (fatura em aberto)', x.total, false
    from credit_cards c
    cross join lateral (
      select
        coalesce((select sum(t.amount) from transactions t
                  where t.user_id = auth.uid() and t.card_id = c.id
                    and t.type = 'saida_variavel' and coalesce(t.is_expectation, false) = false
                    and t.invoice_id is null and t.payment_date >= _cycle_start(c.closing_day)), 0) as total,
        _next_cycle_due_date(c.closing_day, c.due_day) as due_date
    ) x
    where c.user_id = auth.uid() and x.total > 0

    union all
    -- Previstos avulsos e parcelas futuras de cartão
    select case when t.card_id is not null
                then coalesce((select _card_due_for(c.closing_day, c.due_day, t.payment_date)
                                 from credit_cards c where c.id = t.card_id), t.payment_date)
                else t.payment_date end,
      case when t.card_purchase_id is not null then 'card_installment' else 'expectation' end,
      'transactions', t.id, t.description, t.amount,
      t.type in ('entrada_fixa', 'entrada_variavel')
    from transactions t
    where t.user_id = auth.uid() and t.is_expectation = true and t.payment_date is not null
  ),
  placed as (
    select
      case when not is_income and raw_date < current_date then current_date else raw_date end as event_date,
      source, ref_table, ref_id, label, amount, is_income,
      case when raw_date < current_date then 'overdue' else 'pending' end as status,
      raw_date
    from raw
    union all
    select raw_date, source, 'plan_income_items', ref_id, label, amount, true,
           case when late then 'overdue' else 'pending' end,
           orig_date
    from income_open
  )
  select event_date, source, ref_table, ref_id, label, amount, is_income, status, raw_date
  from placed
  where event_date between p_start and p_end
$$;


--
-- Name: get_card_invoices(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_card_invoices(p_card_id bigint) RETURNS TABLE(id bigint, cycle_start date, due_date date, total numeric, paid_at timestamp with time zone, auto_settled boolean)
    LANGUAGE sql STABLE
    AS $$
  select id, cycle_start, due_date, total, paid_at, auto_settled
  from card_invoices
  where card_id = p_card_id
  order by cycle_start desc;
$$;


--
-- Name: get_cards_overview(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_cards_overview(p_month_id bigint) RETURNS TABLE(id bigint, name text, card_limit numeric, due_day integer, closing_day integer, color text, spent numeric, paid numeric, unpaid numeric, available numeric, days_until_closing integer, days_until_due integer, cycle_open boolean)
    LANGUAGE plpgsql STABLE
    AS $$
begin
  return query
  select
    c.id,
    c.name,
    c."limit" as card_limit,
    c.due_day,
    c.closing_day,
    c.color,
    case when coalesce(closed_spend.total, 0) > 0 then closed_spend.total
         else coalesce(open_spend.total, 0) end as spent,
    coalesce(pay.total, 0) as paid,
    coalesce(closed_spend.total, 0) as unpaid,
    case when c."limit" > 0
         then greatest(0, c."limit" - (coalesce(open_spend.total, 0) + coalesce(closed_spend.total, 0)))
         else null end as available,
    _days_until(c.closing_day) as days_until_closing,
    _days_until(c.due_day) as days_until_due,
    (coalesce(closed_spend.total, 0) <= 0) as cycle_open
  from credit_cards c
  cross join lateral (
    select _cycle_start(c.closing_day) as cycle_start
  ) win
  left join lateral (
    -- ciclo aberto, ainda acumulando (compras reais desde o último fechamento)
    select sum(t.amount) as total
    from transactions t
    where t.card_id = c.id
      and t.type = 'saida_variavel'
      and coalesce(t.is_expectation, false) = false
      and t.invoice_id is null
      and t.payment_date >= win.cycle_start
  ) open_spend on true
  left join lateral (
    -- fatura fechada, ainda não paga nem vencida
    select sum(t.amount) as total
    from transactions t
    where t.card_id = c.id
      and t.type = 'saida_variavel'
      and coalesce(t.is_expectation, false) = false
      and t.invoice_id is null
      and t.payment_date < win.cycle_start
  ) closed_spend on true
  left join lateral (
    -- credit_card_payments não é mais escrita por nenhum fluxo real de
    -- pagamento (pagamento agora é via invoice_id) -- mantido só por
    -- compatibilidade de schema, deve ficar sempre 0.
    select sum(p.amount) as total
    from credit_card_payments p
    where p.card_id = c.id
  ) pay on true
  order by c.created_at;
end;
$$;


--
-- Name: get_debit_cards_overview(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_debit_cards_overview(p_month_id bigint) RETURNS TABLE(id bigint, name text, color text, spent numeric)
    LANGUAGE sql STABLE
    AS $$
  select
    d.id, d.name, d.color,
    coalesce(sum(t.amount) filter (
      where t.type = 'saida_variavel' and coalesce(t.is_expectation, false) = false
    ), 0) as spent
  from debit_cards d
  left join transactions t
    on t.debit_card_id = d.id and t.month_id = p_month_id
  group by d.id, d.name, d.color
  order by d.created_at;
$$;


--
-- Name: get_debt_overview(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_debt_overview() RETURNS json
    LANGUAGE plpgsql STABLE
    AS $$
declare
  v_total_aberto numeric := 0;
  v_n_atrasadas  int := 0;
  v_today        date := current_date;
  v_future       json[] := array[]::json[];
  v_y int; v_m int; v_total numeric; i int;
begin
  select coalesce(sum(amount), 0) into v_total_aberto
  from debt_installments where paid_at is null;

  select count(*) into v_n_atrasadas
  from debt_installments
  where paid_at is null
    and (due_year, due_month) < (extract(year from v_today)::int, extract(month from v_today)::int);

  v_y := extract(year from v_today)::int;
  v_m := extract(month from v_today)::int;
  for i in 1..6 loop
    select coalesce(sum(amount), 0) into v_total
    from debt_installments
    where paid_at is null and due_year = v_y and due_month = v_m;
    v_future := v_future || json_build_object('year', v_y, 'month', v_m, 'total', v_total);
    if v_m = 12 then v_y := v_y + 1; v_m := 1; else v_m := v_m + 1; end if;
  end loop;

  return json_build_object(
    'total_aberto', v_total_aberto,
    'n_atrasadas',  v_n_atrasadas,
    'future',       array_to_json(v_future)
  );
end;
$$;


--
-- Name: get_expenses_by_category(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_expenses_by_category(p_month_id bigint) RETURNS TABLE(category text, total numeric)
    LANGUAGE sql STABLE
    AS $$
  select coalesce(t.category, 'Outros') as category, sum(t.amount) as total
  from transactions t
  where t.month_id = p_month_id
    and t.type in ('saida_fixa', 'saida_variavel')
    and coalesce(t.is_expectation, false) = false
    and t.benefit_id is null
  group by coalesce(t.category, 'Outros')
  order by sum(t.amount) desc;
$$;


--
-- Name: get_expenses_by_payment_method(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_expenses_by_payment_method(p_month_id bigint) RETURNS TABLE(payment_method text, total numeric)
    LANGUAGE sql STABLE
    AS $$
  select coalesce(t.payment_method, 'outro') as payment_method, sum(t.amount) as total
  from transactions t
  where t.month_id = p_month_id
    and t.type in ('saida_fixa', 'saida_variavel')
    and coalesce(t.is_expectation, false) = false
  group by coalesce(t.payment_method, 'outro')
  order by sum(t.amount) desc;
$$;


--
-- Name: get_fixed_bill_watch_data(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_fixed_bill_watch_data(p_months integer DEFAULT 2) RETURNS json
    LANGUAGE sql STABLE
    AS $$
  select json_build_object(
    'bills', (
      select coalesce(json_agg(json_build_object(
        'id', id,
        'name', name,
        'amount', expected_amount
      )), '[]'::json)
      from fixed_bills
      where user_id = auth.uid()
        and active
        and created_at < now() - (greatest(p_months, 1) || ' months')::interval
    ),
    'transactions', (
      select coalesce(json_agg(json_build_object(
        'description', coalesce(import_raw, description),
        'amount', amount,
        'payment_date', payment_date
      )), '[]'::json)
      from transactions
      where user_id = auth.uid()
        and imported
        and type in ('saida_fixa', 'saida_variavel')
        and coalesce(is_expectation, false) = false
        and payment_date is not null
        and payment_date >= (current_date - (greatest(p_months, 1) || ' months')::interval)
    )
  );
$$;


--
-- Name: get_future_commitments(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_future_commitments(p_months integer DEFAULT 6) RETURNS TABLE(year integer, month integer, card_total numeric, debt_total numeric, bills_total numeric, grand_total numeric)
    LANGUAGE plpgsql STABLE
    AS $$
declare
  v_today date := date_trunc('month', current_date);
begin
  return query
  with months_series as (
    select extract(year from d)::int as yr, extract(month from d)::int as mo
    from generate_series(v_today, v_today + ((greatest(p_months, 1) - 1) || ' months')::interval, interval '1 month') d
  ),
  -- Fatura fechada de cada cartão, ainda não paga nem vencida, rotulada
  -- pelo mês em que aquele ciclo começou (menor payment_date do lote).
  open_bill_raw as (
    select
      c.id,
      sum(t.amount) as total,
      min(t.payment_date) as min_date
    from credit_cards c
    join transactions t on t.card_id = c.id
      and t.type = 'saida_variavel'
      and coalesce(t.is_expectation, false) = false
      and t.invoice_id is null
      and t.payment_date < _cycle_start(c.closing_day)
    group by c.id
  ),
  open_bill_agg as (
    select
      extract(year from greatest(coalesce(min_date, v_today), v_today))::int as yr,
      extract(month from greatest(coalesce(min_date, v_today), v_today))::int as mo,
      sum(total) as total
    from open_bill_raw
    where total > 0
    group by 1, 2
  ),
  -- Parcelas futuras previstas (mês do próprio parcelamento, escolhido
  -- pelo usuário na hora de criar a compra) — não pega a parcela do mês
  -- corrente (is_expectation=false), essa já está no open_bill_agg.
  installment_agg as (
    select extract(year from t.payment_date)::int as yr,
           extract(month from t.payment_date)::int as mo,
           sum(t.amount) as total
    from transactions t
    where t.card_purchase_id is not null and t.is_expectation and t.payment_date is not null
    group by 1, 2
  ),
  card_agg as (
    select coalesce(o.yr, i.yr) as yr, coalesce(o.mo, i.mo) as mo,
           coalesce(o.total, 0) + coalesce(i.total, 0) as total
    from open_bill_agg o
    full outer join installment_agg i on i.yr = o.yr and i.mo = o.mo
  ),
  debt_agg as (
    select due_year as yr, due_month as mo, sum(amount) as total
    from debt_installments
    where paid_at is null
    group by 1, 2
  ),
  bills_agg as (
    select due_year as yr, due_month as mo, sum(amount) as total
    from fixed_bill_instances
    where paid_at is null
    group by 1, 2
  )
  select
    ms.yr, ms.mo,
    coalesce(c.total, 0) as card_total,
    coalesce(d.total, 0) as debt_total,
    coalesce(b.total, 0) as bills_total,
    coalesce(c.total, 0) + coalesce(d.total, 0) + coalesce(b.total, 0) as grand_total
  from months_series ms
  left join card_agg  c on c.yr = ms.yr and c.mo = ms.mo
  left join debt_agg  d on d.yr = ms.yr and d.mo = ms.mo
  left join bills_agg b on b.yr = ms.yr and b.mo = ms.mo
  order by ms.yr, ms.mo;
end;
$$;


--
-- Name: get_livre_para_gastar(integer, numeric, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_livre_para_gastar(p_horizon_days integer DEFAULT 45, p_extra_amount numeric DEFAULT 0, p_extra_date date DEFAULT NULL::date) RETURNS json
    LANGUAGE plpgsql STABLE
    AS $$
declare
  v_days      int  := greatest(coalesce(p_horizon_days, 45), 1);
  v_today     date := current_date;
  v_end       date := current_date + (greatest(coalesce(p_horizon_days, 45), 1) - 1);
  v_extra_day date := greatest(coalesce(p_extra_date, current_date), current_date);
  v_extra     numeric := greatest(coalesce(p_extra_amount, 0), 0);
  v_month_id  bigint;
  v_start     numeric;
  v_balance   numeric;
  v_min       numeric;
  v_min_day   date;
  v_limit     numeric;
  v_t         int := 0;
  v_in        numeric := 0;
  v_out       numeric := 0;
  v_outg      numeric;
  v_first_neg date;
  r           record;
begin
  select id into v_month_id
  from months
  where user_id = auth.uid()
    and (year, month) <= (extract(year from v_today)::int, extract(month from v_today)::int)
  order by year desc, month desc
  limit 1;

  if v_month_id is null then
    return null;
  end if;

  v_start   := get_saldo_acumulado(v_month_id);
  v_balance := v_start;

  for r in
    select d::date as day,
           coalesce(sum(case when e.is_income then e.amount else 0 end), 0) as inc,
           coalesce(sum(case when e.is_income then 0 else e.amount end), 0) as outg
    from generate_series(v_today, v_end, interval '1 day') d
    left join get_calendar_events(v_today, v_end) e on e.event_date = d::date
    group by d
    order by d
  loop
    v_t    := v_t + 1;
    v_outg := r.outg + case when r.day = v_extra_day then v_extra else 0 end;
    v_balance := v_balance + r.inc - v_outg;
    v_in      := v_in + r.inc;
    v_out     := v_out + v_outg;
    if v_balance < 0 and v_first_neg is null then
      v_first_neg := r.day;
    end if;
    if v_min is null or v_balance < v_min then
      v_min     := v_balance;
      v_min_day := r.day;
    end if;
    if v_limit is null or v_balance / v_t < v_limit then
      v_limit := v_balance / v_t;
    end if;
  end loop;

  return json_build_object(
    'saldo_atual',  v_start,
    'livre',        greatest(0, v_min),
    'limite_dia',   greatest(0, v_limit),
    'saldo_minimo', v_min,
    'dia_critico',  v_min_day,
    'primeiro_negativo', v_first_neg,
    'entradas',     v_in,
    'saidas',       v_out,
    'dias',         v_days,
    'sem_renda',    v_in = 0
  );
end;
$$;


--
-- Name: get_livre_para_gastar_as(uuid, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_livre_para_gastar_as(p_user_id uuid, p_horizon_days integer DEFAULT 45) RETURNS json
    LANGUAGE plpgsql
    AS $$
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'não autorizado';
  end if;
  perform set_config('request.jwt.claim.sub', p_user_id::text, true);
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user_id, 'role', 'service_role')::text, true);
  return get_livre_para_gastar(p_horizon_days);
end;
$$;


--
-- Name: get_month_debt_totals(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_month_debt_totals(p_month_id bigint) RETURNS TABLE(category text, total numeric)
    LANGUAGE sql STABLE
    AS $$
  select coalesce(d.category, 'Dívidas') as category, sum(di.amount) as total
  from debt_installments di
  join debts d on d.id = di.debt_id
  where di.paid_at is null
    and di.due_year  = (select year  from months where id = p_month_id)
    and di.due_month = (select month from months where id = p_month_id)
  group by coalesce(d.category, 'Dívidas');
$$;


--
-- Name: get_month_income(bigint, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_month_income(p_month_id bigint, p_include_expectations boolean DEFAULT false) RETURNS numeric
    LANGUAGE sql STABLE
    AS $$
  select coalesce(sum(amount), 0)
  from transactions
  where month_id = p_month_id
    and type in ('entrada_fixa', 'entrada_variavel')
    and (p_include_expectations or coalesce(is_expectation, false) = false);
$$;


--
-- Name: get_month_investment_net(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_month_investment_net(p_month_id bigint) RETURNS numeric
    LANGUAGE sql STABLE
    AS $$
  select coalesce(sum(
    case when movement_type = 'saque' then -amount else amount end
  ), 0)
  from investment_movements
  where month_id = p_month_id;
$$;


--
-- Name: get_month_real_flow(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_month_real_flow(p_month_id bigint) RETURNS TABLE(entradas numeric, saidas numeric)
    LANGUAGE plpgsql STABLE
    AS $$
declare
  real_ef numeric := 0; real_ev numeric := 0; real_sf numeric := 0; real_sv numeric := 0;
  r record;
begin
  for r in
    select type,
           coalesce(amount, 0) as amount,
           card_id, benefit_id,
           coalesce(is_expectation, false) as is_exp
    from transactions
    where month_id = p_month_id
  loop
    if r.type not in ('entrada_fixa', 'entrada_variavel', 'saida_fixa', 'saida_variavel') then
      continue;
    end if;
    if r.card_id is not null and r.type = 'saida_variavel' then
      continue;
    end if;
    if r.benefit_id is not null and r.type in ('saida_fixa', 'saida_variavel') then
      continue;
    end if;
    if r.is_exp then
      continue;
    end if;

    if    r.type = 'entrada_fixa'     then real_ef := real_ef + r.amount;
    elsif r.type = 'entrada_variavel' then real_ev := real_ev + r.amount;
    elsif r.type = 'saida_fixa'       then real_sf := real_sf + r.amount;
    elsif r.type = 'saida_variavel'   then real_sv := real_sv + r.amount;
    end if;
  end loop;

  entradas := real_ef + real_ev;
  saidas   := real_sf + real_sv;
  return next;
end;
$$;


--
-- Name: get_month_summary(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_month_summary(p_month_id bigint) RETURNS json
    LANGUAGE plpgsql STABLE
    AS $$
declare
  -- "Exibição" (cards Entradas/Saídas) -- pula is_investment_movement
  disp_ef numeric := 0; disp_ev numeric := 0; disp_sf numeric := 0; disp_sv numeric := 0;
  -- "Completo" (Saldo) -- inclui tudo, igual sempre foi
  full_ef numeric := 0; full_ev numeric := 0; full_sf numeric := 0; full_sv numeric := 0;
  proj_ef numeric := 0; proj_ev numeric := 0; proj_sf numeric := 0; proj_sv numeric := 0;
  n_exp int := 0;
  inv_net numeric := 0;
  total_entradas numeric; total_saidas numeric; saldo numeric;
  full_entradas numeric; full_saidas numeric;
  proj_entradas numeric; proj_saidas numeric; saldo_projetado numeric;
  saldo_acumulado numeric;
  r record;
begin
  for r in
    select type,
           coalesce(amount, 0) as amount,
           card_id, benefit_id,
           coalesce(is_investment_movement, false) as is_inv,
           coalesce(is_expectation, false) as is_exp
    from transactions
    where month_id = p_month_id
  loop
    if r.type not in ('entrada_fixa', 'entrada_variavel', 'saida_fixa', 'saida_variavel') then
      continue;
    end if;
    if r.card_id is not null and r.type = 'saida_variavel' then
      continue;
    end if;
    if r.benefit_id is not null and r.type in ('saida_fixa', 'saida_variavel') then
      continue;
    end if;

    if r.is_exp then
      n_exp := n_exp + 1;
      if    r.type = 'entrada_fixa'     then proj_ef := proj_ef + r.amount;
      elsif r.type = 'entrada_variavel' then proj_ev := proj_ev + r.amount;
      elsif r.type = 'saida_fixa'       then proj_sf := proj_sf + r.amount;
      elsif r.type = 'saida_variavel'   then proj_sv := proj_sv + r.amount;
      end if;
    else
      -- Completo: sempre soma (alimenta o Saldo)
      if    r.type = 'entrada_fixa'     then full_ef := full_ef + r.amount;
      elsif r.type = 'entrada_variavel' then full_ev := full_ev + r.amount;
      elsif r.type = 'saida_fixa'       then full_sf := full_sf + r.amount;
      elsif r.type = 'saida_variavel'   then full_sv := full_sv + r.amount;
      end if;

      -- Exibição: pula aporte/resgate de investimento (alimenta os cards)
      if r.is_inv then
        continue;
      end if;
      if    r.type = 'entrada_fixa'     then disp_ef := disp_ef + r.amount;
      elsif r.type = 'entrada_variavel' then disp_ev := disp_ev + r.amount;
      elsif r.type = 'saida_fixa'       then disp_sf := disp_sf + r.amount;
      elsif r.type = 'saida_variavel'   then disp_sv := disp_sv + r.amount;
      end if;
    end if;
  end loop;

  inv_net := get_month_investment_net(p_month_id);

  total_entradas  := disp_ef + disp_ev;
  total_saidas    := disp_sf + disp_sv;
  full_entradas   := full_ef + full_ev;
  full_saidas     := full_sf + full_sv;
  saldo           := full_entradas - full_saidas;
  proj_entradas   := full_entradas + proj_ef + proj_ev;
  proj_saidas     := full_saidas   + proj_sf + proj_sv;
  saldo_projetado := proj_entradas - proj_saidas;
  saldo_acumulado := get_saldo_acumulado(p_month_id);

  return json_build_object(
    'entrada_fixa', disp_ef, 'entrada_variavel', disp_ev,
    'saida_fixa', disp_sf, 'saida_variavel', disp_sv,
    'total_entradas', total_entradas,
    'total_saidas', total_saidas,
    'total_investimentos', inv_net,
    'saldo', saldo,
    'saldo_projetado', saldo_projetado,
    'saldo_acumulado', saldo_acumulado,
    'n_expectations', n_exp,
    'has_expectations', n_exp > 0
  );
end;
$$;


--
-- Name: get_pending_fixed_bills_total(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_pending_fixed_bills_total(p_year integer, p_month integer) RETURNS numeric
    LANGUAGE sql STABLE
    AS $$
  select coalesce(sum(amount), 0)
  from fixed_bill_instances
  where due_year = p_year and due_month = p_month and paid_at is null;
$$;


--
-- Name: get_saldo_acumulado(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_saldo_acumulado(p_month_id bigint) RETURNS numeric
    LANGUAGE plpgsql STABLE
    AS $$
declare
  v_user_id uuid; v_year int; v_month int;
  v_anchor_id bigint; v_anchor_year int; v_anchor_month int; v_anchor_balance numeric;
  v_total numeric := 0;
  m record; f record;
begin
  select user_id, year, month into v_user_id, v_year, v_month from months where id = p_month_id;
  if v_user_id is null then
    return 0;
  end if;

  select id, year, month, opening_balance
    into v_anchor_id, v_anchor_year, v_anchor_month, v_anchor_balance
  from months
  where user_id = v_user_id
    and opening_balance is not null
    and (year, month) <= (v_year, v_month)
  order by year desc, month desc
  limit 1;

  if v_anchor_id is null then
    select id, year, month into v_anchor_id, v_anchor_year, v_anchor_month
    from months
    where user_id = v_user_id
    order by year asc, month asc
    limit 1;
    v_anchor_balance := 0;
  end if;

  if v_anchor_id is null then
    return 0;
  end if;

  v_total := v_anchor_balance;
  for m in
    select id from months
    where user_id = v_user_id
      and (year, month) >= (v_anchor_year, v_anchor_month)
      and (year, month) <= (v_year, v_month)
    order by year asc, month asc
  loop
    select entradas, saidas into f from get_month_real_flow(m.id);
    v_total := v_total + f.entradas - f.saidas;
  end loop;

  return v_total;
end;
$$;


--
-- Name: get_total_investments(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_total_investments() RETURNS numeric
    LANGUAGE sql STABLE
    AS $$
  select coalesce(sum(
    case when movement_type = 'saque' then -amount else amount end
  ), 0)
  from investment_movements;
$$;


--
-- Name: import_transactions_bulk(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.import_transactions_bulk(p_rows jsonb) RETURNS SETOF bigint
    LANGUAGE plpgsql
    AS $$
declare
  r record;
  v_id bigint;
begin
  for r in
    select * from jsonb_to_recordset(p_rows) as x(
      month_id       bigint,
      type           text,
      description    text,
      amount         numeric,
      category       text,
      payment_method text,
      payment_date   date,
      payment_time   time,
      card_id        bigint,
      benefit_id     bigint,
      debit_card_id  bigint,
      import_raw     text,
      is_investment_movement boolean
    )
  loop
    v_id := add_transaction(
      r.month_id, r.type, r.description, r.amount, r.category,
      r.card_id, r.benefit_id, false, r.debit_card_id, r.payment_method,
      r.payment_date, r.payment_time
    );
    update transactions
    set imported = true,
        import_raw = r.import_raw,
        is_investment_movement = coalesce(r.is_investment_movement, false)
    where id = v_id;
    return next v_id;
  end loop;
end;
$$;


--
-- Name: pay_card_bill(bigint, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pay_card_bill(p_card_id bigint, p_month_id bigint) RETURNS numeric
    LANGUAGE plpgsql
    AS $$
declare
  v_card credit_cards;
  v_cycle_start date;
  v_due date;
  v_total numeric := 0;
  v_min_date date;
  v_invoice_id bigint;
begin
  select * into v_card from credit_cards where id = p_card_id;
  if not found then return 0; end if;

  v_cycle_start := _cycle_start(v_card.closing_day);
  v_due := _cycle_due_date(v_card.closing_day, v_card.due_day);

  select coalesce(sum(amount), 0), min(payment_date) into v_total, v_min_date
  from transactions
  where card_id = p_card_id
    and type = 'saida_variavel'
    and coalesce(is_expectation, false) = false
    and invoice_id is null
    and payment_date < v_cycle_start;

  if v_total <= 0 then
    return 0;
  end if;

  insert into card_invoices (user_id, card_id, cycle_start, due_date, total, paid_at, auto_settled)
  values (auth.uid(), p_card_id, coalesce(v_min_date, v_due), v_due, v_total, now(), false)
  returning id into v_invoice_id;

  update transactions
  set invoice_id = v_invoice_id
  where card_id = p_card_id
    and type = 'saida_variavel'
    and coalesce(is_expectation, false) = false
    and invoice_id is null
    and payment_date < v_cycle_start;

  return v_total;
end;
$$;


--
-- Name: pay_fixed_bill_instance(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pay_fixed_bill_instance(p_instance_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
begin
  update fixed_bill_instances set paid_at = now()
  where id = p_instance_id;
end;
$$;


--
-- Name: pay_installment(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pay_installment(p_inst_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
begin
  update debt_installments
  set paid_at = now(), expense_id = null
  where id = p_inst_id;
end;
$$;


--
-- Name: recompute_cutoff_months(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.recompute_cutoff_months(p_cutoff_day integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare
  r record;
  v_y int;
  v_m int;
  v_target_id bigint;
  v_month_names text[] := array['Janeiro','Fevereiro','Março','Abril','Maio','Junho',
                                 'Julho','Agosto','Setembro','Outubro','Novembro','Dezembro'];
  v_moved int := 0;
begin
  for r in
    select id, month_id, payment_date from transactions
    where user_id = auth.uid() and imported = true and payment_date is not null
  loop
    select y, m into v_y, v_m from billing_month(r.payment_date, p_cutoff_day);

    select id into v_target_id from months
    where user_id = auth.uid() and year = v_y and month = v_m;

    if v_target_id is null then
      v_target_id := ensure_month(v_month_names[v_m] || ' ' || v_y::text, v_y, v_m);
    end if;

    if v_target_id != r.month_id then
      update transactions set month_id = v_target_id where id = r.id;
      v_moved := v_moved + 1;
    end if;
  end loop;
  return v_moved;
end;
$$;


--
-- Name: save_plan(bigint, numeric, jsonb, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.save_plan(p_month_id bigint, p_income numeric, p_items jsonb, p_income_items jsonb DEFAULT '[]'::jsonb) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
declare
  v_plan_id bigint;
  v_is_new  boolean;
  v_year    int;
  v_month   int;
  v_item    jsonb;
begin
  select id into v_plan_id from monthly_plans where month_id = p_month_id;
  v_is_new := v_plan_id is null;

  if v_is_new then
    insert into monthly_plans (month_id, user_id, income)
    values (p_month_id, auth.uid(), p_income)
    returning id into v_plan_id;

    select year, month into v_year, v_month from months where id = p_month_id;
    if found then
      update monthly_plans mp
      set status = 'fechado'
      from months m
      where mp.month_id = m.id
        and mp.status = 'ativo'
        and mp.id <> v_plan_id
        and (m.year, m.month) < (v_year, v_month);
    end if;
  else
    update monthly_plans
    set income = p_income, updated_at = now()
    where id = v_plan_id;

    delete from monthly_plan_items where plan_id = v_plan_id;
  end if;

  for v_item in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb))
  loop
    insert into monthly_plan_items (
      plan_id, user_id, category, suggested_amount, planned_amount,
      is_eventual, is_mandatory
    ) values (
      v_plan_id,
      auth.uid(),
      v_item->>'category',
      nullif(v_item->>'suggested_amount', '')::numeric,
      coalesce((v_item->>'planned_amount')::numeric, 0),
      coalesce((v_item->>'is_eventual')::boolean, false),
      coalesce((v_item->>'is_mandatory')::boolean, false)
    );
  end loop;

  delete from plan_income_items where plan_id = v_plan_id;
  for v_item in select * from jsonb_array_elements(coalesce(p_income_items, '[]'::jsonb))
  loop
    insert into plan_income_items (plan_id, user_id, amount, expected_day, is_last_business_day)
    values (
      v_plan_id,
      auth.uid(),
      (v_item->>'amount')::numeric,
      (v_item->>'expected_day')::int,
      coalesce((v_item->>'is_last_business_day')::boolean, false)
    );
  end loop;

  return v_plan_id;
end;
$$;


--
-- Name: settle_due_card_invoices(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.settle_due_card_invoices() RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare
  v_count int := 0;
  v_card record;
  v_total numeric;
  v_due date;
  v_cycle_start date;
  v_min_date date;
  v_invoice_id bigint;
begin
  for v_card in select * from credit_cards where user_id = auth.uid() loop
    v_due := _cycle_due_date(v_card.closing_day, v_card.due_day);
    if v_due > current_date then
      continue; -- ainda não venceu, não mexe
    end if;

    v_cycle_start := _cycle_start(v_card.closing_day);

    select coalesce(sum(amount), 0), min(payment_date) into v_total, v_min_date
    from transactions
    where card_id = v_card.id
      and type = 'saida_variavel'
      and coalesce(is_expectation, false) = false
      and invoice_id is null
      and payment_date < v_cycle_start;

    if v_total <= 0 then
      continue;
    end if;

    insert into card_invoices (user_id, card_id, cycle_start, due_date, total, paid_at, auto_settled)
    values (auth.uid(), v_card.id, coalesce(v_min_date, v_due), v_due, v_total, v_due::timestamptz, true)
    returning id into v_invoice_id;

    update transactions
    set invoice_id = v_invoice_id
    where card_id = v_card.id
      and type = 'saida_variavel'
      and coalesce(is_expectation, false) = false
      and invoice_id is null
      and payment_date < v_cycle_start;

    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;


--
-- Name: sync_debts_into_plan(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sync_debts_into_plan(p_month_id bigint) RETURNS boolean
    LANGUAGE plpgsql
    AS $$
declare
  v_plan    monthly_plans;
  v_changed boolean := false;
  v_row     record;
  v_item    monthly_plan_items;
begin
  select * into v_plan from monthly_plans where month_id = p_month_id;
  if not found or v_plan.status <> 'ativo' then
    return false;
  end if;

  for v_row in select * from get_month_debt_totals(p_month_id)
  loop
    select * into v_item from monthly_plan_items
      where plan_id = v_plan.id and category = v_row.category;
    if not found then
      insert into monthly_plan_items (
        plan_id, user_id, category, planned_amount, suggested_amount, is_mandatory
      ) values (
        v_plan.id, auth.uid(), v_row.category, v_row.total, v_row.total, true
      );
      v_changed := true;
    elsif (not v_item.is_mandatory) or abs(coalesce(v_item.planned_amount, 0) - v_row.total) > 0.005 then
      update monthly_plan_items
      set planned_amount = v_row.total, suggested_amount = v_row.total, is_mandatory = true
      where id = v_item.id;
      v_changed := true;
    end if;
  end loop;

  for v_item in
    select * from monthly_plan_items
    where plan_id = v_plan.id and is_mandatory = true
      and category not in (select category from get_month_debt_totals(p_month_id))
  loop
    delete from monthly_plan_items where id = v_item.id;
    v_changed := true;
  end loop;

  return v_changed;
end;
$$;


--
-- Name: undo_fixed_bill_payment(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.undo_fixed_bill_payment(p_instance_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
begin
  update fixed_bill_instances set paid_at = null
  where id = p_instance_id;
end;
$$;


--
-- Name: undo_goal_installment_contribution(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.undo_goal_installment_contribution(p_inst_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
  v_inst goal_installments;
begin
  select * into v_inst from goal_installments where id = p_inst_id;
  if not found or v_inst.contributed_at is null then return; end if;

  update goal_installments set contributed_at = null where id = p_inst_id;
  update goals set saved_amount = greatest(0, saved_amount - v_inst.amount) where id = v_inst.goal_id;
end;
$$;


--
-- Name: undo_installment_payment(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.undo_installment_payment(p_inst_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
  v_inst debt_installments;
begin
  select * into v_inst from debt_installments where id = p_inst_id;
  if not found then return; end if;

  if v_inst.expense_id is not null then
    delete from transactions where id = v_inst.expense_id;
  end if;

  update debt_installments set paid_at = null, expense_id = null where id = p_inst_id;
end;
$$;


--
-- Name: update_fixed_bill(bigint, text, numeric, integer, text, text, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.update_fixed_bill(p_bill_id bigint, p_name text, p_amount numeric, p_due_day integer, p_category text, p_payment_method text, p_active boolean) RETURNS void
    LANGUAGE plpgsql
    AS $$
begin
  update fixed_bills set
    name = p_name, expected_amount = p_amount, due_day = p_due_day,
    category = coalesce(p_category, 'Moradia'), payment_method = p_payment_method,
    active = p_active
  where id = p_bill_id;
end;
$$;


--
-- Name: update_fixed_bill_instance_amount(bigint, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.update_fixed_bill_instance_amount(p_instance_id bigint, p_amount numeric) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
  v_expense_id bigint;
begin
  update fixed_bill_instances set amount = p_amount
  where id = p_instance_id
  returning expense_id into v_expense_id;

  if v_expense_id is not null then
    update transactions set amount = p_amount where id = v_expense_id;
  end if;
end;
$$;


--
-- Name: update_goal_installment_amount(bigint, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.update_goal_installment_amount(p_inst_id bigint, p_amount numeric) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
  v_inst  goal_installments;
  v_delta numeric;
  v_total numeric;
  v_goal  goals;
begin
  select * into v_inst from goal_installments where id = p_inst_id;
  if not found then return; end if;
  v_delta := p_amount - v_inst.amount;

  update goal_installments set amount = p_amount where id = p_inst_id;

  select * into v_goal from goals where id = v_inst.goal_id;
  if v_inst.contributed_at is not null and v_delta <> 0 then
    update goals set saved_amount = greatest(0, saved_amount + v_delta) where id = v_inst.goal_id;
  end if;
  if v_goal.target_amount is not null and v_goal.schedule_type is distinct from 'custom' then
    select coalesce(sum(amount), 0) into v_total from goal_installments where goal_id = v_inst.goal_id;
    update goals set target_amount = v_total where id = v_inst.goal_id;
  end if;
end;
$$;


--
-- Name: update_installment_amount(bigint, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.update_installment_amount(p_inst_id bigint, p_amount numeric) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
  v_debt_id bigint;
  v_total   numeric;
begin
  update debt_installments set amount = p_amount where id = p_inst_id
  returning debt_id into v_debt_id;
  if v_debt_id is null then return; end if;

  select coalesce(sum(amount), 0) into v_total
  from debt_installments where debt_id = v_debt_id;

  update debts set total_amount = v_total where id = v_debt_id;
end;
$$;


--
-- Name: update_transaction(bigint, text, numeric, text, bigint, bigint, boolean, bigint, text, date, time without time zone, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.update_transaction(p_id bigint, p_description text, p_amount numeric, p_category text, p_card_id bigint DEFAULT NULL::bigint, p_benefit_id bigint DEFAULT NULL::bigint, p_is_expectation boolean DEFAULT false, p_debit_card_id bigint DEFAULT NULL::bigint, p_payment_method text DEFAULT NULL::text, p_payment_date date DEFAULT NULL::date, p_payment_time time without time zone DEFAULT NULL::time without time zone, p_type text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
  v_old transactions;
begin
  select * into v_old from transactions where id = p_id;
  if not found then return; end if;

  if v_old.benefit_id is not null and not coalesce(v_old.is_expectation, false) then
    update benefit_cards set balance = balance + v_old.amount where id = v_old.benefit_id;
  end if;

  update transactions set
    type           = coalesce(p_type, type),
    description    = p_description,
    amount         = p_amount,
    category       = coalesce(p_category, 'Outros'),
    card_id        = p_card_id,
    benefit_id     = p_benefit_id,
    is_expectation = coalesce(p_is_expectation, false),
    debit_card_id  = p_debit_card_id,
    payment_method = p_payment_method,
    payment_date   = p_payment_date,
    payment_time   = p_payment_time
  where id = p_id;

  if p_benefit_id is not null and not coalesce(p_is_expectation, false) then
    update benefit_cards set balance = balance - p_amount where id = p_benefit_id;
  end if;
end;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: benefit_cards; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.benefit_cards (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    name text NOT NULL,
    benefit_type text NOT NULL,
    balance numeric DEFAULT 0 NOT NULL,
    renewal_day integer NOT NULL,
    recharge_amount numeric DEFAULT 0 NOT NULL,
    recharge_mode text DEFAULT 'acumula'::text NOT NULL,
    last_renewal date,
    color text DEFAULT '#2EAF7D'::text,
    archived_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT benefit_cards_benefit_type_check CHECK ((benefit_type = ANY (ARRAY['VR'::text, 'VA'::text]))),
    CONSTRAINT benefit_cards_recharge_mode_check CHECK ((recharge_mode = ANY (ARRAY['acumula'::text, 'zera'::text]))),
    CONSTRAINT benefit_cards_renewal_day_check CHECK (((renewal_day >= 1) AND (renewal_day <= 31)))
);


--
-- Name: benefit_cards_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.benefit_cards ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.benefit_cards_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: benefit_renewals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.benefit_renewals (
    id bigint NOT NULL,
    benefit_id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    renewed_at date NOT NULL,
    amount numeric NOT NULL,
    balance_before numeric NOT NULL,
    balance_after numeric NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: benefit_renewals_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.benefit_renewals ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.benefit_renewals_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: card_invoices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.card_invoices (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    card_id bigint NOT NULL,
    cycle_start date NOT NULL,
    due_date date NOT NULL,
    total numeric DEFAULT 0 NOT NULL,
    paid_at timestamp with time zone DEFAULT now() NOT NULL,
    auto_settled boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: card_invoices_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.card_invoices ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.card_invoices_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: card_purchases; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.card_purchases (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    card_id bigint NOT NULL,
    description text NOT NULL,
    category text NOT NULL,
    total_amount numeric NOT NULL,
    installment_count integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: card_purchases_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.card_purchases ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.card_purchases_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: card_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.card_transactions (
    id bigint NOT NULL,
    card_id bigint NOT NULL,
    user_id uuid NOT NULL,
    month_id bigint NOT NULL,
    description text NOT NULL,
    amount numeric(12,2) NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: card_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.card_transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: card_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.card_transactions_id_seq OWNED BY public.card_transactions.id;


--
-- Name: credit_card_payments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.credit_card_payments (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    card_id bigint,
    month_id bigint,
    amount numeric(12,2) NOT NULL,
    note text,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: credit_card_payments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.credit_card_payments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: credit_card_payments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.credit_card_payments_id_seq OWNED BY public.credit_card_payments.id;


--
-- Name: credit_cards; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.credit_cards (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    name text NOT NULL,
    "limit" numeric(12,2) DEFAULT 0 NOT NULL,
    due_day integer DEFAULT 20 NOT NULL,
    closing_day integer DEFAULT 10 NOT NULL,
    color text DEFAULT '#6C8EFF'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: credit_cards_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.credit_cards_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: credit_cards_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.credit_cards_id_seq OWNED BY public.credit_cards.id;


--
-- Name: debit_cards; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.debit_cards (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    name text NOT NULL,
    color text DEFAULT '#6C8EFF'::text,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: debit_cards_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.debit_cards ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.debit_cards_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: debt_installments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.debt_installments (
    id bigint NOT NULL,
    debt_id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    installment_number integer DEFAULT 1 NOT NULL,
    amount numeric NOT NULL,
    due_year integer NOT NULL,
    due_month integer NOT NULL,
    paid_at timestamp with time zone,
    expense_id bigint
);


--
-- Name: debt_installments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.debt_installments ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.debt_installments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: debts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.debts (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    description text NOT NULL,
    creditor text,
    total_amount numeric NOT NULL,
    category text DEFAULT 'Dívidas'::text,
    notes text,
    created_at timestamp with time zone DEFAULT now(),
    interest_rate numeric,
    due_day integer,
    CONSTRAINT debts_due_day_check CHECK (((due_day IS NULL) OR ((due_day >= 1) AND (due_day <= 31))))
);


--
-- Name: debts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.debts ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.debts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: fixed_bill_instances; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.fixed_bill_instances (
    id bigint NOT NULL,
    bill_id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    amount numeric NOT NULL,
    paid_at timestamp with time zone,
    expense_id bigint,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    due_year integer NOT NULL,
    due_month integer NOT NULL
);


--
-- Name: fixed_bill_instances_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.fixed_bill_instances ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.fixed_bill_instances_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: fixed_bills; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.fixed_bills (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    name text NOT NULL,
    expected_amount numeric NOT NULL,
    due_day integer NOT NULL,
    category text DEFAULT 'Moradia'::text NOT NULL,
    payment_method text,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT fixed_bills_due_day_check CHECK (((due_day >= 1) AND (due_day <= 31)))
);


--
-- Name: fixed_bills_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.fixed_bills ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.fixed_bills_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: goal_installments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.goal_installments (
    id bigint NOT NULL,
    goal_id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    installment_number integer NOT NULL,
    amount numeric NOT NULL,
    due_year integer NOT NULL,
    due_month integer NOT NULL,
    contributed_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    due_day integer,
    CONSTRAINT goal_installments_due_day_check CHECK (((due_day IS NULL) OR ((due_day >= 1) AND (due_day <= 31))))
);


--
-- Name: goal_installments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.goal_installments ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.goal_installments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: goals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.goals (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    name text NOT NULL,
    target_amount numeric(12,2) DEFAULT 0,
    saved_amount numeric(12,2) DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    monthly_amount numeric,
    schedule_type text,
    due_day integer,
    CONSTRAINT goals_due_day_check CHECK (((due_day IS NULL) OR ((due_day >= 1) AND (due_day <= 31))))
);


--
-- Name: goals_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.goals ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.goals_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: investment_movements; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.investment_movements (
    id bigint NOT NULL,
    investment_id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    month_id bigint NOT NULL,
    movement_type text NOT NULL,
    amount numeric(15,2) NOT NULL,
    note text,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT investment_movements_amount_check CHECK ((amount > (0)::numeric)),
    CONSTRAINT investment_movements_movement_type_check CHECK ((movement_type = ANY (ARRAY['aporte_inicial'::text, 'aporte'::text, 'saque'::text])))
);


--
-- Name: investment_movements_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.investment_movements_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: investment_movements_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.investment_movements_id_seq OWNED BY public.investment_movements.id;


--
-- Name: investments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.investments (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    name text NOT NULL,
    category text DEFAULT 'Outros'::text NOT NULL,
    archived_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now(),
    asset_class text
);


--
-- Name: investments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.investments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: investments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.investments_id_seq OWNED BY public.investments.id;


--
-- Name: investor_profile_results; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.investor_profile_results (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    score numeric NOT NULL,
    profile text NOT NULL,
    answers jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: investor_profile_results_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.investor_profile_results ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.investor_profile_results_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: investor_target_allocations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.investor_target_allocations (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    profile text NOT NULL,
    asset_class text NOT NULL,
    target_pct numeric NOT NULL,
    tolerance_pct numeric NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: investor_target_allocations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.investor_target_allocations ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.investor_target_allocations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: mock_portfolio_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mock_portfolio_items (
    id bigint NOT NULL,
    mock_portfolio_id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    asset_class text NOT NULL,
    label text,
    value numeric DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT mock_portfolio_items_value_check CHECK ((value >= (0)::numeric))
);


--
-- Name: mock_portfolio_items_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.mock_portfolio_items ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.mock_portfolio_items_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: mock_portfolios; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mock_portfolios (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    name text NOT NULL,
    source text DEFAULT 'scratch'::text NOT NULL,
    value_mode text DEFAULT 'absolute'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT mock_portfolios_source_check CHECK ((source = ANY (ARRAY['scratch'::text, 'copy_real'::text, 'copy_target'::text, 'import'::text]))),
    CONSTRAINT mock_portfolios_value_mode_check CHECK ((value_mode = ANY (ARRAY['absolute'::text, 'percentage'::text])))
);


--
-- Name: mock_portfolios_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.mock_portfolios ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.mock_portfolios_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: monthly_plan_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.monthly_plan_items (
    id bigint NOT NULL,
    plan_id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    category text NOT NULL,
    suggested_amount numeric,
    planned_amount numeric DEFAULT 0 NOT NULL,
    is_eventual boolean DEFAULT false,
    is_mandatory boolean DEFAULT false
);


--
-- Name: monthly_plan_items_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.monthly_plan_items ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.monthly_plan_items_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: monthly_plans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.monthly_plans (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    month_id bigint NOT NULL,
    income numeric DEFAULT 0 NOT NULL,
    status text DEFAULT 'ativo'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now()
);


--
-- Name: monthly_plans_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.monthly_plans ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.monthly_plans_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: months; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.months (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    name text NOT NULL,
    year integer NOT NULL,
    month integer NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    opening_balance numeric
);


--
-- Name: months_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.months_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: months_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.months_id_seq OWNED BY public.months.id;


--
-- Name: plan_income_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.plan_income_items (
    id bigint NOT NULL,
    plan_id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    amount numeric NOT NULL,
    expected_day integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    is_last_business_day boolean DEFAULT false NOT NULL,
    CONSTRAINT plan_income_items_expected_day_check CHECK (((expected_day >= 1) AND (expected_day <= 31)))
);


--
-- Name: plan_income_items_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.plan_income_items ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.plan_income_items_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: plan_income_receipts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.plan_income_receipts (
    id bigint NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    expected_date date NOT NULL,
    amount numeric NOT NULL,
    received_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: plan_income_receipts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.plan_income_receipts ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.plan_income_receipts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.transactions (
    id bigint NOT NULL,
    month_id bigint NOT NULL,
    user_id uuid NOT NULL,
    type text NOT NULL,
    description text NOT NULL,
    amount numeric(12,2) NOT NULL,
    category text DEFAULT 'Outros'::text,
    created_at timestamp with time zone DEFAULT now(),
    card_id bigint,
    is_expectation boolean DEFAULT false NOT NULL,
    benefit_id bigint,
    debit_card_id bigint,
    payment_method text,
    payment_date date,
    card_purchase_id bigint,
    installment_number integer,
    installment_total integer,
    imported boolean DEFAULT false NOT NULL,
    payment_time time without time zone,
    invoice_id bigint,
    import_raw text,
    is_investment_movement boolean DEFAULT false NOT NULL
);


--
-- Name: transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.transactions_id_seq OWNED BY public.transactions.id;


--
-- Name: user_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_settings (
    user_id uuid DEFAULT auth.uid() NOT NULL,
    theme text DEFAULT 'Esmeralda'::text NOT NULL,
    updated_at timestamp with time zone DEFAULT now(),
    dashboard_cards jsonb,
    import_cutoff_day smallint DEFAULT 1 NOT NULL,
    CONSTRAINT user_settings_import_cutoff_day_check CHECK (((import_cutoff_day >= 1) AND (import_cutoff_day <= 31)))
);


--
-- Name: card_transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.card_transactions ALTER COLUMN id SET DEFAULT nextval('public.card_transactions_id_seq'::regclass);


--
-- Name: credit_card_payments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_card_payments ALTER COLUMN id SET DEFAULT nextval('public.credit_card_payments_id_seq'::regclass);


--
-- Name: credit_cards id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_cards ALTER COLUMN id SET DEFAULT nextval('public.credit_cards_id_seq'::regclass);


--
-- Name: investment_movements id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_movements ALTER COLUMN id SET DEFAULT nextval('public.investment_movements_id_seq'::regclass);


--
-- Name: investments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investments ALTER COLUMN id SET DEFAULT nextval('public.investments_id_seq'::regclass);


--
-- Name: months id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.months ALTER COLUMN id SET DEFAULT nextval('public.months_id_seq'::regclass);


--
-- Name: transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions ALTER COLUMN id SET DEFAULT nextval('public.transactions_id_seq'::regclass);


--
-- Name: benefit_cards benefit_cards_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.benefit_cards
    ADD CONSTRAINT benefit_cards_pkey PRIMARY KEY (id);


--
-- Name: benefit_renewals benefit_renewals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.benefit_renewals
    ADD CONSTRAINT benefit_renewals_pkey PRIMARY KEY (id);


--
-- Name: card_invoices card_invoices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.card_invoices
    ADD CONSTRAINT card_invoices_pkey PRIMARY KEY (id);


--
-- Name: card_purchases card_purchases_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.card_purchases
    ADD CONSTRAINT card_purchases_pkey PRIMARY KEY (id);


--
-- Name: card_transactions card_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.card_transactions
    ADD CONSTRAINT card_transactions_pkey PRIMARY KEY (id);


--
-- Name: credit_card_payments credit_card_payments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_card_payments
    ADD CONSTRAINT credit_card_payments_pkey PRIMARY KEY (id);


--
-- Name: credit_cards credit_cards_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_cards
    ADD CONSTRAINT credit_cards_pkey PRIMARY KEY (id);


--
-- Name: debit_cards debit_cards_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debit_cards
    ADD CONSTRAINT debit_cards_pkey PRIMARY KEY (id);


--
-- Name: debt_installments debt_installments_debt_id_installment_number_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_installments
    ADD CONSTRAINT debt_installments_debt_id_installment_number_key UNIQUE (debt_id, installment_number);


--
-- Name: debt_installments debt_installments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_installments
    ADD CONSTRAINT debt_installments_pkey PRIMARY KEY (id);


--
-- Name: debts debts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debts
    ADD CONSTRAINT debts_pkey PRIMARY KEY (id);


--
-- Name: fixed_bill_instances fixed_bill_instances_bill_due_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fixed_bill_instances
    ADD CONSTRAINT fixed_bill_instances_bill_due_key UNIQUE (bill_id, due_year, due_month);


--
-- Name: fixed_bill_instances fixed_bill_instances_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fixed_bill_instances
    ADD CONSTRAINT fixed_bill_instances_pkey PRIMARY KEY (id);


--
-- Name: fixed_bills fixed_bills_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fixed_bills
    ADD CONSTRAINT fixed_bills_pkey PRIMARY KEY (id);


--
-- Name: goal_installments goal_installments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goal_installments
    ADD CONSTRAINT goal_installments_pkey PRIMARY KEY (id);


--
-- Name: goals goals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goals
    ADD CONSTRAINT goals_pkey PRIMARY KEY (id);


--
-- Name: investment_movements investment_movements_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_movements
    ADD CONSTRAINT investment_movements_pkey PRIMARY KEY (id);


--
-- Name: investments investments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investments
    ADD CONSTRAINT investments_pkey PRIMARY KEY (id);


--
-- Name: investor_profile_results investor_profile_results_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investor_profile_results
    ADD CONSTRAINT investor_profile_results_pkey PRIMARY KEY (id);


--
-- Name: investor_target_allocations investor_target_allocations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investor_target_allocations
    ADD CONSTRAINT investor_target_allocations_pkey PRIMARY KEY (id);


--
-- Name: investor_target_allocations investor_target_allocations_user_id_profile_asset_class_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investor_target_allocations
    ADD CONSTRAINT investor_target_allocations_user_id_profile_asset_class_key UNIQUE (user_id, profile, asset_class);


--
-- Name: mock_portfolio_items mock_portfolio_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mock_portfolio_items
    ADD CONSTRAINT mock_portfolio_items_pkey PRIMARY KEY (id);


--
-- Name: mock_portfolios mock_portfolios_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mock_portfolios
    ADD CONSTRAINT mock_portfolios_pkey PRIMARY KEY (id);


--
-- Name: monthly_plan_items monthly_plan_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.monthly_plan_items
    ADD CONSTRAINT monthly_plan_items_pkey PRIMARY KEY (id);


--
-- Name: monthly_plan_items monthly_plan_items_plan_id_category_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.monthly_plan_items
    ADD CONSTRAINT monthly_plan_items_plan_id_category_key UNIQUE (plan_id, category);


--
-- Name: monthly_plans monthly_plans_month_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.monthly_plans
    ADD CONSTRAINT monthly_plans_month_id_key UNIQUE (month_id);


--
-- Name: monthly_plans monthly_plans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.monthly_plans
    ADD CONSTRAINT monthly_plans_pkey PRIMARY KEY (id);


--
-- Name: months months_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.months
    ADD CONSTRAINT months_pkey PRIMARY KEY (id);


--
-- Name: months months_user_id_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.months
    ADD CONSTRAINT months_user_id_name_key UNIQUE (user_id, name);


--
-- Name: plan_income_items plan_income_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plan_income_items
    ADD CONSTRAINT plan_income_items_pkey PRIMARY KEY (id);


--
-- Name: plan_income_receipts plan_income_receipts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plan_income_receipts
    ADD CONSTRAINT plan_income_receipts_pkey PRIMARY KEY (id);


--
-- Name: plan_income_receipts plan_income_receipts_user_id_expected_date_amount_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plan_income_receipts
    ADD CONSTRAINT plan_income_receipts_user_id_expected_date_amount_key UNIQUE (user_id, expected_date, amount);


--
-- Name: transactions transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_pkey PRIMARY KEY (id);


--
-- Name: user_settings user_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_settings
    ADD CONSTRAINT user_settings_pkey PRIMARY KEY (user_id);


--
-- Name: investment_movements_investment_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX investment_movements_investment_id_idx ON public.investment_movements USING btree (investment_id);


--
-- Name: investment_movements_month_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX investment_movements_month_id_idx ON public.investment_movements USING btree (month_id);


--
-- Name: investments_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX investments_user_id_idx ON public.investments USING btree (user_id) WHERE (archived_at IS NULL);


--
-- Name: benefit_cards benefit_cards_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.benefit_cards
    ADD CONSTRAINT benefit_cards_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: benefit_renewals benefit_renewals_benefit_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.benefit_renewals
    ADD CONSTRAINT benefit_renewals_benefit_id_fkey FOREIGN KEY (benefit_id) REFERENCES public.benefit_cards(id) ON DELETE CASCADE;


--
-- Name: benefit_renewals benefit_renewals_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.benefit_renewals
    ADD CONSTRAINT benefit_renewals_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: card_invoices card_invoices_card_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.card_invoices
    ADD CONSTRAINT card_invoices_card_id_fkey FOREIGN KEY (card_id) REFERENCES public.credit_cards(id) ON DELETE CASCADE;


--
-- Name: card_invoices card_invoices_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.card_invoices
    ADD CONSTRAINT card_invoices_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: card_purchases card_purchases_card_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.card_purchases
    ADD CONSTRAINT card_purchases_card_id_fkey FOREIGN KEY (card_id) REFERENCES public.credit_cards(id) ON DELETE CASCADE;


--
-- Name: card_purchases card_purchases_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.card_purchases
    ADD CONSTRAINT card_purchases_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: card_transactions card_transactions_card_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.card_transactions
    ADD CONSTRAINT card_transactions_card_id_fkey FOREIGN KEY (card_id) REFERENCES public.credit_cards(id) ON DELETE CASCADE;


--
-- Name: card_transactions card_transactions_month_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.card_transactions
    ADD CONSTRAINT card_transactions_month_id_fkey FOREIGN KEY (month_id) REFERENCES public.months(id) ON DELETE CASCADE;


--
-- Name: card_transactions card_transactions_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.card_transactions
    ADD CONSTRAINT card_transactions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;


--
-- Name: credit_card_payments credit_card_payments_card_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_card_payments
    ADD CONSTRAINT credit_card_payments_card_id_fkey FOREIGN KEY (card_id) REFERENCES public.credit_cards(id) ON DELETE CASCADE;


--
-- Name: credit_card_payments credit_card_payments_month_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_card_payments
    ADD CONSTRAINT credit_card_payments_month_id_fkey FOREIGN KEY (month_id) REFERENCES public.months(id) ON DELETE CASCADE;


--
-- Name: credit_card_payments credit_card_payments_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_card_payments
    ADD CONSTRAINT credit_card_payments_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: credit_cards credit_cards_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_cards
    ADD CONSTRAINT credit_cards_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;


--
-- Name: debit_cards debit_cards_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debit_cards
    ADD CONSTRAINT debit_cards_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: debt_installments debt_installments_debt_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_installments
    ADD CONSTRAINT debt_installments_debt_id_fkey FOREIGN KEY (debt_id) REFERENCES public.debts(id) ON DELETE CASCADE;


--
-- Name: debt_installments debt_installments_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_installments
    ADD CONSTRAINT debt_installments_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: debts debts_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debts
    ADD CONSTRAINT debts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: fixed_bill_instances fixed_bill_instances_bill_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fixed_bill_instances
    ADD CONSTRAINT fixed_bill_instances_bill_id_fkey FOREIGN KEY (bill_id) REFERENCES public.fixed_bills(id) ON DELETE CASCADE;


--
-- Name: fixed_bill_instances fixed_bill_instances_expense_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fixed_bill_instances
    ADD CONSTRAINT fixed_bill_instances_expense_id_fkey FOREIGN KEY (expense_id) REFERENCES public.transactions(id) ON DELETE SET NULL;


--
-- Name: fixed_bill_instances fixed_bill_instances_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fixed_bill_instances
    ADD CONSTRAINT fixed_bill_instances_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: fixed_bills fixed_bills_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fixed_bills
    ADD CONSTRAINT fixed_bills_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: goal_installments goal_installments_goal_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goal_installments
    ADD CONSTRAINT goal_installments_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES public.goals(id) ON DELETE CASCADE;


--
-- Name: goal_installments goal_installments_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goal_installments
    ADD CONSTRAINT goal_installments_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: goals goals_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.goals
    ADD CONSTRAINT goals_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: investment_movements investment_movements_investment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_movements
    ADD CONSTRAINT investment_movements_investment_id_fkey FOREIGN KEY (investment_id) REFERENCES public.investments(id) ON DELETE CASCADE;


--
-- Name: investment_movements investment_movements_month_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_movements
    ADD CONSTRAINT investment_movements_month_id_fkey FOREIGN KEY (month_id) REFERENCES public.months(id) ON DELETE CASCADE;


--
-- Name: investment_movements investment_movements_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_movements
    ADD CONSTRAINT investment_movements_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: investments investments_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investments
    ADD CONSTRAINT investments_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: investor_profile_results investor_profile_results_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investor_profile_results
    ADD CONSTRAINT investor_profile_results_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: investor_target_allocations investor_target_allocations_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investor_target_allocations
    ADD CONSTRAINT investor_target_allocations_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: mock_portfolio_items mock_portfolio_items_mock_portfolio_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mock_portfolio_items
    ADD CONSTRAINT mock_portfolio_items_mock_portfolio_id_fkey FOREIGN KEY (mock_portfolio_id) REFERENCES public.mock_portfolios(id) ON DELETE CASCADE;


--
-- Name: mock_portfolio_items mock_portfolio_items_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mock_portfolio_items
    ADD CONSTRAINT mock_portfolio_items_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: mock_portfolios mock_portfolios_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mock_portfolios
    ADD CONSTRAINT mock_portfolios_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: monthly_plan_items monthly_plan_items_plan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.monthly_plan_items
    ADD CONSTRAINT monthly_plan_items_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES public.monthly_plans(id) ON DELETE CASCADE;


--
-- Name: monthly_plan_items monthly_plan_items_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.monthly_plan_items
    ADD CONSTRAINT monthly_plan_items_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: monthly_plans monthly_plans_month_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.monthly_plans
    ADD CONSTRAINT monthly_plans_month_id_fkey FOREIGN KEY (month_id) REFERENCES public.months(id) ON DELETE CASCADE;


--
-- Name: monthly_plans monthly_plans_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.monthly_plans
    ADD CONSTRAINT monthly_plans_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: months months_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.months
    ADD CONSTRAINT months_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;


--
-- Name: plan_income_items plan_income_items_plan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plan_income_items
    ADD CONSTRAINT plan_income_items_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES public.monthly_plans(id) ON DELETE CASCADE;


--
-- Name: plan_income_items plan_income_items_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plan_income_items
    ADD CONSTRAINT plan_income_items_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: plan_income_receipts plan_income_receipts_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plan_income_receipts
    ADD CONSTRAINT plan_income_receipts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: transactions transactions_benefit_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_benefit_id_fkey FOREIGN KEY (benefit_id) REFERENCES public.benefit_cards(id) ON DELETE SET NULL;


--
-- Name: transactions transactions_card_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_card_id_fkey FOREIGN KEY (card_id) REFERENCES public.credit_cards(id) ON DELETE SET NULL;


--
-- Name: transactions transactions_card_purchase_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_card_purchase_id_fkey FOREIGN KEY (card_purchase_id) REFERENCES public.card_purchases(id) ON DELETE SET NULL;


--
-- Name: transactions transactions_debit_card_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_debit_card_id_fkey FOREIGN KEY (debit_card_id) REFERENCES public.debit_cards(id) ON DELETE SET NULL;


--
-- Name: transactions transactions_invoice_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_invoice_id_fkey FOREIGN KEY (invoice_id) REFERENCES public.card_invoices(id) ON DELETE SET NULL;


--
-- Name: transactions transactions_month_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_month_id_fkey FOREIGN KEY (month_id) REFERENCES public.months(id) ON DELETE CASCADE;


--
-- Name: transactions transactions_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;


--
-- Name: user_settings user_settings_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_settings
    ADD CONSTRAINT user_settings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id);


--
-- Name: benefit_cards; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.benefit_cards ENABLE ROW LEVEL SECURITY;

--
-- Name: benefit_cards benefit_cards_all; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY benefit_cards_all ON public.benefit_cards USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: benefit_renewals; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.benefit_renewals ENABLE ROW LEVEL SECURITY;

--
-- Name: benefit_renewals benefit_renewals_all; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY benefit_renewals_all ON public.benefit_renewals USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: card_invoices; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.card_invoices ENABLE ROW LEVEL SECURITY;

--
-- Name: card_invoices card_invoices_all; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY card_invoices_all ON public.card_invoices USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: card_purchases; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.card_purchases ENABLE ROW LEVEL SECURITY;

--
-- Name: card_transactions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.card_transactions ENABLE ROW LEVEL SECURITY;

--
-- Name: credit_card_payments; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.credit_card_payments ENABLE ROW LEVEL SECURITY;

--
-- Name: credit_cards; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.credit_cards ENABLE ROW LEVEL SECURITY;

--
-- Name: debit_cards; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.debit_cards ENABLE ROW LEVEL SECURITY;

--
-- Name: debit_cards debit_cards_all; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY debit_cards_all ON public.debit_cards USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: debt_installments; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.debt_installments ENABLE ROW LEVEL SECURITY;

--
-- Name: debt_installments debt_installments_all; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY debt_installments_all ON public.debt_installments USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: debts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.debts ENABLE ROW LEVEL SECURITY;

--
-- Name: debts debts_all; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY debts_all ON public.debts USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: fixed_bill_instances; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.fixed_bill_instances ENABLE ROW LEVEL SECURITY;

--
-- Name: fixed_bills; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.fixed_bills ENABLE ROW LEVEL SECURITY;

--
-- Name: goal_installments; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.goal_installments ENABLE ROW LEVEL SECURITY;

--
-- Name: goal_installments goal_installments_all; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY goal_installments_all ON public.goal_installments USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: goals; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.goals ENABLE ROW LEVEL SECURITY;

--
-- Name: goals goals_policy; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY goals_policy ON public.goals TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: investment_movements; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.investment_movements ENABLE ROW LEVEL SECURITY;

--
-- Name: investment_movements investment_movements: users see own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "investment_movements: users see own" ON public.investment_movements USING ((auth.uid() = user_id));


--
-- Name: investments; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.investments ENABLE ROW LEVEL SECURITY;

--
-- Name: investments investments: users see own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "investments: users see own" ON public.investments USING ((auth.uid() = user_id));


--
-- Name: investor_profile_results; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.investor_profile_results ENABLE ROW LEVEL SECURITY;

--
-- Name: investor_target_allocations; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.investor_target_allocations ENABLE ROW LEVEL SECURITY;

--
-- Name: mock_portfolio_items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.mock_portfolio_items ENABLE ROW LEVEL SECURITY;

--
-- Name: mock_portfolios; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.mock_portfolios ENABLE ROW LEVEL SECURITY;

--
-- Name: monthly_plan_items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.monthly_plan_items ENABLE ROW LEVEL SECURITY;

--
-- Name: monthly_plan_items monthly_plan_items_all; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY monthly_plan_items_all ON public.monthly_plan_items USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: monthly_plans; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.monthly_plans ENABLE ROW LEVEL SECURITY;

--
-- Name: monthly_plans monthly_plans_all; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY monthly_plans_all ON public.monthly_plans USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: months; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.months ENABLE ROW LEVEL SECURITY;

--
-- Name: months months_policy; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY months_policy ON public.months TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: card_purchases own card_purchases; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "own card_purchases" ON public.card_purchases USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));


--
-- Name: fixed_bill_instances own fixed_bill_instances; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "own fixed_bill_instances" ON public.fixed_bill_instances USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));


--
-- Name: fixed_bills own fixed_bills; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "own fixed_bills" ON public.fixed_bills USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));


--
-- Name: investor_profile_results own investor_profile_results; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "own investor_profile_results" ON public.investor_profile_results USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: investor_target_allocations own investor_target_allocations; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "own investor_target_allocations" ON public.investor_target_allocations USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: mock_portfolio_items own mock_portfolio_items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "own mock_portfolio_items" ON public.mock_portfolio_items USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: mock_portfolios own mock_portfolios; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "own mock_portfolios" ON public.mock_portfolios USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: plan_income_items own plan_income_items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "own plan_income_items" ON public.plan_income_items USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));


--
-- Name: plan_income_receipts own plan_income_receipts; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "own plan_income_receipts" ON public.plan_income_receipts USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));


--
-- Name: card_transactions own_card_txs; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY own_card_txs ON public.card_transactions USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: credit_cards own_cards; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY own_cards ON public.credit_cards USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: credit_card_payments own_payments; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY own_payments ON public.credit_card_payments USING ((auth.uid() = user_id));


--
-- Name: plan_income_items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.plan_income_items ENABLE ROW LEVEL SECURITY;

--
-- Name: plan_income_receipts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.plan_income_receipts ENABLE ROW LEVEL SECURITY;

--
-- Name: transactions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;

--
-- Name: transactions transactions_policy; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY transactions_policy ON public.transactions TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: user_settings; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.user_settings ENABLE ROW LEVEL SECURITY;

--
-- Name: user_settings user_settings_all; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY user_settings_all ON public.user_settings USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));


--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: -
--

GRANT USAGE ON SCHEMA public TO postgres;
GRANT USAGE ON SCHEMA public TO anon;
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT USAGE ON SCHEMA public TO service_role;


--
-- Name: FUNCTION _card_due_for(p_closing_day integer, p_due_day integer, p_date date); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public._card_due_for(p_closing_day integer, p_due_day integer, p_date date) TO anon;
GRANT ALL ON FUNCTION public._card_due_for(p_closing_day integer, p_due_day integer, p_date date) TO authenticated;
GRANT ALL ON FUNCTION public._card_due_for(p_closing_day integer, p_due_day integer, p_date date) TO service_role;


--
-- Name: FUNCTION _cycle_due_date(p_closing_day integer, p_due_day integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public._cycle_due_date(p_closing_day integer, p_due_day integer) TO anon;
GRANT ALL ON FUNCTION public._cycle_due_date(p_closing_day integer, p_due_day integer) TO authenticated;
GRANT ALL ON FUNCTION public._cycle_due_date(p_closing_day integer, p_due_day integer) TO service_role;


--
-- Name: FUNCTION _cycle_start(p_closing_day integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public._cycle_start(p_closing_day integer) TO anon;
GRANT ALL ON FUNCTION public._cycle_start(p_closing_day integer) TO authenticated;
GRANT ALL ON FUNCTION public._cycle_start(p_closing_day integer) TO service_role;


--
-- Name: FUNCTION _days_until(p_target_day integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public._days_until(p_target_day integer) TO anon;
GRANT ALL ON FUNCTION public._days_until(p_target_day integer) TO authenticated;
GRANT ALL ON FUNCTION public._days_until(p_target_day integer) TO service_role;


--
-- Name: FUNCTION _days_until_renewal(p_renewal_day integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public._days_until_renewal(p_renewal_day integer) TO anon;
GRANT ALL ON FUNCTION public._days_until_renewal(p_renewal_day integer) TO authenticated;
GRANT ALL ON FUNCTION public._days_until_renewal(p_renewal_day integer) TO service_role;


--
-- Name: FUNCTION _last_business_day(p_year integer, p_month integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public._last_business_day(p_year integer, p_month integer) TO anon;
GRANT ALL ON FUNCTION public._last_business_day(p_year integer, p_month integer) TO authenticated;
GRANT ALL ON FUNCTION public._last_business_day(p_year integer, p_month integer) TO service_role;


--
-- Name: FUNCTION _last_occurrence(p_renewal_day integer, p_ref date); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public._last_occurrence(p_renewal_day integer, p_ref date) TO anon;
GRANT ALL ON FUNCTION public._last_occurrence(p_renewal_day integer, p_ref date) TO authenticated;
GRANT ALL ON FUNCTION public._last_occurrence(p_renewal_day integer, p_ref date) TO service_role;


--
-- Name: FUNCTION _next_cycle_due_date(p_closing_day integer, p_due_day integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public._next_cycle_due_date(p_closing_day integer, p_due_day integer) TO anon;
GRANT ALL ON FUNCTION public._next_cycle_due_date(p_closing_day integer, p_due_day integer) TO authenticated;
GRANT ALL ON FUNCTION public._next_cycle_due_date(p_closing_day integer, p_due_day integer) TO service_role;


--
-- Name: FUNCTION _renewal_date(p_year integer, p_month integer, p_renewal_day integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public._renewal_date(p_year integer, p_month integer, p_renewal_day integer) TO anon;
GRANT ALL ON FUNCTION public._renewal_date(p_year integer, p_month integer, p_renewal_day integer) TO authenticated;
GRANT ALL ON FUNCTION public._renewal_date(p_year integer, p_month integer, p_renewal_day integer) TO service_role;


--
-- Name: FUNCTION add_goal_contribution(p_goal_id bigint, p_amount numeric); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.add_goal_contribution(p_goal_id bigint, p_amount numeric) TO anon;
GRANT ALL ON FUNCTION public.add_goal_contribution(p_goal_id bigint, p_amount numeric) TO authenticated;
GRANT ALL ON FUNCTION public.add_goal_contribution(p_goal_id bigint, p_amount numeric) TO service_role;


--
-- Name: FUNCTION add_goal_installments(p_goal_id bigint, p_installments jsonb); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.add_goal_installments(p_goal_id bigint, p_installments jsonb) TO anon;
GRANT ALL ON FUNCTION public.add_goal_installments(p_goal_id bigint, p_installments jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.add_goal_installments(p_goal_id bigint, p_installments jsonb) TO service_role;


--
-- Name: FUNCTION add_transaction(p_month_id bigint, p_type text, p_description text, p_amount numeric, p_category text, p_card_id bigint, p_benefit_id bigint, p_is_expectation boolean, p_debit_card_id bigint, p_payment_method text, p_payment_date date, p_payment_time time without time zone); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.add_transaction(p_month_id bigint, p_type text, p_description text, p_amount numeric, p_category text, p_card_id bigint, p_benefit_id bigint, p_is_expectation boolean, p_debit_card_id bigint, p_payment_method text, p_payment_date date, p_payment_time time without time zone) TO anon;
GRANT ALL ON FUNCTION public.add_transaction(p_month_id bigint, p_type text, p_description text, p_amount numeric, p_category text, p_card_id bigint, p_benefit_id bigint, p_is_expectation boolean, p_debit_card_id bigint, p_payment_method text, p_payment_date date, p_payment_time time without time zone) TO authenticated;
GRANT ALL ON FUNCTION public.add_transaction(p_month_id bigint, p_type text, p_description text, p_amount numeric, p_category text, p_card_id bigint, p_benefit_id bigint, p_is_expectation boolean, p_debit_card_id bigint, p_payment_method text, p_payment_date date, p_payment_time time without time zone) TO service_role;


--
-- Name: FUNCTION apply_all_due_renewals(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.apply_all_due_renewals() TO anon;
GRANT ALL ON FUNCTION public.apply_all_due_renewals() TO authenticated;
GRANT ALL ON FUNCTION public.apply_all_due_renewals() TO service_role;


--
-- Name: FUNCTION billing_month(p_date date, p_cutoff_day integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.billing_month(p_date date, p_cutoff_day integer) TO anon;
GRANT ALL ON FUNCTION public.billing_month(p_date date, p_cutoff_day integer) TO authenticated;
GRANT ALL ON FUNCTION public.billing_month(p_date date, p_cutoff_day integer) TO service_role;


--
-- Name: FUNCTION contribute_goal_installment(p_inst_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.contribute_goal_installment(p_inst_id bigint) TO anon;
GRANT ALL ON FUNCTION public.contribute_goal_installment(p_inst_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.contribute_goal_installment(p_inst_id bigint) TO service_role;


--
-- Name: FUNCTION create_benefit(p_name text, p_benefit_type text, p_balance numeric, p_renewal_day integer, p_recharge_amount numeric, p_recharge_mode text, p_color text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.create_benefit(p_name text, p_benefit_type text, p_balance numeric, p_renewal_day integer, p_recharge_amount numeric, p_recharge_mode text, p_color text) TO anon;
GRANT ALL ON FUNCTION public.create_benefit(p_name text, p_benefit_type text, p_balance numeric, p_renewal_day integer, p_recharge_amount numeric, p_recharge_mode text, p_color text) TO authenticated;
GRANT ALL ON FUNCTION public.create_benefit(p_name text, p_benefit_type text, p_balance numeric, p_renewal_day integer, p_recharge_amount numeric, p_recharge_mode text, p_color text) TO service_role;


--
-- Name: FUNCTION create_card_purchase(p_card_id bigint, p_description text, p_category text, p_installments jsonb); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.create_card_purchase(p_card_id bigint, p_description text, p_category text, p_installments jsonb) TO anon;
GRANT ALL ON FUNCTION public.create_card_purchase(p_card_id bigint, p_description text, p_category text, p_installments jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.create_card_purchase(p_card_id bigint, p_description text, p_category text, p_installments jsonb) TO service_role;


--
-- Name: FUNCTION create_custom_goal(p_name text, p_target_amount numeric, p_installments jsonb); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.create_custom_goal(p_name text, p_target_amount numeric, p_installments jsonb) TO anon;
GRANT ALL ON FUNCTION public.create_custom_goal(p_name text, p_target_amount numeric, p_installments jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.create_custom_goal(p_name text, p_target_amount numeric, p_installments jsonb) TO service_role;


--
-- Name: FUNCTION create_debt(p_description text, p_creditor text, p_total_amount numeric, p_category text, p_notes text, p_installments jsonb, p_interest_rate numeric); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.create_debt(p_description text, p_creditor text, p_total_amount numeric, p_category text, p_notes text, p_installments jsonb, p_interest_rate numeric) TO anon;
GRANT ALL ON FUNCTION public.create_debt(p_description text, p_creditor text, p_total_amount numeric, p_category text, p_notes text, p_installments jsonb, p_interest_rate numeric) TO authenticated;
GRANT ALL ON FUNCTION public.create_debt(p_description text, p_creditor text, p_total_amount numeric, p_category text, p_notes text, p_installments jsonb, p_interest_rate numeric) TO service_role;


--
-- Name: FUNCTION create_fixed_bill(p_name text, p_amount numeric, p_due_day integer, p_category text, p_payment_method text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.create_fixed_bill(p_name text, p_amount numeric, p_due_day integer, p_category text, p_payment_method text) TO anon;
GRANT ALL ON FUNCTION public.create_fixed_bill(p_name text, p_amount numeric, p_due_day integer, p_category text, p_payment_method text) TO authenticated;
GRANT ALL ON FUNCTION public.create_fixed_bill(p_name text, p_amount numeric, p_due_day integer, p_category text, p_payment_method text) TO service_role;


--
-- Name: FUNCTION create_investment(p_name text, p_category text, p_month_id bigint, p_amount numeric, p_note text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.create_investment(p_name text, p_category text, p_month_id bigint, p_amount numeric, p_note text) TO anon;
GRANT ALL ON FUNCTION public.create_investment(p_name text, p_category text, p_month_id bigint, p_amount numeric, p_note text) TO authenticated;
GRANT ALL ON FUNCTION public.create_investment(p_name text, p_category text, p_month_id bigint, p_amount numeric, p_note text) TO service_role;


--
-- Name: FUNCTION create_mock_portfolio_bulk(p_name text, p_source text, p_value_mode text, p_items jsonb); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.create_mock_portfolio_bulk(p_name text, p_source text, p_value_mode text, p_items jsonb) TO anon;
GRANT ALL ON FUNCTION public.create_mock_portfolio_bulk(p_name text, p_source text, p_value_mode text, p_items jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.create_mock_portfolio_bulk(p_name text, p_source text, p_value_mode text, p_items jsonb) TO service_role;


--
-- Name: FUNCTION create_month(p_name text, p_year integer, p_month integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.create_month(p_name text, p_year integer, p_month integer) TO anon;
GRANT ALL ON FUNCTION public.create_month(p_name text, p_year integer, p_month integer) TO authenticated;
GRANT ALL ON FUNCTION public.create_month(p_name text, p_year integer, p_month integer) TO service_role;


--
-- Name: FUNCTION create_recurring_goal(p_name text, p_target_amount numeric, p_monthly_amount numeric, p_installments jsonb); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.create_recurring_goal(p_name text, p_target_amount numeric, p_monthly_amount numeric, p_installments jsonb) TO anon;
GRANT ALL ON FUNCTION public.create_recurring_goal(p_name text, p_target_amount numeric, p_monthly_amount numeric, p_installments jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.create_recurring_goal(p_name text, p_target_amount numeric, p_monthly_amount numeric, p_installments jsonb) TO service_role;


--
-- Name: FUNCTION delete_debt(p_debt_id bigint, p_delete_expenses boolean); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.delete_debt(p_debt_id bigint, p_delete_expenses boolean) TO anon;
GRANT ALL ON FUNCTION public.delete_debt(p_debt_id bigint, p_delete_expenses boolean) TO authenticated;
GRANT ALL ON FUNCTION public.delete_debt(p_debt_id bigint, p_delete_expenses boolean) TO service_role;


--
-- Name: FUNCTION delete_fixed_bill(p_bill_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.delete_fixed_bill(p_bill_id bigint) TO anon;
GRANT ALL ON FUNCTION public.delete_fixed_bill(p_bill_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.delete_fixed_bill(p_bill_id bigint) TO service_role;


--
-- Name: FUNCTION delete_goal_installment(p_inst_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.delete_goal_installment(p_inst_id bigint) TO anon;
GRANT ALL ON FUNCTION public.delete_goal_installment(p_inst_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.delete_goal_installment(p_inst_id bigint) TO service_role;


--
-- Name: FUNCTION delete_installment(p_inst_id bigint, p_delete_expense boolean); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.delete_installment(p_inst_id bigint, p_delete_expense boolean) TO anon;
GRANT ALL ON FUNCTION public.delete_installment(p_inst_id bigint, p_delete_expense boolean) TO authenticated;
GRANT ALL ON FUNCTION public.delete_installment(p_inst_id bigint, p_delete_expense boolean) TO service_role;


--
-- Name: FUNCTION delete_investment(p_investment_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.delete_investment(p_investment_id bigint) TO anon;
GRANT ALL ON FUNCTION public.delete_investment(p_investment_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.delete_investment(p_investment_id bigint) TO service_role;


--
-- Name: FUNCTION delete_remaining_card_purchase_installments(p_purchase_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.delete_remaining_card_purchase_installments(p_purchase_id bigint) TO anon;
GRANT ALL ON FUNCTION public.delete_remaining_card_purchase_installments(p_purchase_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.delete_remaining_card_purchase_installments(p_purchase_id bigint) TO service_role;


--
-- Name: FUNCTION delete_transaction(p_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.delete_transaction(p_id bigint) TO anon;
GRANT ALL ON FUNCTION public.delete_transaction(p_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.delete_transaction(p_id bigint) TO service_role;


--
-- Name: FUNCTION ensure_fixed_bill_instances(p_year integer, p_month integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.ensure_fixed_bill_instances(p_year integer, p_month integer) TO anon;
GRANT ALL ON FUNCTION public.ensure_fixed_bill_instances(p_year integer, p_month integer) TO authenticated;
GRANT ALL ON FUNCTION public.ensure_fixed_bill_instances(p_year integer, p_month integer) TO service_role;


--
-- Name: FUNCTION ensure_month(p_year integer, p_month integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.ensure_month(p_year integer, p_month integer) TO anon;
GRANT ALL ON FUNCTION public.ensure_month(p_year integer, p_month integer) TO authenticated;
GRANT ALL ON FUNCTION public.ensure_month(p_year integer, p_month integer) TO service_role;


--
-- Name: FUNCTION ensure_month(p_name text, p_year integer, p_month integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.ensure_month(p_name text, p_year integer, p_month integer) TO anon;
GRANT ALL ON FUNCTION public.ensure_month(p_name text, p_year integer, p_month integer) TO authenticated;
GRANT ALL ON FUNCTION public.ensure_month(p_name text, p_year integer, p_month integer) TO service_role;


--
-- Name: FUNCTION get_balance_projection(p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_balance_projection(p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.get_balance_projection(p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_balance_projection(p_month_id bigint) TO service_role;


--
-- Name: FUNCTION get_benefit_balance_total(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_benefit_balance_total() TO anon;
GRANT ALL ON FUNCTION public.get_benefit_balance_total() TO authenticated;
GRANT ALL ON FUNCTION public.get_benefit_balance_total() TO service_role;


--
-- Name: FUNCTION get_benefits_overview(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_benefits_overview() TO anon;
GRANT ALL ON FUNCTION public.get_benefits_overview() TO authenticated;
GRANT ALL ON FUNCTION public.get_benefits_overview() TO service_role;


--
-- Name: FUNCTION get_calendar_events(p_start date, p_end date); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_calendar_events(p_start date, p_end date) TO anon;
GRANT ALL ON FUNCTION public.get_calendar_events(p_start date, p_end date) TO authenticated;
GRANT ALL ON FUNCTION public.get_calendar_events(p_start date, p_end date) TO service_role;


--
-- Name: FUNCTION get_card_invoices(p_card_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_card_invoices(p_card_id bigint) TO anon;
GRANT ALL ON FUNCTION public.get_card_invoices(p_card_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_card_invoices(p_card_id bigint) TO service_role;


--
-- Name: FUNCTION get_cards_overview(p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_cards_overview(p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.get_cards_overview(p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_cards_overview(p_month_id bigint) TO service_role;


--
-- Name: FUNCTION get_debit_cards_overview(p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_debit_cards_overview(p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.get_debit_cards_overview(p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_debit_cards_overview(p_month_id bigint) TO service_role;


--
-- Name: FUNCTION get_debt_overview(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_debt_overview() TO anon;
GRANT ALL ON FUNCTION public.get_debt_overview() TO authenticated;
GRANT ALL ON FUNCTION public.get_debt_overview() TO service_role;


--
-- Name: FUNCTION get_expenses_by_category(p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_expenses_by_category(p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.get_expenses_by_category(p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_expenses_by_category(p_month_id bigint) TO service_role;


--
-- Name: FUNCTION get_expenses_by_payment_method(p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_expenses_by_payment_method(p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.get_expenses_by_payment_method(p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_expenses_by_payment_method(p_month_id bigint) TO service_role;


--
-- Name: FUNCTION get_fixed_bill_watch_data(p_months integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_fixed_bill_watch_data(p_months integer) TO anon;
GRANT ALL ON FUNCTION public.get_fixed_bill_watch_data(p_months integer) TO authenticated;
GRANT ALL ON FUNCTION public.get_fixed_bill_watch_data(p_months integer) TO service_role;


--
-- Name: FUNCTION get_future_commitments(p_months integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_future_commitments(p_months integer) TO anon;
GRANT ALL ON FUNCTION public.get_future_commitments(p_months integer) TO authenticated;
GRANT ALL ON FUNCTION public.get_future_commitments(p_months integer) TO service_role;


--
-- Name: FUNCTION get_livre_para_gastar(p_horizon_days integer, p_extra_amount numeric, p_extra_date date); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_livre_para_gastar(p_horizon_days integer, p_extra_amount numeric, p_extra_date date) TO anon;
GRANT ALL ON FUNCTION public.get_livre_para_gastar(p_horizon_days integer, p_extra_amount numeric, p_extra_date date) TO authenticated;
GRANT ALL ON FUNCTION public.get_livre_para_gastar(p_horizon_days integer, p_extra_amount numeric, p_extra_date date) TO service_role;


--
-- Name: FUNCTION get_livre_para_gastar_as(p_user_id uuid, p_horizon_days integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.get_livre_para_gastar_as(p_user_id uuid, p_horizon_days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.get_livre_para_gastar_as(p_user_id uuid, p_horizon_days integer) TO service_role;


--
-- Name: FUNCTION get_month_debt_totals(p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_month_debt_totals(p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.get_month_debt_totals(p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_month_debt_totals(p_month_id bigint) TO service_role;


--
-- Name: FUNCTION get_month_income(p_month_id bigint, p_include_expectations boolean); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_month_income(p_month_id bigint, p_include_expectations boolean) TO anon;
GRANT ALL ON FUNCTION public.get_month_income(p_month_id bigint, p_include_expectations boolean) TO authenticated;
GRANT ALL ON FUNCTION public.get_month_income(p_month_id bigint, p_include_expectations boolean) TO service_role;


--
-- Name: FUNCTION get_month_investment_net(p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_month_investment_net(p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.get_month_investment_net(p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_month_investment_net(p_month_id bigint) TO service_role;


--
-- Name: FUNCTION get_month_real_flow(p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_month_real_flow(p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.get_month_real_flow(p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_month_real_flow(p_month_id bigint) TO service_role;


--
-- Name: FUNCTION get_month_summary(p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_month_summary(p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.get_month_summary(p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_month_summary(p_month_id bigint) TO service_role;


--
-- Name: FUNCTION get_pending_fixed_bills_total(p_year integer, p_month integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_pending_fixed_bills_total(p_year integer, p_month integer) TO anon;
GRANT ALL ON FUNCTION public.get_pending_fixed_bills_total(p_year integer, p_month integer) TO authenticated;
GRANT ALL ON FUNCTION public.get_pending_fixed_bills_total(p_year integer, p_month integer) TO service_role;


--
-- Name: FUNCTION get_saldo_acumulado(p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_saldo_acumulado(p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.get_saldo_acumulado(p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_saldo_acumulado(p_month_id bigint) TO service_role;


--
-- Name: FUNCTION get_total_investments(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.get_total_investments() TO anon;
GRANT ALL ON FUNCTION public.get_total_investments() TO authenticated;
GRANT ALL ON FUNCTION public.get_total_investments() TO service_role;


--
-- Name: FUNCTION import_transactions_bulk(p_rows jsonb); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.import_transactions_bulk(p_rows jsonb) TO anon;
GRANT ALL ON FUNCTION public.import_transactions_bulk(p_rows jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.import_transactions_bulk(p_rows jsonb) TO service_role;


--
-- Name: FUNCTION pay_card_bill(p_card_id bigint, p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.pay_card_bill(p_card_id bigint, p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.pay_card_bill(p_card_id bigint, p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.pay_card_bill(p_card_id bigint, p_month_id bigint) TO service_role;


--
-- Name: FUNCTION pay_fixed_bill_instance(p_instance_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.pay_fixed_bill_instance(p_instance_id bigint) TO anon;
GRANT ALL ON FUNCTION public.pay_fixed_bill_instance(p_instance_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.pay_fixed_bill_instance(p_instance_id bigint) TO service_role;


--
-- Name: FUNCTION pay_installment(p_inst_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.pay_installment(p_inst_id bigint) TO anon;
GRANT ALL ON FUNCTION public.pay_installment(p_inst_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.pay_installment(p_inst_id bigint) TO service_role;


--
-- Name: FUNCTION recompute_cutoff_months(p_cutoff_day integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.recompute_cutoff_months(p_cutoff_day integer) TO anon;
GRANT ALL ON FUNCTION public.recompute_cutoff_months(p_cutoff_day integer) TO authenticated;
GRANT ALL ON FUNCTION public.recompute_cutoff_months(p_cutoff_day integer) TO service_role;


--
-- Name: FUNCTION save_plan(p_month_id bigint, p_income numeric, p_items jsonb, p_income_items jsonb); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.save_plan(p_month_id bigint, p_income numeric, p_items jsonb, p_income_items jsonb) TO anon;
GRANT ALL ON FUNCTION public.save_plan(p_month_id bigint, p_income numeric, p_items jsonb, p_income_items jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.save_plan(p_month_id bigint, p_income numeric, p_items jsonb, p_income_items jsonb) TO service_role;


--
-- Name: FUNCTION settle_due_card_invoices(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.settle_due_card_invoices() TO anon;
GRANT ALL ON FUNCTION public.settle_due_card_invoices() TO authenticated;
GRANT ALL ON FUNCTION public.settle_due_card_invoices() TO service_role;


--
-- Name: FUNCTION sync_debts_into_plan(p_month_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.sync_debts_into_plan(p_month_id bigint) TO anon;
GRANT ALL ON FUNCTION public.sync_debts_into_plan(p_month_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.sync_debts_into_plan(p_month_id bigint) TO service_role;


--
-- Name: FUNCTION undo_fixed_bill_payment(p_instance_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.undo_fixed_bill_payment(p_instance_id bigint) TO anon;
GRANT ALL ON FUNCTION public.undo_fixed_bill_payment(p_instance_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.undo_fixed_bill_payment(p_instance_id bigint) TO service_role;


--
-- Name: FUNCTION undo_goal_installment_contribution(p_inst_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.undo_goal_installment_contribution(p_inst_id bigint) TO anon;
GRANT ALL ON FUNCTION public.undo_goal_installment_contribution(p_inst_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.undo_goal_installment_contribution(p_inst_id bigint) TO service_role;


--
-- Name: FUNCTION undo_installment_payment(p_inst_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.undo_installment_payment(p_inst_id bigint) TO anon;
GRANT ALL ON FUNCTION public.undo_installment_payment(p_inst_id bigint) TO authenticated;
GRANT ALL ON FUNCTION public.undo_installment_payment(p_inst_id bigint) TO service_role;


--
-- Name: FUNCTION update_fixed_bill(p_bill_id bigint, p_name text, p_amount numeric, p_due_day integer, p_category text, p_payment_method text, p_active boolean); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.update_fixed_bill(p_bill_id bigint, p_name text, p_amount numeric, p_due_day integer, p_category text, p_payment_method text, p_active boolean) TO anon;
GRANT ALL ON FUNCTION public.update_fixed_bill(p_bill_id bigint, p_name text, p_amount numeric, p_due_day integer, p_category text, p_payment_method text, p_active boolean) TO authenticated;
GRANT ALL ON FUNCTION public.update_fixed_bill(p_bill_id bigint, p_name text, p_amount numeric, p_due_day integer, p_category text, p_payment_method text, p_active boolean) TO service_role;


--
-- Name: FUNCTION update_fixed_bill_instance_amount(p_instance_id bigint, p_amount numeric); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.update_fixed_bill_instance_amount(p_instance_id bigint, p_amount numeric) TO anon;
GRANT ALL ON FUNCTION public.update_fixed_bill_instance_amount(p_instance_id bigint, p_amount numeric) TO authenticated;
GRANT ALL ON FUNCTION public.update_fixed_bill_instance_amount(p_instance_id bigint, p_amount numeric) TO service_role;


--
-- Name: FUNCTION update_goal_installment_amount(p_inst_id bigint, p_amount numeric); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.update_goal_installment_amount(p_inst_id bigint, p_amount numeric) TO anon;
GRANT ALL ON FUNCTION public.update_goal_installment_amount(p_inst_id bigint, p_amount numeric) TO authenticated;
GRANT ALL ON FUNCTION public.update_goal_installment_amount(p_inst_id bigint, p_amount numeric) TO service_role;


--
-- Name: FUNCTION update_installment_amount(p_inst_id bigint, p_amount numeric); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.update_installment_amount(p_inst_id bigint, p_amount numeric) TO anon;
GRANT ALL ON FUNCTION public.update_installment_amount(p_inst_id bigint, p_amount numeric) TO authenticated;
GRANT ALL ON FUNCTION public.update_installment_amount(p_inst_id bigint, p_amount numeric) TO service_role;


--
-- Name: FUNCTION update_transaction(p_id bigint, p_description text, p_amount numeric, p_category text, p_card_id bigint, p_benefit_id bigint, p_is_expectation boolean, p_debit_card_id bigint, p_payment_method text, p_payment_date date, p_payment_time time without time zone, p_type text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.update_transaction(p_id bigint, p_description text, p_amount numeric, p_category text, p_card_id bigint, p_benefit_id bigint, p_is_expectation boolean, p_debit_card_id bigint, p_payment_method text, p_payment_date date, p_payment_time time without time zone, p_type text) TO anon;
GRANT ALL ON FUNCTION public.update_transaction(p_id bigint, p_description text, p_amount numeric, p_category text, p_card_id bigint, p_benefit_id bigint, p_is_expectation boolean, p_debit_card_id bigint, p_payment_method text, p_payment_date date, p_payment_time time without time zone, p_type text) TO authenticated;
GRANT ALL ON FUNCTION public.update_transaction(p_id bigint, p_description text, p_amount numeric, p_category text, p_card_id bigint, p_benefit_id bigint, p_is_expectation boolean, p_debit_card_id bigint, p_payment_method text, p_payment_date date, p_payment_time time without time zone, p_type text) TO service_role;


--
-- Name: TABLE benefit_cards; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.benefit_cards TO anon;
GRANT ALL ON TABLE public.benefit_cards TO authenticated;
GRANT ALL ON TABLE public.benefit_cards TO service_role;


--
-- Name: SEQUENCE benefit_cards_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.benefit_cards_id_seq TO anon;
GRANT ALL ON SEQUENCE public.benefit_cards_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.benefit_cards_id_seq TO service_role;


--
-- Name: TABLE benefit_renewals; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.benefit_renewals TO anon;
GRANT ALL ON TABLE public.benefit_renewals TO authenticated;
GRANT ALL ON TABLE public.benefit_renewals TO service_role;


--
-- Name: SEQUENCE benefit_renewals_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.benefit_renewals_id_seq TO anon;
GRANT ALL ON SEQUENCE public.benefit_renewals_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.benefit_renewals_id_seq TO service_role;


--
-- Name: TABLE card_invoices; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.card_invoices TO anon;
GRANT ALL ON TABLE public.card_invoices TO authenticated;
GRANT ALL ON TABLE public.card_invoices TO service_role;


--
-- Name: SEQUENCE card_invoices_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.card_invoices_id_seq TO anon;
GRANT ALL ON SEQUENCE public.card_invoices_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.card_invoices_id_seq TO service_role;


--
-- Name: TABLE card_purchases; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.card_purchases TO anon;
GRANT ALL ON TABLE public.card_purchases TO authenticated;
GRANT ALL ON TABLE public.card_purchases TO service_role;


--
-- Name: SEQUENCE card_purchases_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.card_purchases_id_seq TO anon;
GRANT ALL ON SEQUENCE public.card_purchases_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.card_purchases_id_seq TO service_role;


--
-- Name: TABLE card_transactions; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.card_transactions TO anon;
GRANT ALL ON TABLE public.card_transactions TO authenticated;
GRANT ALL ON TABLE public.card_transactions TO service_role;


--
-- Name: SEQUENCE card_transactions_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.card_transactions_id_seq TO anon;
GRANT ALL ON SEQUENCE public.card_transactions_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.card_transactions_id_seq TO service_role;


--
-- Name: TABLE credit_card_payments; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.credit_card_payments TO anon;
GRANT ALL ON TABLE public.credit_card_payments TO authenticated;
GRANT ALL ON TABLE public.credit_card_payments TO service_role;


--
-- Name: SEQUENCE credit_card_payments_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.credit_card_payments_id_seq TO anon;
GRANT ALL ON SEQUENCE public.credit_card_payments_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.credit_card_payments_id_seq TO service_role;


--
-- Name: TABLE credit_cards; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.credit_cards TO anon;
GRANT ALL ON TABLE public.credit_cards TO authenticated;
GRANT ALL ON TABLE public.credit_cards TO service_role;


--
-- Name: SEQUENCE credit_cards_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.credit_cards_id_seq TO anon;
GRANT ALL ON SEQUENCE public.credit_cards_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.credit_cards_id_seq TO service_role;


--
-- Name: TABLE debit_cards; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.debit_cards TO anon;
GRANT ALL ON TABLE public.debit_cards TO authenticated;
GRANT ALL ON TABLE public.debit_cards TO service_role;


--
-- Name: SEQUENCE debit_cards_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.debit_cards_id_seq TO anon;
GRANT ALL ON SEQUENCE public.debit_cards_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.debit_cards_id_seq TO service_role;


--
-- Name: TABLE debt_installments; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.debt_installments TO anon;
GRANT ALL ON TABLE public.debt_installments TO authenticated;
GRANT ALL ON TABLE public.debt_installments TO service_role;


--
-- Name: SEQUENCE debt_installments_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.debt_installments_id_seq TO anon;
GRANT ALL ON SEQUENCE public.debt_installments_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.debt_installments_id_seq TO service_role;


--
-- Name: TABLE debts; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.debts TO anon;
GRANT ALL ON TABLE public.debts TO authenticated;
GRANT ALL ON TABLE public.debts TO service_role;


--
-- Name: SEQUENCE debts_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.debts_id_seq TO anon;
GRANT ALL ON SEQUENCE public.debts_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.debts_id_seq TO service_role;


--
-- Name: TABLE fixed_bill_instances; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.fixed_bill_instances TO anon;
GRANT ALL ON TABLE public.fixed_bill_instances TO authenticated;
GRANT ALL ON TABLE public.fixed_bill_instances TO service_role;


--
-- Name: SEQUENCE fixed_bill_instances_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.fixed_bill_instances_id_seq TO anon;
GRANT ALL ON SEQUENCE public.fixed_bill_instances_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.fixed_bill_instances_id_seq TO service_role;


--
-- Name: TABLE fixed_bills; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.fixed_bills TO anon;
GRANT ALL ON TABLE public.fixed_bills TO authenticated;
GRANT ALL ON TABLE public.fixed_bills TO service_role;


--
-- Name: SEQUENCE fixed_bills_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.fixed_bills_id_seq TO anon;
GRANT ALL ON SEQUENCE public.fixed_bills_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.fixed_bills_id_seq TO service_role;


--
-- Name: TABLE goal_installments; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.goal_installments TO anon;
GRANT ALL ON TABLE public.goal_installments TO authenticated;
GRANT ALL ON TABLE public.goal_installments TO service_role;


--
-- Name: SEQUENCE goal_installments_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.goal_installments_id_seq TO anon;
GRANT ALL ON SEQUENCE public.goal_installments_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.goal_installments_id_seq TO service_role;


--
-- Name: TABLE goals; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.goals TO anon;
GRANT ALL ON TABLE public.goals TO authenticated;
GRANT ALL ON TABLE public.goals TO service_role;


--
-- Name: SEQUENCE goals_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.goals_id_seq TO anon;
GRANT ALL ON SEQUENCE public.goals_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.goals_id_seq TO service_role;


--
-- Name: TABLE investment_movements; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.investment_movements TO anon;
GRANT ALL ON TABLE public.investment_movements TO authenticated;
GRANT ALL ON TABLE public.investment_movements TO service_role;


--
-- Name: SEQUENCE investment_movements_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.investment_movements_id_seq TO anon;
GRANT ALL ON SEQUENCE public.investment_movements_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.investment_movements_id_seq TO service_role;


--
-- Name: TABLE investments; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.investments TO anon;
GRANT ALL ON TABLE public.investments TO authenticated;
GRANT ALL ON TABLE public.investments TO service_role;


--
-- Name: SEQUENCE investments_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.investments_id_seq TO anon;
GRANT ALL ON SEQUENCE public.investments_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.investments_id_seq TO service_role;


--
-- Name: TABLE investor_profile_results; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.investor_profile_results TO anon;
GRANT ALL ON TABLE public.investor_profile_results TO authenticated;
GRANT ALL ON TABLE public.investor_profile_results TO service_role;


--
-- Name: SEQUENCE investor_profile_results_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.investor_profile_results_id_seq TO anon;
GRANT ALL ON SEQUENCE public.investor_profile_results_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.investor_profile_results_id_seq TO service_role;


--
-- Name: TABLE investor_target_allocations; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.investor_target_allocations TO anon;
GRANT ALL ON TABLE public.investor_target_allocations TO authenticated;
GRANT ALL ON TABLE public.investor_target_allocations TO service_role;


--
-- Name: SEQUENCE investor_target_allocations_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.investor_target_allocations_id_seq TO anon;
GRANT ALL ON SEQUENCE public.investor_target_allocations_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.investor_target_allocations_id_seq TO service_role;


--
-- Name: TABLE mock_portfolio_items; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.mock_portfolio_items TO anon;
GRANT ALL ON TABLE public.mock_portfolio_items TO authenticated;
GRANT ALL ON TABLE public.mock_portfolio_items TO service_role;


--
-- Name: SEQUENCE mock_portfolio_items_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.mock_portfolio_items_id_seq TO anon;
GRANT ALL ON SEQUENCE public.mock_portfolio_items_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.mock_portfolio_items_id_seq TO service_role;


--
-- Name: TABLE mock_portfolios; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.mock_portfolios TO anon;
GRANT ALL ON TABLE public.mock_portfolios TO authenticated;
GRANT ALL ON TABLE public.mock_portfolios TO service_role;


--
-- Name: SEQUENCE mock_portfolios_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.mock_portfolios_id_seq TO anon;
GRANT ALL ON SEQUENCE public.mock_portfolios_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.mock_portfolios_id_seq TO service_role;


--
-- Name: TABLE monthly_plan_items; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.monthly_plan_items TO anon;
GRANT ALL ON TABLE public.monthly_plan_items TO authenticated;
GRANT ALL ON TABLE public.monthly_plan_items TO service_role;


--
-- Name: SEQUENCE monthly_plan_items_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.monthly_plan_items_id_seq TO anon;
GRANT ALL ON SEQUENCE public.monthly_plan_items_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.monthly_plan_items_id_seq TO service_role;


--
-- Name: TABLE monthly_plans; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.monthly_plans TO anon;
GRANT ALL ON TABLE public.monthly_plans TO authenticated;
GRANT ALL ON TABLE public.monthly_plans TO service_role;


--
-- Name: SEQUENCE monthly_plans_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.monthly_plans_id_seq TO anon;
GRANT ALL ON SEQUENCE public.monthly_plans_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.monthly_plans_id_seq TO service_role;


--
-- Name: TABLE months; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.months TO anon;
GRANT ALL ON TABLE public.months TO authenticated;
GRANT ALL ON TABLE public.months TO service_role;


--
-- Name: SEQUENCE months_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.months_id_seq TO anon;
GRANT ALL ON SEQUENCE public.months_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.months_id_seq TO service_role;


--
-- Name: TABLE plan_income_items; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.plan_income_items TO anon;
GRANT ALL ON TABLE public.plan_income_items TO authenticated;
GRANT ALL ON TABLE public.plan_income_items TO service_role;


--
-- Name: SEQUENCE plan_income_items_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.plan_income_items_id_seq TO anon;
GRANT ALL ON SEQUENCE public.plan_income_items_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.plan_income_items_id_seq TO service_role;


--
-- Name: TABLE plan_income_receipts; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.plan_income_receipts TO anon;
GRANT ALL ON TABLE public.plan_income_receipts TO authenticated;
GRANT ALL ON TABLE public.plan_income_receipts TO service_role;


--
-- Name: SEQUENCE plan_income_receipts_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.plan_income_receipts_id_seq TO anon;
GRANT ALL ON SEQUENCE public.plan_income_receipts_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.plan_income_receipts_id_seq TO service_role;


--
-- Name: TABLE transactions; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.transactions TO anon;
GRANT ALL ON TABLE public.transactions TO authenticated;
GRANT ALL ON TABLE public.transactions TO service_role;


--
-- Name: SEQUENCE transactions_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE public.transactions_id_seq TO anon;
GRANT ALL ON SEQUENCE public.transactions_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.transactions_id_seq TO service_role;


--
-- Name: TABLE user_settings; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE public.user_settings TO anon;
GRANT ALL ON TABLE public.user_settings TO authenticated;
GRANT ALL ON TABLE public.user_settings TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO service_role;


--
-- PostgreSQL database dump complete
--


