export type Month = {
  id: number
  name: string
  year: number
  month: number
  opening_balance: number | null
}

export type DashboardCardEntry = {
  id: string
  enabled: boolean
}

export type TxType =
  | 'entrada_fixa'
  | 'entrada_variavel'
  | 'saida_fixa'
  | 'saida_variavel'

export type Transaction = {
  id: number
  month_id: number
  type: TxType
  description: string
  amount: number
  category: string | null
  card_id: number | null
  benefit_id: number | null
  debit_card_id: number | null
  payment_method: string | null
  payment_date: string | null
  payment_time: string | null
  is_expectation: boolean
  created_at: string
  card_purchase_id: number | null
  installment_number: number | null
  installment_total: number | null
  import_raw?: string | null
}

// Regra de categoria da importação (migração 058). amount null = vale pra qualquer valor.
export type ImportRule = {
  id: number
  keywords: string
  amount: number | null
  category: string
  group_name: string | null
}

export type MonthSummary = {
  entrada_fixa: number
  entrada_variavel: number
  saida_fixa: number
  saida_variavel: number
  total_entradas: number
  total_saidas: number
  total_investimentos: number
  saldo: number
  saldo_projetado: number
  saldo_acumulado: number
  n_expectations: number
  has_expectations: boolean
}

export type CategoryTotal = {
  category: string
  total: number
}

export type Card = {
  id: number
  name: string
  limit: number
  due_day: number
  closing_day: number
  color: string
}

export type CardBasic = {
  id: number
  name: string
  color: string
}

export type BenefitBasic = {
  id: number
  name: string
  benefit_type: string
  color: string
  balance: number
}

export type DebitCard = {
  id: number
  name: string
  color: string
}

export type Plan = {
  id: number
  month_id: number
  income: number
  status: 'ativo' | 'fechado'
  updated_at: string
}

export type PlanItem = {
  id: number
  plan_id: number
  category: string
  suggested_amount: number | null
  planned_amount: number
  is_eventual: boolean
  is_mandatory: boolean
}

export type PlanItemInput = {
  category: string
  planned_amount: number
  suggested_amount: number | null
  is_eventual: boolean
  is_mandatory: boolean
}

export type PlanIncomeItem = {
  id: number
  plan_id: number
  amount: number
  expected_day: number
  is_last_business_day: boolean
  created_at: string
}

export type PlanIncomeItemInput = {
  amount: number
  expected_day: number
  is_last_business_day?: boolean
}

export type BenefitOverview = {
  id: number
  name: string
  benefit_type: string
  balance: number
  renewal_day: number
  recharge_amount: number
  recharge_mode: string
  color: string
  days_until_renewal: number
}

export type RenewalSummary = {
  name: string
  benefit_type: string
  total: number
  count: number
  balance_after: number
}

export type CardOverview = {
  id: number
  name: string
  card_limit: number
  due_day: number
  closing_day: number
  color: string
  spent: number
  paid: number
  unpaid: number
  available: number | null
  days_until_closing: number
  days_until_due: number
  cycle_open: boolean
}

export type CardInvoice = {
  id: number
  cycle_start: string
  due_date: string
  total: number
  paid_at: string
  auto_settled: boolean
}

export type Debt = {
  id: number
  description: string
  creditor: string | null
  total_amount: number
  category: string | null
  notes: string | null
  interest_rate: number | null
  due_day: number | null
  created_at: string
}

export type DebtInstallment = {
  id: number
  debt_id: number
  installment_number: number
  amount: number
  due_year: number
  due_month: number
  paid_at: string | null
  expense_id: number | null
}

export type InstallmentStatus = 'paga' | 'atrasada' | 'pendente'

export type DebtInstallmentInput = {
  number: number
  amount: number
  year: number
  month: number
}

export type DebtFuture = {
  year: number
  month: number
  total: number
}

export type DebtOverview = {
  total_aberto: number
  n_atrasadas: number
  future: DebtFuture[]
}

export type FixedBill = {
  id: number
  name: string
  expected_amount: number
  due_day: number
  category: string
  payment_method: string | null
  active: boolean
  created_at: string
}

export type FixedBillInstance = {
  id: number
  bill_id: number
  due_year: number
  due_month: number
  amount: number
  paid_at: string | null
  expense_id: number | null
  created_at: string
}

export type InvestorProfileResult = {
  id: number
  score: number
  profile: string
  answers: Record<string, string>
  created_at: string
}

export type TargetAllocation = {
  id: number
  profile: string
  asset_class: string
  target_pct: number
  tolerance_pct: number
  updated_at: string
}

export type MockPortfolioSource = 'scratch' | 'copy_real' | 'copy_target' | 'import'
export type MockPortfolioValueMode = 'absolute' | 'percentage'

export type MockPortfolio = {
  id: number
  name: string
  source: MockPortfolioSource
  value_mode: MockPortfolioValueMode
  created_at: string
}

export type MockPortfolioItem = {
  id: number
  mock_portfolio_id: number
  asset_class: string
  label: string | null
  value: number
  created_at: string
}

export type MockPortfolioItemInput = {
  asset_class: string
  label: string | null
  value: number
}

export type Investment = {
  id: number
  name: string
  category: string
  asset_class: string | null
  archived_at: string | null
  created_at: string
}

export type MovementType = 'aporte_inicial' | 'aporte' | 'saque'

export type InvestmentMovement = {
  id: number
  investment_id: number
  month_id: number
  movement_type: MovementType
  amount: number
  note: string | null
  created_at: string
}

export type Goal = {
  id: number
  name: string
  target_amount: number | null
  saved_amount: number
  monthly_amount: number | null
  due_day: number | null
  schedule_type: string | null
  created_at: string
}

export type GoalInstallment = {
  id: number
  goal_id: number
  installment_number: number
  amount: number
  due_year: number
  due_month: number
  due_day: number | null
  contributed_at: string | null
}

export type GoalInstallmentInput = {
  number: number
  amount: number
  year: number
  month: number
  day?: number | null
}

export type CardPurchase = {
  id: number
  card_id: number
  description: string
  category: string
  total_amount: number
  installment_count: number
  created_at: string
}

export type CardPurchaseInstallmentInput = {
  amount: number
  year: number
  month: number
}

export type FutureCommitment = {
  year: number
  month: number
  card_total: number
  debt_total: number
  bills_total: number
  grand_total: number
}
