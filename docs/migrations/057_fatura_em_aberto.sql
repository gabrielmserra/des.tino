-- =====================================================================
-- Compra no cartão existe uma vez só, no mês em que foi feita.
--
-- 1) create_month deixa de copiar pro mês novo as compras do cartão
--    feitas após o fechamento (011/032). A cópia nascia sem payment_date,
--    então nunca entrava na fatura (que filtra por data, ver 035), não
--    sumia quando a fatura era paga e contava o gasto de novo em
--    get_expenses_by_category no mês novo.
-- 2) get_open_card_purchases devolve as compras de meses ANTERIORES ao
--    mês informado que ainda não foram faturadas (invoice_id null) --
--    alimenta o bloco "Fatura em aberto" em Lançamentos. Só leitura, não
--    entra em nenhum total. A compra sai da lista quando a fatura é paga
--    (pay_card_bill) ou vence (settle_due_card_invoices).
--    Compras sem payment_date ficam de fora: a fatura não as enxerga, e
--    elas nunca sairiam da lista.
--
-- Não altera nem apaga nenhum lançamento existente.
-- Rodar no SQL Editor do Supabase (após 001-056).
-- =====================================================================

create or replace function create_month(p_name text, p_year int, p_month int)
returns bigint
language plpgsql
as $$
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

create or replace function get_open_card_purchases(p_month_id bigint)
returns setof transactions
language sql
stable
as $$
  select t.*
  from transactions t
  join months tm  on tm.id = t.month_id
  join months ref on ref.id = p_month_id
  where t.user_id = auth.uid()
    and ref.user_id = auth.uid()
    and t.card_id is not null
    and t.type = 'saida_variavel'
    and coalesce(t.is_expectation, false) = false
    and t.invoice_id is null
    and t.payment_date is not null
    and (tm.year, tm.month) < (ref.year, ref.month)
  order by t.payment_date desc, t.id desc;
$$;

grant execute on function create_month(text, int, int)      to authenticated;
grant execute on function get_open_card_purchases(bigint)   to authenticated;
