import { supabase } from './supabase'
import { DEFAULT_IMPORT_CUTOFF_DAY, MONTHS_PT } from './format'
import { suggestAllocations } from './planStrategy'
import { DEFAULT_TARGET_ALLOCATIONS } from './targetAllocationDefaults'
import type {
  Month,
  MonthSummary,
  CategoryTotal,
  Transaction,
  CardOverview,
  CardInvoice,
  CardBasic,
  BenefitBasic,
  BenefitOverview,
  RenewalSummary,
  Plan,
  PlanItem,
  PlanItemInput,
  PlanIncomeItem,
  PlanIncomeItemInput,
  DebitCard,
  Debt,
  DebtInstallment,
  DebtInstallmentInput,
  DebtOverview,
  FixedBill,
  FixedBillInstance,
  Investment,
  InvestmentMovement,
  MovementType,
  InvestorProfileResult,
  TargetAllocation,
  MockPortfolio,
  MockPortfolioItem,
  MockPortfolioItemInput,
  Goal,
  GoalInstallment,
  GoalInstallmentInput,
  DashboardCardEntry,
  CardPurchaseInstallmentInput,
  FutureCommitment,
  ImportRule,
} from './types'

export async function fetchMonths(): Promise<Month[]> {
  const { data, error } = await supabase
    .from('months')
    .select('*')
    .order('year', { ascending: false })
    .order('month', { ascending: false })
  if (error) throw error
  return data ?? []
}

export async function createMonth(name: string, year: number, month: number): Promise<number> {
  const { data, error } = await supabase.rpc('create_month', {
    p_name: name,
    p_year: year,
    p_month: month,
  })
  if (error) throw error
  return data as number
}

export async function renameMonth(id: number, name: string, year: number, month: number): Promise<void> {
  const { error } = await supabase.from('months').update({ name, year, month }).eq('id', id)
  if (error) throw error
}

export async function deleteMonth(id: number): Promise<void> {
  const { error } = await supabase.from('months').delete().eq('id', id)
  if (error) throw error
}

export async function setMonthOpeningBalance(id: number, value: number | null): Promise<void> {
  const { error } = await supabase.from('months').update({ opening_balance: value }).eq('id', id)
  if (error) throw error
}

export async function fetchTheme(): Promise<string> {
  const { data, error } = await supabase.from('user_settings').select('theme').maybeSingle()
  if (error) throw error
  return data?.theme ?? 'Esmeralda'
}

export async function saveTheme(theme: string): Promise<void> {
  const { error } = await supabase.from('user_settings').upsert({ theme }, { onConflict: 'user_id' })
  if (error) throw error
}

export async function fetchDashboardConfig(): Promise<DashboardCardEntry[] | null> {
  const { data, error } = await supabase.from('user_settings').select('dashboard_cards').maybeSingle()
  if (error) throw error
  return (data?.dashboard_cards as DashboardCardEntry[] | null) ?? null
}

export async function saveDashboardConfig(config: DashboardCardEntry[]): Promise<void> {
  const { error } = await supabase
    .from('user_settings')
    .upsert({ dashboard_cards: config }, { onConflict: 'user_id' })
  if (error) throw error
}

export async function fetchImportCutoffDay(): Promise<number> {
  try {
    const { data, error } = await supabase.from('user_settings').select('import_cutoff_day').maybeSingle()
    if (error) throw error
    return data?.import_cutoff_day ?? DEFAULT_IMPORT_CUTOFF_DAY
  } catch {
    // Migration 018 (coluna import_cutoff_day) ainda não rodou no Supabase.
    return DEFAULT_IMPORT_CUTOFF_DAY
  }
}

export async function saveImportCutoffDay(day: number): Promise<number> {
  const { error } = await supabase
    .from('user_settings')
    .upsert({ import_cutoff_day: day }, { onConflict: 'user_id' })
  if (error) throw error

  const { data, error: rpcError } = await supabase.rpc('recompute_cutoff_months', { p_cutoff_day: day })
  if (rpcError) throw rpcError
  return (data as number) ?? 0
}

export async function fetchMonthSummary(monthId: number): Promise<MonthSummary> {
  const { data, error } = await supabase.rpc('get_month_summary', {
    p_month_id: monthId,
  })
  if (error) throw error
  return data as MonthSummary
}

export async function fetchExpensesByCategory(
  monthId: number,
): Promise<CategoryTotal[]> {
  const { data, error } = await supabase.rpc('get_expenses_by_category', {
    p_month_id: monthId,
  })
  if (error) throw error
  return (data ?? []).map((r: { category: string; total: number | string }) => ({
    category: r.category,
    total: Number(r.total),
  }))
}

export async function fetchTransactions(monthId: number): Promise<Transaction[]> {
  const { data, error } = await supabase
    .from('transactions')
    .select('*')
    .eq('month_id', monthId)
    .order('id', { ascending: false })
  if (error) throw error
  return data ?? []
}

export type DailySpendingPoint = { date: string; total: number }

/** Gasto real por dia nos últimos `days` dias (hoje incluso), mesma regra de
 * exclusão do resto do app (ignora previstos, compras no cartão ainda não
 * pagas, gastos em VR/VA). Não depende do mês/período — olha a data real do
 * lançamento (payment_date, ou created_at se não tiver). */
export async function fetchDailySpending(days = 7): Promise<DailySpendingPoint[]> {
  const today = new Date()
  const window: string[] = []
  for (let i = days - 1; i >= 0; i--) {
    const d = new Date(today)
    d.setDate(d.getDate() - i)
    window.push(d.toISOString().slice(0, 10))
  }
  const totals = new Map(window.map((d) => [d, 0]))

  const { data, error } = await supabase
    .from('transactions')
    .select('type,amount,card_id,benefit_id,is_expectation,payment_date,created_at')
  if (error) throw error

  for (const row of data ?? []) {
    if (row.type !== 'saida_fixa' && row.type !== 'saida_variavel') continue
    if (row.is_expectation) continue
    if (row.card_id && row.type === 'saida_variavel') continue
    if (row.benefit_id) continue
    const raw = row.payment_date || row.created_at
    if (!raw) continue
    const day = String(raw).slice(0, 10)
    if (totals.has(day)) totals.set(day, (totals.get(day) ?? 0) + Number(row.amount || 0))
  }

  return window.map((date) => ({ date, total: totals.get(date) ?? 0 }))
}

export async function fetchBenefitTotal(): Promise<number> {
  const { data, error } = await supabase.rpc('get_benefit_balance_total')
  if (error) throw error
  return Number(data ?? 0)
}

export async function fetchTotalInvestments(): Promise<number> {
  const { data, error } = await supabase.rpc('get_total_investments')
  if (error) throw error
  return Number(data ?? 0)
}

export async function fetchExpensesByPaymentMethod(monthId: number): Promise<CategoryTotal[]> {
  const { data, error } = await supabase.rpc('get_expenses_by_payment_method', {
    p_month_id: monthId,
  })
  if (error) throw error
  return (data ?? []).map((r: { payment_method: string; total: number | string }) => ({
    category: r.payment_method,
    total: Number(r.total),
  }))
}

export async function ensureMonth(name: string, year: number, month: number): Promise<number> {
  const { data, error } = await supabase.rpc('ensure_month', {
    p_name: name,
    p_year: year,
    p_month: month,
  })
  if (error) throw error
  return data as number
}

// ── Escrita (via RPC centralizada no Postgres) ───────────────────────
export type TxInput = {
  type: string
  description: string
  amount: number
  category: string
  is_expectation: boolean
  card_id?: number | null
  benefit_id?: number | null
  debit_card_id?: number | null
  payment_method?: string | null
  payment_date?: string | null
  payment_time?: string | null
}

export async function addTransaction(monthId: number, tx: TxInput): Promise<void> {
  const { error } = await supabase.rpc('add_transaction', {
    p_month_id: monthId,
    p_type: tx.type,
    p_description: tx.description,
    p_amount: tx.amount,
    p_category: tx.category,
    p_is_expectation: tx.is_expectation,
    p_card_id: tx.card_id ?? null,
    p_benefit_id: tx.benefit_id ?? null,
    p_debit_card_id: tx.debit_card_id ?? null,
    p_payment_method: tx.payment_method ?? null,
    p_payment_date: tx.payment_date ?? null,
    p_payment_time: tx.payment_time ?? null,
  })
  if (error) throw error
}

export async function updateTransaction(id: number, tx: TxInput): Promise<void> {
  const { error } = await supabase.rpc('update_transaction', {
    p_id: id,
    p_description: tx.description,
    p_amount: tx.amount,
    p_category: tx.category,
    p_is_expectation: tx.is_expectation,
    p_card_id: tx.card_id ?? null,
    p_benefit_id: tx.benefit_id ?? null,
    p_debit_card_id: tx.debit_card_id ?? null,
    p_payment_method: tx.payment_method ?? null,
    p_payment_date: tx.payment_date ?? null,
    p_payment_time: tx.payment_time ?? null,
    p_type: tx.type,
  })
  if (error) throw error
}

export async function deleteTransaction(id: number): Promise<void> {
  const { error } = await supabase.rpc('delete_transaction', { p_id: id })
  if (error) throw error
}

// ── Cartões de crédito ────────────────────────────────────────────────
// CRUD simples via tabela (sem regra de negócio → sem RPC). O overview
// (gasto/disponível/dias) e o pagamento de fatura são RPCs (têm cálculo
// e efeito colateral, precisam ser a mesma fonte de verdade do desktop).
export type CardInput = {
  name: string
  limit: number
  due_day: number
  closing_day: number
  color: string
}

export async function fetchCardsOverview(monthId: number): Promise<CardOverview[]> {
  const { data, error } = await supabase.rpc('get_cards_overview', {
    p_month_id: monthId,
  })
  if (error) throw error
  return (data ?? []) as CardOverview[]
}

export async function createCard(card: CardInput): Promise<void> {
  const { error } = await supabase.from('credit_cards').insert({
    name: card.name,
    limit: card.limit,
    due_day: card.due_day,
    closing_day: card.closing_day,
    color: card.color,
  })
  if (error) throw error
}

export async function updateCard(id: number, card: CardInput): Promise<void> {
  const { error } = await supabase
    .from('credit_cards')
    .update({
      name: card.name,
      limit: card.limit,
      due_day: card.due_day,
      closing_day: card.closing_day,
      color: card.color,
    })
    .eq('id', id)
  if (error) throw error
}

export async function deleteCard(id: number): Promise<void> {
  const { error } = await supabase.from('credit_cards').delete().eq('id', id)
  if (error) throw error
}

// Lista leve p/ o seletor de origem no formulário de lançamento
export async function fetchCardsBasic(): Promise<CardBasic[]> {
  const { data, error } = await supabase
    .from('credit_cards')
    .select('id, name, color')
    .order('created_at')
  if (error) throw error
  return data ?? []
}

export async function fetchBenefitsBasic(): Promise<BenefitBasic[]> {
  const { data, error } = await supabase
    .from('benefit_cards')
    .select('id, name, benefit_type, color, balance')
    .is('archived_at', null)
    .order('created_at')
  if (error) throw error
  return (data ?? []).map((b) => ({ ...b, balance: Number(b.balance) }))
}

export async function payCardBill(cardId: number, monthId: number): Promise<number> {
  const { data, error } = await supabase.rpc('pay_card_bill', {
    p_card_id: cardId,
    p_month_id: monthId,
  })
  if (error) throw error
  return Number(data ?? 0)
}

// Compras no cartão de meses anteriores ainda não faturadas (migração 057).
// Só exibição: não entra em nenhum total do mês.
export async function fetchOpenCardPurchases(monthId: number): Promise<Transaction[]> {
  const { data, error } = await supabase.rpc('get_open_card_purchases', { p_month_id: monthId })
  if (error) throw error
  return (data ?? []) as Transaction[]
}

export async function fetchCardInvoices(cardId: number): Promise<CardInvoice[]> {
  const { data, error } = await supabase.rpc('get_card_invoices', { p_card_id: cardId })
  if (error) throw error
  return (data ?? []) as CardInvoice[]
}

export async function fetchCardInvoiceTransactions(invoiceId: number): Promise<Transaction[]> {
  const { data, error } = await supabase
    .from('transactions')
    .select('*')
    .eq('invoice_id', invoiceId)
    .order('payment_date', { ascending: false })
  if (error) throw error
  return data ?? []
}

// Quita faturas fechadas cujo vencimento já passou e que não foram pagas
// manualmente — chamada uma vez por sessão (ver useCardInvoicesSettle em
// Layout.tsx), mesmo padrão de applyAllDueRenewals pras renovações de VR/VA.
export async function settleDueCardInvoices(): Promise<number> {
  const { data, error } = await supabase.rpc('settle_due_card_invoices')
  if (error) throw error
  return Number(data ?? 0)
}

export async function createCardPurchase(
  cardId: number,
  description: string,
  category: string,
  installments: CardPurchaseInstallmentInput[],
): Promise<number> {
  const { data, error } = await supabase.rpc('create_card_purchase', {
    p_card_id: cardId,
    p_description: description,
    p_category: category || 'Outros',
    p_installments: installments,
  })
  if (error) throw error
  return Number(data)
}

export async function deleteRemainingCardPurchaseInstallments(purchaseId: number): Promise<void> {
  const { error } = await supabase.rpc('delete_remaining_card_purchase_installments', {
    p_purchase_id: purchaseId,
  })
  if (error) throw error
}

// ── Benefícios VR/VA ──────────────────────────────────────────────────
// Criação e a lista com dias-até-renovar são RPC (têm cálculo de data).
// Editar/ajustar saldo/arquivar são updates simples direto na tabela.
export type BenefitInput = {
  name: string
  benefit_type: string
  renewal_day: number
  recharge_amount: number
  recharge_mode: string
  color: string
}

export async function fetchBenefitsOverview(): Promise<BenefitOverview[]> {
  const { data, error } = await supabase.rpc('get_benefits_overview')
  if (error) throw error
  return (data ?? []) as BenefitOverview[]
}

export async function createBenefit(
  input: BenefitInput & { balance: number },
): Promise<void> {
  const { error } = await supabase.rpc('create_benefit', {
    p_name: input.name,
    p_benefit_type: input.benefit_type,
    p_balance: input.balance,
    p_renewal_day: input.renewal_day,
    p_recharge_amount: input.recharge_amount,
    p_recharge_mode: input.recharge_mode,
    p_color: input.color,
  })
  if (error) throw error
}

export async function updateBenefit(id: number, input: BenefitInput): Promise<void> {
  const { error } = await supabase
    .from('benefit_cards')
    .update({
      name: input.name,
      benefit_type: input.benefit_type,
      renewal_day: input.renewal_day,
      recharge_amount: input.recharge_amount,
      recharge_mode: input.recharge_mode,
      color: input.color,
    })
    .eq('id', id)
  if (error) throw error
}

export async function setBenefitBalance(id: number, balance: number): Promise<void> {
  const { error } = await supabase.from('benefit_cards').update({ balance }).eq('id', id)
  if (error) throw error
}

export async function archiveBenefit(id: number): Promise<void> {
  const { error } = await supabase
    .from('benefit_cards')
    .update({ archived_at: new Date().toISOString() })
    .eq('id', id)
  if (error) throw error
}

export async function applyAllDueRenewals(): Promise<RenewalSummary[]> {
  const { data, error } = await supabase.rpc('apply_all_due_renewals')
  if (error) throw error
  return (data ?? []) as RenewalSummary[]
}

// ── Planejamento Mensal ───────────────────────────────────────────────
// Leituras diretas (sem regra de negócio); investimentos/renda usam RPCs
// leves (cálculo simples). save_plan é RPC (upsert + fecha planos antigos).
export async function fetchPlan(monthId: number): Promise<Plan | null> {
  const { data, error } = await supabase
    .from('monthly_plans')
    .select('*')
    .eq('month_id', monthId)
    .maybeSingle()
  if (error) throw error
  return data
}

export async function fetchPlanItems(planId: number): Promise<PlanItem[]> {
  const { data, error } = await supabase
    .from('monthly_plan_items')
    .select('*')
    .eq('plan_id', planId)
    .order('planned_amount', { ascending: false })
  if (error) throw error
  return data ?? []
}

export async function fetchPlanIncomeItems(planId: number): Promise<PlanIncomeItem[]> {
  const { data, error } = await supabase
    .from('plan_income_items')
    .select('*')
    .eq('plan_id', planId)
    .order('expected_day')
  if (error) throw error
  return data ?? []
}

export async function fetchMonthInvestmentNet(monthId: number): Promise<number> {
  const { data, error } = await supabase.rpc('get_month_investment_net', {
    p_month_id: monthId,
  })
  if (error) throw error
  return Number(data ?? 0)
}

export async function fetchMonthIncome(
  monthId: number,
  includeExpectations = false,
): Promise<number> {
  const { data, error } = await supabase.rpc('get_month_income', {
    p_month_id: monthId,
    p_include_expectations: includeExpectations,
  })
  if (error) throw error
  return Number(data ?? 0)
}

/** Realizado por categoria: gastos + aporte líquido (mesma regra do desktop). */
export async function fetchPlanRealized(monthId: number): Promise<Record<string, number>> {
  const [cats, invNet] = await Promise.all([
    fetchExpensesByCategory(monthId),
    fetchMonthInvestmentNet(monthId),
  ])
  const realized: Record<string, number> = {}
  for (const c of cats) realized[c.category] = c.total
  if (invNet > 0) realized['Investimentos'] = invNet
  return realized
}

/** Até 3 meses anteriores ao mês dado (mais recente primeiro), p/ sugestão. */
export function priorMonths(months: Month[], current: Month, n = 3): Month[] {
  const key = current.year * 100 + current.month
  return months.filter((m) => m.year * 100 + m.month < key).slice(0, n)
}

export type MonthSeriesPoint = { month: Month; summary: MonthSummary }

/** Série de até n meses terminando no mês atual (mais antigo → mais novo), p/ gráficos de evolução. */
export async function fetchMonthSeries(
  months: Month[],
  current: Month,
  n = 6,
): Promise<MonthSeriesPoint[]> {
  const prior = priorMonths(months, current, n - 1)
  const ordered = [...prior].reverse().concat(current)
  const summaries = await Promise.all(ordered.map((m) => fetchMonthSummary(m.id)))
  return ordered.map((m, i) => ({ month: m, summary: summaries[i] }))
}

/** Resumo dos até n meses anteriores ao mês dado (mais recente primeiro), p/ o Guru Financeiro. */
export async function fetchMonthSummaryHistory(
  months: Month[],
  current: Month,
  n = 3,
): Promise<MonthSummary[]> {
  const prior = priorMonths(months, current, n)
  return Promise.all(prior.map((m) => fetchMonthSummary(m.id)))
}

export async function fetchPlanHistory(
  months: Month[],
  current: Month,
): Promise<{ expensesHistory: Record<string, number>[]; incomeHistory: number[] }> {
  const prior = priorMonths(months, current, 3)
  const expensesHistory: Record<string, number>[] = []
  const incomeHistory: number[] = []
  for (const m of prior) {
    const [cats, invNet, income] = await Promise.all([
      fetchExpensesByCategory(m.id),
      fetchMonthInvestmentNet(m.id),
      fetchMonthIncome(m.id),
    ])
    const catTotals: Record<string, number> = {}
    for (const c of cats) catTotals[c.category] = c.total
    if (invNet > 0) catTotals['Investimentos'] = invNet
    expensesHistory.push(catTotals)
    incomeHistory.push(income)
  }
  return { expensesHistory, incomeHistory }
}

export async function savePlan(
  monthId: number,
  income: number,
  items: PlanItemInput[],
  incomeItems: PlanIncomeItemInput[],
): Promise<void> {
  const { error } = await supabase.rpc('save_plan', {
    p_month_id: monthId,
    p_income: income,
    p_items: items,
    p_income_items: incomeItems,
  })
  if (error) throw error
}

/** Gera o plano do mês novo sozinho, sem exigir clique em "Salvar plano":
 * copia as entradas de renda esperadas do mês anterior (mesmo dia, mesmo
 * valor -- corrente contínua, editável depois em "Editar entradas") e
 * sugere categorias com a mesma fórmula do fluxo manual
 * (suggestAllocations, histórico ponderado). Não faz nada se o mês
 * anterior não tinha plano (nada pra copiar -- ex.: primeiro mês de uso)
 * ou se o mês novo já tem plano por algum motivo (nunca sobrescreve um
 * plano existente). Itens obrigatórios de dívida entram depois, pelo
 * syncDebtsIntoPlan já chamado ao abrir o Planejamento -- não duplicado
 * aqui, igual o fluxo manual do site também não faz. */
export async function autoGeneratePlan(months: Month[], newMonth: Month): Promise<void> {
  try {
    const existing = await fetchPlan(newMonth.id)
    if (existing) return
    const prevMonth = priorMonths(months, newMonth, 1)[0]
    if (!prevMonth) return
    const prevPlan = await fetchPlan(prevMonth.id)
    if (!prevPlan) return
    const prevIncomeItems = await fetchPlanIncomeItems(prevPlan.id)
    if (prevIncomeItems.length === 0) return
    const incomeItems: PlanIncomeItemInput[] = prevIncomeItems.map((it) => ({
      amount: it.amount,
      expected_day: it.expected_day,
      is_last_business_day: it.is_last_business_day,
    }))
    const income = incomeItems.reduce((a, i) => a + i.amount, 0)

    const { expensesHistory, incomeHistory } = await fetchPlanHistory(months, newMonth)
    const suggestions = suggestAllocations(expensesHistory, incomeHistory, income)
    const items: PlanItemInput[] = Object.entries(suggestions).map(([category, s]) => ({
      category,
      planned_amount: s.amount,
      suggested_amount: s.amount,
      is_eventual: s.eventual,
      is_mandatory: false,
    }))
    await savePlan(newMonth.id, income, items, incomeItems)
  } catch {
    // Auto-geração é um bônus -- se falhar, o usuário sempre pode gerar o
    // plano manualmente na aba Planejamento, igual antes desta feature.
  }
}

// ── Cartões de débito (exclusivo web/mobile) ─────────────────────────
// Não há mais UI pra cadastrar/editar/excluir cartão de débito — só
// listar os que já existem, pro seletor de forma de pagamento.
export async function fetchDebitCardsBasic(): Promise<DebitCard[]> {
  const { data, error } = await supabase
    .from('debit_cards')
    .select('id, name, color')
    .order('created_at')
  if (error) throw error
  return data ?? []
}

// ── Dívidas ───────────────────────────────────────────────────────────
// Leituras diretas nas tabelas (sem regra de negócio). Escrita com efeito
// colateral (recalcular total, gerar/apagar gasto, sincronizar plano) é
// RPC — mesma fonte de verdade do desktop.
export async function fetchDebts(): Promise<Debt[]> {
  const { data, error } = await supabase
    .from('debts')
    .select('*')
    .order('created_at', { ascending: false })
  if (error) throw error
  return data ?? []
}

export async function fetchAllInstallments(): Promise<DebtInstallment[]> {
  const { data, error } = await supabase
    .from('debt_installments')
    .select('*')
    .order('due_year')
    .order('due_month')
    .order('installment_number')
  if (error) throw error
  return data ?? []
}

export async function fetchDebtOverview(): Promise<DebtOverview> {
  const { data, error } = await supabase.rpc('get_debt_overview')
  if (error) throw error
  return data as DebtOverview
}

export async function fetchFutureCommitments(months = 6): Promise<FutureCommitment[]> {
  const { data, error } = await supabase.rpc('get_future_commitments', { p_months: months })
  if (error) throw error
  return (data ?? []) as FutureCommitment[]
}

export type BalanceProjection = {
  day: number
  balance: number
  next_income_day: number | null
}

// Simulação dia a dia (feita inteira no banco, migration 043) do saldo
// projetado até o fim do mês corrente — null quando o mês não é o mês
// corrente de verdade, ou quando não há nenhum dia em que o saldo
// cruzaria zero.
export async function fetchBalanceProjection(monthId: number): Promise<BalanceProjection | null> {
  const { data, error } = await supabase.rpc('get_balance_projection', { p_month_id: monthId })
  if (error) throw error
  return (data ?? null) as BalanceProjection | null
}

// ── Calendário financeiro (migration 049) ────────────────────────────
// Visão unificada sobre contas fixas, dívidas, metas, fatura de cartão
// e previstos/renda planejada — pura leitura, nenhuma tabela nova.
export type CalendarEvent = {
  event_date: string
  source: 'fixed_bill' | 'fixed_bill_projected' | 'debt' | 'goal' | 'card_invoice' | 'card_invoice_open'
    | 'card_installment' | 'expectation' | 'income' | 'income_projected'
  ref_table: string
  ref_id: number
  label: string
  amount: number
  is_income: boolean
  status: 'pending' | 'overdue'
  raw_date?: string | null
}

export type LivreParaGastar = {
  saldo_atual: number
  livre: number
  limite_dia: number
  saldo_minimo: number
  dia_critico: string
  primeiro_negativo?: string | null
  entradas: number
  saidas: number
  dias: number
  sem_renda: boolean
}

// Card "Livre para gastar" (migration 051): saldo real de hoje simulado
// dia a dia pelos próximos `days` dias sobre get_calendar_events — livre =
// menor saldo do período, limite_dia = menor saldo(t)/t.
// extraAmount/extraDate (migração 053): simula uma saída hipotética ("e se
// eu gastar R$ X?") sem gravar nada.
export async function fetchLivreParaGastar(
  days = 45, extraAmount = 0, extraDate: string | null = null,
): Promise<LivreParaGastar | null> {
  const params: Record<string, unknown> = { p_horizon_days: days }
  if (extraAmount > 0) {
    params.p_extra_amount = extraAmount
    params.p_extra_date = extraDate
  }
  const { data, error } = await supabase.rpc('get_livre_para_gastar', params)
  if (error) throw error
  return (data ?? null) as LivreParaGastar | null
}

export async function fetchCalendarEvents(startDate: string, endDate: string): Promise<CalendarEvent[]> {
  const { data, error } = await supabase.rpc('get_calendar_events', {
    p_start: startDate, p_end: endDate,
  })
  if (error) throw error
  return (data ?? []) as CalendarEvent[]
}

// Despacha a ação de "marcar como feito" do Calendário pro RPC/fluxo que
// já existia antes dessa tela (ref_table vem de fetchCalendarEvents).
// Entrada prevista do planejamento (plan_income_items) vira "Recebido"
// (migração 056): grava a data original + valor em plan_income_receipts e
// ela some da projeção — pra salário que cai dividido em vários Pix.
export async function markCalendarEventDone(
  refTable: string, refId: number, eventDate: string,
  rawDate?: string | null, amount?: number,
): Promise<void> {
  if (refTable === 'plan_income_items') {
    const { error } = await supabase.from('plan_income_receipts').upsert(
      { expected_date: (rawDate ?? eventDate).slice(0, 10), amount: Number(amount ?? 0) },
      { onConflict: 'user_id,expected_date,amount' },
    )
    if (error) throw error
  } else if (refTable === 'fixed_bill_instances') {
    await payFixedBillInstance(refId)
  } else if (refTable === 'fixed_bills') {
    // Conta fixa projetada (mês sem instância ainda): cria a instância do
    // mês e paga ela.
    const year = Number(eventDate.slice(0, 4))
    const month = Number(eventDate.slice(5, 7))
    await ensureFixedBillInstances(year, month)
    const { data, error } = await supabase.from('fixed_bill_instances').select('id')
      .eq('bill_id', refId).eq('due_year', year).eq('due_month', month)
    if (error) throw error
    if (data && data.length > 0) await payFixedBillInstance(data[0].id as number)
  } else if (refTable === 'debt_installments') {
    await payInstallment(refId)
  } else if (refTable === 'goal_installments') {
    await contributeGoalInstallment(refId)
  } else if (refTable === 'credit_cards') {
    const year = Number(eventDate.slice(0, 4))
    const month = Number(eventDate.slice(5, 7))
    const monthId = await ensureMonth(`${MONTHS_PT[month - 1]} ${year}`, year, month)
    await payCardBill(refId, monthId)
  } else if (refTable === 'transactions') {
    const { error } = await supabase.from('transactions')
      .update({ is_expectation: false }).eq('id', refId)
    if (error) throw error
  }
}

export async function createDebt(
  description: string,
  creditor: string,
  category: string,
  notes: string,
  installments: DebtInstallmentInput[],
  interestRate: number | null = null,
): Promise<void> {
  const total = installments.reduce((a, i) => a + i.amount, 0)
  const { error } = await supabase.rpc('create_debt', {
    p_description: description,
    p_creditor: creditor || null,
    p_total_amount: total,
    p_category: category || 'Dívidas',
    p_notes: notes || null,
    p_installments: installments,
    p_interest_rate: interestRate,
  })
  if (error) throw error
}

export async function updateDebt(
  id: number,
  input: { description: string; creditor: string; category: string; notes: string; interest_rate: number | null },
): Promise<void> {
  const { error } = await supabase
    .from('debts')
    .update({
      description: input.description,
      creditor: input.creditor || null,
      category: input.category || 'Dívidas',
      notes: input.notes || null,
      interest_rate: input.interest_rate,
    })
    .eq('id', id)
  if (error) throw error
}

export async function rescheduleInstallment(instId: number, year: number, month: number): Promise<void> {
  const { error } = await supabase
    .from('debt_installments')
    .update({ due_year: year, due_month: month })
    .eq('id', instId)
  if (error) throw error
}

export async function updateInstallmentAmount(instId: number, amount: number): Promise<void> {
  const { error } = await supabase.rpc('update_installment_amount', {
    p_inst_id: instId,
    p_amount: amount,
  })
  if (error) throw error
}

// Dia de vencimento opcional da dívida/meta recorrente (migração 052) —
// vale pra todas as parcelas; só muda o dia em que aparecem no Calendário.
export async function setDebtDueDay(debtId: number, day: number | null): Promise<void> {
  const { error } = await supabase.from('debts').update({ due_day: day }).eq('id', debtId)
  if (error) throw error
}

export async function setGoalDueDay(goalId: number, day: number | null): Promise<void> {
  const { error } = await supabase.from('goals').update({ due_day: day }).eq('id', goalId)
  if (error) throw error
}

export async function payInstallment(instId: number): Promise<void> {
  const { error } = await supabase.rpc('pay_installment', { p_inst_id: instId })
  if (error) throw error
}

export async function undoInstallmentPayment(instId: number): Promise<void> {
  const { error } = await supabase.rpc('undo_installment_payment', { p_inst_id: instId })
  if (error) throw error
}

export async function deleteInstallment(instId: number, deleteExpense: boolean): Promise<void> {
  const { error } = await supabase.rpc('delete_installment', {
    p_inst_id: instId,
    p_delete_expense: deleteExpense,
  })
  if (error) throw error
}

export async function deleteDebt(debtId: number, deleteExpenses: boolean): Promise<void> {
  const { error } = await supabase.rpc('delete_debt', {
    p_debt_id: debtId,
    p_delete_expenses: deleteExpenses,
  })
  if (error) throw error
}

export async function syncDebtsIntoPlan(monthId: number): Promise<boolean> {
  const { data, error } = await supabase.rpc('sync_debts_into_plan', { p_month_id: monthId })
  if (error) throw error
  return Boolean(data)
}

// ── Contas Fixas ─────────────────────────────────────────────────────
// Igual Dívidas/Metas: marcar como paga é só um checklist — nunca cria
// lançamento nem mexe no saldo. Instâncias usam due_year/due_month
// (calendário real), não o mês de cobrança do app.

export async function fetchFixedBills(): Promise<FixedBill[]> {
  const { data, error } = await supabase
    .from('fixed_bills')
    .select('*')
    .order('created_at', { ascending: true })
  if (error) throw error
  return data ?? []
}

export async function fetchFixedBillInstances(): Promise<FixedBillInstance[]> {
  const { data, error } = await supabase.from('fixed_bill_instances').select('*')
  if (error) throw error
  return data ?? []
}

export async function ensureFixedBillInstances(year: number, month: number): Promise<true> {
  const { error } = await supabase.rpc('ensure_fixed_bill_instances', { p_year: year, p_month: month })
  if (error) throw error
  return true
}

export async function createFixedBill(
  name: string, amount: number, dueDay: number, category: string, paymentMethod: string | null,
): Promise<number> {
  const { data, error } = await supabase.rpc('create_fixed_bill', {
    p_name: name, p_amount: amount, p_due_day: dueDay,
    p_category: category, p_payment_method: paymentMethod,
  })
  if (error) throw error
  return data as number
}

export async function updateFixedBill(
  billId: number, name: string, amount: number, dueDay: number,
  category: string, paymentMethod: string | null, active: boolean,
): Promise<void> {
  const { error } = await supabase.rpc('update_fixed_bill', {
    p_bill_id: billId, p_name: name, p_amount: amount, p_due_day: dueDay,
    p_category: category, p_payment_method: paymentMethod, p_active: active,
  })
  if (error) throw error
}

export async function deleteFixedBill(billId: number): Promise<void> {
  const { error } = await supabase.rpc('delete_fixed_bill', { p_bill_id: billId })
  if (error) throw error
}

export async function updateFixedBillInstanceAmount(instanceId: number, amount: number): Promise<void> {
  const { error } = await supabase.rpc('update_fixed_bill_instance_amount', {
    p_instance_id: instanceId, p_amount: amount,
  })
  if (error) throw error
}

export async function payFixedBillInstance(instanceId: number): Promise<void> {
  const { error } = await supabase.rpc('pay_fixed_bill_instance', { p_instance_id: instanceId })
  if (error) throw error
}

export async function undoFixedBillPayment(instanceId: number): Promise<void> {
  const { error } = await supabase.rpc('undo_fixed_bill_payment', { p_instance_id: instanceId })
  if (error) throw error
}

export async function fetchPendingFixedBillsTotal(year: number, month: number): Promise<number> {
  const { data, error } = await supabase.rpc('get_pending_fixed_bills_total', { p_year: year, p_month: month })
  if (error) throw error
  return Number(data ?? 0)
}

// Dados brutos pro Guru Financeiro cruzar contas fixas ativas com o
// extrato importado recente (detectar conta parada / assinatura sem
// conta fixa cadastrada) — a comparação de texto roda em tips.ts.
export type FixedBillWatchBill = { id: number; name: string; amount: number }
export type FixedBillWatchTransaction = { description: string; amount: number; payment_date: string }
export type FixedBillWatchData = { bills: FixedBillWatchBill[]; transactions: FixedBillWatchTransaction[] }

export async function fetchFixedBillWatchData(months = 2): Promise<FixedBillWatchData> {
  const { data, error } = await supabase.rpc('get_fixed_bill_watch_data', { p_months: months })
  if (error) throw error
  return (data ?? { bills: [], transactions: [] }) as FixedBillWatchData
}

// ── Investimentos ─────────────────────────────────────────────────────
// Leituras e edições simples (nome/categoria/valor/nota) são diretas na
// tabela. Criar (2 inserts: investimento + aporte inicial) e excluir
// (apaga movimentações antes do investimento) são RPC, pra garantir que
// as duas escritas aconteçam juntas.
export async function fetchInvestments(includeArchived = false): Promise<Investment[]> {
  let query = supabase.from('investments').select('*').order('created_at', { ascending: true })
  if (!includeArchived) query = query.is('archived_at', null)
  const { data, error } = await query
  if (error) throw error
  return data ?? []
}

export async function fetchAllInvestmentMovements(): Promise<InvestmentMovement[]> {
  const { data, error } = await supabase
    .from('investment_movements')
    .select('*')
    .order('created_at', { ascending: false })
  if (error) throw error
  return data ?? []
}

export async function createInvestment(
  name: string,
  category: string,
  monthId: number,
  amount: number,
  note: string,
): Promise<number> {
  const { data, error } = await supabase.rpc('create_investment', {
    p_name: name,
    p_category: category,
    p_month_id: monthId,
    p_amount: amount,
    p_note: note || null,
  })
  if (error) throw error
  return data as number
}

export async function addInvestmentMovement(
  investmentId: number,
  monthId: number,
  movementType: MovementType,
  amount: number,
  note: string,
): Promise<void> {
  const { error } = await supabase.from('investment_movements').insert({
    investment_id: investmentId,
    month_id: monthId,
    movement_type: movementType,
    amount,
    note: note || null,
  })
  if (error) throw error
}

// assetClass omitido não mexe no valor já salvo (evita apagar a
// classificação em edições que só mudam nome/categoria); passe null
// explicitamente para "Não classificado".
export async function updateInvestment(
  id: number,
  name: string,
  category: string,
  assetClass?: string | null,
): Promise<void> {
  const payload: Record<string, unknown> = { name, category }
  if (assetClass !== undefined) payload.asset_class = assetClass
  const { error } = await supabase.from('investments').update(payload).eq('id', id)
  if (error) throw error
}

export async function updateInvestmentMovement(id: number, amount: number, note: string): Promise<void> {
  const { error } = await supabase
    .from('investment_movements')
    .update({ amount, note: note || null })
    .eq('id', id)
  if (error) throw error
}

export async function deleteInvestmentMovement(id: number): Promise<void> {
  const { error } = await supabase.from('investment_movements').delete().eq('id', id)
  if (error) throw error
}

export async function archiveInvestment(id: number): Promise<void> {
  const { error } = await supabase
    .from('investments')
    .update({ archived_at: new Date().toISOString() })
    .eq('id', id)
  if (error) throw error
}

export async function deleteInvestment(id: number): Promise<void> {
  const { error } = await supabase.rpc('delete_investment', { p_investment_id: id })
  if (error) throw error
}

// ── Perfil de Investidor ────────────────────────────────────────────
// Registra uma nova tentativa (nunca atualiza uma existente -- "perfil
// atual" é sempre a linha mais recente).
export async function saveInvestorProfileResult(
  score: number,
  profile: string,
  answers: Record<string, string>,
): Promise<InvestorProfileResult> {
  const { data, error } = await supabase
    .from('investor_profile_results')
    .insert({ score, profile, answers })
    .select()
    .single()
  if (error) throw error
  return data
}

// Mais recente primeiro -- o perfil atual é history[0] (ou undefined
// se a lista vier vazia).
export async function fetchInvestorProfileHistory(): Promise<InvestorProfileResult[]> {
  const { data, error } = await supabase
    .from('investor_profile_results')
    .select('*')
    .order('created_at', { ascending: false })
  if (error) throw error
  return data ?? []
}

// ── Metas de Alocação (editáveis pelo usuário) ──────────────────────
// Na primeira vez (sem nenhuma linha salva ainda), semeia com os
// valores-padrão de targetAllocationDefaults.ts e retorna já gravado
// -- depois disso é sempre o que o usuário tiver editado.
export async function fetchTargetAllocations(profile: string): Promise<TargetAllocation[]> {
  const { data, error } = await supabase
    .from('investor_target_allocations')
    .select('*')
    .eq('profile', profile)
  if (error) throw error
  if (data && data.length > 0) return data

  const defaults = DEFAULT_TARGET_ALLOCATIONS[profile] ?? {}
  const rows = Object.entries(defaults).map(([asset_class, v]) => ({
    profile,
    asset_class,
    target_pct: v.target_pct,
    tolerance_pct: v.tolerance_pct,
  }))
  if (rows.length === 0) return []
  const { data: inserted, error: insertError } = await supabase
    .from('investor_target_allocations')
    .insert(rows)
    .select()
  if (insertError) throw insertError
  return inserted ?? []
}

export async function saveTargetAllocation(
  profile: string,
  assetClass: string,
  targetPct: number,
  tolerancePct: number,
): Promise<void> {
  const { error } = await supabase.from('investor_target_allocations').upsert(
    { profile, asset_class: assetClass, target_pct: targetPct, tolerance_pct: tolerancePct },
    { onConflict: 'user_id,profile,asset_class' },
  )
  if (error) throw error
}

// Apaga as metas customizadas do usuário pro perfil e semeia de novo
// com os valores-padrão.
export async function resetTargetAllocations(profile: string): Promise<TargetAllocation[]> {
  const { error } = await supabase.from('investor_target_allocations').delete().eq('profile', profile)
  if (error) throw error
  return fetchTargetAllocations(profile)
}

// ── Carteiras Fictícias (simulação -- nunca escreve em transactions
// nem em investment_movements) ──────────────────────────────────────
export async function createMockPortfolioBulk(
  name: string,
  source: string,
  valueMode: string,
  items: MockPortfolioItemInput[],
): Promise<number> {
  const { data, error } = await supabase.rpc('create_mock_portfolio_bulk', {
    p_name: name,
    p_source: source,
    p_value_mode: valueMode,
    p_items: items,
  })
  if (error) throw error
  return data as number
}

export async function fetchMockPortfolios(): Promise<MockPortfolio[]> {
  const { data, error } = await supabase
    .from('mock_portfolios')
    .select('*')
    .order('created_at', { ascending: false })
  if (error) throw error
  return data ?? []
}

export async function fetchMockPortfolioItems(mockPortfolioId: number): Promise<MockPortfolioItem[]> {
  const { data, error } = await supabase
    .from('mock_portfolio_items')
    .select('*')
    .eq('mock_portfolio_id', mockPortfolioId)
  if (error) throw error
  return data ?? []
}

export async function renameMockPortfolio(id: number, name: string): Promise<void> {
  const { error } = await supabase.from('mock_portfolios').update({ name }).eq('id', id)
  if (error) throw error
}

// Cascade apaga os itens (on delete cascade na migração 048).
export async function deleteMockPortfolio(id: number): Promise<void> {
  const { error } = await supabase.from('mock_portfolios').delete().eq('id', id)
  if (error) throw error
}

export async function updateMockPortfolioItem(
  id: number,
  assetClass: string,
  label: string | null,
  value: number,
): Promise<void> {
  const { error } = await supabase
    .from('mock_portfolio_items')
    .update({ asset_class: assetClass, label, value })
    .eq('id', id)
  if (error) throw error
}

export async function deleteMockPortfolioItem(id: number): Promise<void> {
  const { error } = await supabase.from('mock_portfolio_items').delete().eq('id', id)
  if (error) throw error
}

// ── Metas de poupança ─────────────────────────────────────────────────
// Contribuir/sacar é RPC (soma atômica, nunca deixa saved_amount negativo).
export async function fetchGoals(): Promise<Goal[]> {
  const { data, error } = await supabase
    .from('goals')
    .select('*')
    .order('created_at', { ascending: true })
  if (error) throw error
  return data ?? []
}

export async function createGoal(name: string, targetAmount: number): Promise<void> {
  const { error } = await supabase.from('goals').insert({
    name,
    target_amount: targetAmount,
    saved_amount: 0,
  })
  if (error) throw error
}

export async function addGoalContribution(goalId: number, amount: number): Promise<number> {
  const { data, error } = await supabase.rpc('add_goal_contribution', {
    p_goal_id: goalId,
    p_amount: amount,
  })
  if (error) throw error
  return Number(data ?? 0)
}

export async function updateGoal(id: number, name: string, targetAmount: number | null): Promise<void> {
  const { error } = await supabase
    .from('goals')
    .update({ name, target_amount: targetAmount })
    .eq('id', id)
  if (error) throw error
}

export async function deleteGoal(id: number): Promise<void> {
  const { error } = await supabase.from('goals').delete().eq('id', id)
  if (error) throw error
}

// ── Metas recorrentes (cronograma mensal, mesmo mecanismo das dívidas,
// mas sem lançamento/saldo — só um checklist) ──────────────────────────
export async function fetchGoalInstallments(): Promise<GoalInstallment[]> {
  const { data, error } = await supabase
    .from('goal_installments')
    .select('*')
    .order('due_year')
    .order('due_month')
    .order('installment_number')
  if (error) throw error
  return data ?? []
}

export async function createRecurringGoal(
  name: string,
  targetAmount: number | null,
  monthlyAmount: number,
  installments: GoalInstallmentInput[],
): Promise<number> {
  const { data, error } = await supabase.rpc('create_recurring_goal', {
    p_name: name,
    p_target_amount: targetAmount,
    p_monthly_amount: monthlyAmount,
    p_installments: installments,
  })
  if (error) throw error
  return data as number
}

export async function createCustomGoal(
  name: string,
  targetAmount: number | null,
  installments: GoalInstallmentInput[],
): Promise<number> {
  const { data, error } = await supabase.rpc('create_custom_goal', {
    p_name: name,
    p_target_amount: targetAmount,
    p_installments: installments,
  })
  if (error) throw error
  return data as number
}

export async function addGoalInstallments(goalId: number, installments: GoalInstallmentInput[]): Promise<void> {
  const { error } = await supabase.rpc('add_goal_installments', {
    p_goal_id: goalId,
    p_installments: installments,
  })
  if (error) throw error
}

export async function contributeGoalInstallment(instId: number): Promise<void> {
  const { error } = await supabase.rpc('contribute_goal_installment', { p_inst_id: instId })
  if (error) throw error
}

export async function undoGoalInstallmentContribution(instId: number): Promise<void> {
  const { error } = await supabase.rpc('undo_goal_installment_contribution', { p_inst_id: instId })
  if (error) throw error
}

export async function updateGoalInstallmentAmount(instId: number, amount: number): Promise<void> {
  const { error } = await supabase.rpc('update_goal_installment_amount', {
    p_inst_id: instId,
    p_amount: amount,
  })
  if (error) throw error
}

export async function deleteGoalInstallment(instId: number): Promise<void> {
  const { error } = await supabase.rpc('delete_goal_installment', { p_inst_id: instId })
  if (error) throw error
}

// ── Importação de extrato/fatura ─────────────────────────────────────
export type ImportRow = {
  month_id: number
  type: string
  description: string
  amount: number
  category?: string | null
  payment_method?: string | null
  payment_date?: string | null
  payment_time?: string | null
  card_id?: number | null
  benefit_id?: number | null
  debit_card_id?: number | null
  import_raw?: string | null
  is_investment_movement?: boolean | null
}

export async function importTransactionsBulk(rows: ImportRow[]): Promise<number[]> {
  if (rows.length === 0) return []
  const { data, error } = await supabase.rpc('import_transactions_bulk', { p_rows: rows })
  if (error) throw error
  return (data ?? []) as number[]
}

export async function fetchImportRules(): Promise<ImportRule[]> {
  const { data, error } = await supabase
    .from('import_rules')
    .select('id, keywords, amount, category, group_name')
    .order('id', { ascending: false })
  if (error) throw error
  return (data ?? []).map((r) => ({ ...r, amount: r.amount == null ? null : Number(r.amount) }))
}

// Com id, atualiza a regra existente; sem id, cria.
export async function saveImportRule(rule: Omit<ImportRule, 'id'>, id?: number): Promise<void> {
  const table = supabase.from('import_rules')
  const { error } = await (id == null ? table.insert(rule) : table.update(rule).eq('id', id))
  if (error) throw error
}

export async function deleteImportRule(id: number): Promise<void> {
  const { error } = await supabase.from('import_rules').delete().eq('id', id)
  if (error) throw error
}

// Busca por palavras em todos os meses (migração 058). Pagina porque a API
// devolve no máximo 1000 linhas por chamada.
export async function searchTransactions(query: string): Promise<Transaction[]> {
  const PAGE = 1000
  const all: Transaction[] = []
  for (;;) {
    const { data, error } = await supabase.rpc('search_transactions', {
      p_query: query, p_limit: PAGE, p_offset: all.length,
    })
    if (error) throw error
    const page = (data ?? []) as Transaction[]
    all.push(...page)
    if (page.length < PAGE) return all
  }
}

// Importação que casou uma linha com um PREVISTO (ex.: parcela de cartão
// prevista): confirma o previsto com os dados reais da linha — mesmos
// campos que um lançamento importado teria — em vez de criar um novo.
// Réplica de database.py:absorb_expectation.
export async function absorbExpectation(transactionId: number, row: ImportRow): Promise<void> {
  const { error } = await supabase.from('transactions').update({
    month_id: row.month_id,
    description: row.description,
    amount: row.amount,
    category: row.category,
    payment_method: row.payment_method,
    payment_date: row.payment_date,
    payment_time: row.payment_time,
    card_id: row.card_id,
    import_raw: row.import_raw,
    is_investment_movement: row.is_investment_movement,
    is_expectation: false,
    imported: true,
  }).eq('id', transactionId)
  if (error) throw error
}
