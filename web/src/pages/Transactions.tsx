import { useEffect, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { ArrowDownWideNarrow, ArrowUpWideNarrow, ChevronDown, CreditCard, Download, Search, X } from 'lucide-react'
import { useMonths } from '../lib/month'
import { useTxForm } from '../lib/txform'
import { fetchTransactions, searchTransactions, fetchOpenCardPurchases, fetchCardsBasic, fetchDebitCardsBasic, fetchBenefitsBasic } from '../lib/api'
import { Skeleton } from '../components/Skeleton'
import { formatCurrency, formatDate } from '../lib/format'
import { CATEGORIES, PAYMENT_METHODS } from '../lib/constants'
import type { Transaction, TxType, CardBasic, DebitCard, BenefitBasic } from '../lib/types'

const IS_INCOME: Record<TxType, boolean> = {
  entrada_fixa: true,
  entrada_variavel: true,
  saida_fixa: false,
  saida_variavel: false,
}

type Filter = 'todos' | 'entradas' | 'saidas'
type SortOrder = 'recentes' | 'antigos'
type DateFilterMode = 'todas' | 'periodo' | 'dia'

const MIN_SEARCH = 2

// Data real do pagamento — não a ordem de importação/criação no banco.
function txDate(t: Transaction): string {
  return (t.payment_date || t.created_at || '').slice(0, 10)
}

// Chave de ordenação: data+hora reais quando há payment_date (hora
// ausente conta como 00:00, empatando por data); cai pra created_at
// nos lançamentos antigos sem payment_date.
function txSortKey(t: Transaction): string {
  if (t.payment_date) return `${t.payment_date} ${t.payment_time || '00:00:00'}`
  return t.created_at || ''
}

// Parcela de compra no cartão mostra "🧾 descrição (N/M)" em vez da
// descrição crua.
function txDisplayDesc(t: Transaction): string {
  if (t.card_purchase_id && t.installment_number && t.installment_total) {
    return `🧾 ${t.description} (${t.installment_number}/${t.installment_total})`
  }
  return t.description
}

function origemTag(
  t: Transaction,
  cards: CardBasic[],
  debitCards: DebitCard[],
  benefits: BenefitBasic[],
): string | null {
  if (t.payment_method === 'credito' && t.card_id) {
    return cards.find((c) => c.id === t.card_id)?.name ?? 'Crédito'
  }
  if (t.payment_method === 'debito' && t.debit_card_id) {
    return debitCards.find((d) => d.id === t.debit_card_id)?.name ?? 'Débito'
  }
  if (t.payment_method === 'vr_va' && t.benefit_id) {
    return benefits.find((b) => b.id === t.benefit_id)?.name ?? 'VR/VA'
  }
  if (t.payment_method) return PAYMENT_METHODS[t.payment_method] ?? t.payment_method
  return null
}

// Compras no cartão de meses anteriores cuja fatura ainda não foi paga.
// Só leitura e fora dos totais: cada compra conta uma vez, no mês em que
// foi feita. Some quando a fatura é paga ou vence.
function OpenBillBlock({ monthId, cards }: { monthId: number; cards: CardBasic[] }) {
  const [open, setOpen] = useState(false)
  // Prefixo 'transactions' de propósito: as mutações que mexem em
  // lançamentos/faturas já invalidam essa chave.
  const { data, isError } = useQuery({
    queryKey: ['transactions', 'openCard', monthId],
    queryFn: () => fetchOpenCardPurchases(monthId),
  })

  if (isError) {
    return (
      <p className="mb-4 text-xs" style={{ color: 'var(--muted)' }}>
        Não foi possível carregar a fatura em aberto.
      </p>
    )
  }
  if (!data || data.length === 0) return null

  const total = data.reduce((sum, t) => sum + Number(t.amount), 0)
  return (
    <section
      className="mb-4 rounded-xl border"
      style={{ background: 'var(--card)', borderColor: 'var(--border)' }}
    >
      <button
        type="button"
        onClick={() => setOpen((o) => !o)}
        aria-expanded={open}
        className="flex w-full items-center gap-2.5 p-3 text-left"
      >
        <CreditCard size={18} strokeWidth={2} className="shrink-0" style={{ color: 'var(--muted)' }} />
        <span className="min-w-0 flex-1">
          <span className="block text-sm font-semibold">Fatura em aberto</span>
          <span className="block text-xs" style={{ color: 'var(--muted)' }}>
            {data.length} {data.length === 1 ? 'compra' : 'compras'} de meses anteriores
          </span>
        </span>
        <span className="shrink-0 text-sm font-bold">{formatCurrency(total)}</span>
        <ChevronDown
          size={16}
          strokeWidth={2}
          className={`shrink-0 transition-transform ${open ? 'rotate-180' : ''}`}
          style={{ color: 'var(--muted)' }}
        />
      </button>
      {open && (
        <div className="border-t px-3 pb-3" style={{ borderColor: 'var(--border)' }}>
          <p className="py-2 text-xs" style={{ color: 'var(--muted)' }}>
            Já contadas no mês da compra, não somam neste mês.
          </p>
          <ul className="flex flex-col gap-2">
            {data.map((t) => (
              <li key={t.id} className="flex items-start justify-between gap-3">
                <div className="min-w-0 flex-1">
                  <p className="break-words text-sm">{txDisplayDesc(t)}</p>
                  <p className="text-xs" style={{ color: 'var(--muted)' }}>
                    {cards.find((c) => c.id === t.card_id)?.name ?? 'Cartão'}
                    {t.payment_date && ` · ${formatDate(t.payment_date)}`}
                  </p>
                </div>
                <span className="shrink-0 text-sm font-semibold" style={{ color: 'var(--muted)' }}>
                  {formatCurrency(Number(t.amount))}
                </span>
              </li>
            ))}
          </ul>
        </div>
      )}
    </section>
  )
}

export function Transactions() {
  const { months, selectedId, selected } = useMonths()
  const { openEdit } = useTxForm()
  const [filter, setFilter] = useState<Filter>('todos')
  const [sortOrder, setSortOrder] = useState<SortOrder>('recentes')
  const [categoryFilter, setCategoryFilter] = useState<string>('')
  const [methodFilter, setMethodFilter] = useState<string>('')
  const [cardFilter, setCardFilter] = useState<string>('')
  const [dateFilterMode, setDateFilterMode] = useState<DateFilterMode>('todas')
  const [dateFrom, setDateFrom] = useState<string>('')
  const [dateTo, setDateTo] = useState<string>('')
  const [dateSingle, setDateSingle] = useState<string>('')
  const [exporting, setExporting] = useState(false)
  const [expandedIds, setExpandedIds] = useState<Set<number>>(new Set())

  // A busca vale pra todos os meses; os filtros abaixo continuam funcionando
  // sobre o resultado.
  const [searchText, setSearchText] = useState('')
  const [query, setQuery] = useState('')
  useEffect(() => {
    const t = setTimeout(() => setQuery(searchText.trim()), 300)
    return () => clearTimeout(t)
  }, [searchText])
  const searching = searchText.trim().length >= MIN_SEARCH

  const toggleExpanded = (id: number) =>
    setExpandedIds((prev) => {
      const next = new Set(prev)
      if (next.has(id)) next.delete(id)
      else next.add(id)
      return next
    })

  const { data, isLoading } = useQuery({
    queryKey: ['transactions', selectedId],
    queryFn: () => fetchTransactions(selectedId!),
    enabled: selectedId != null,
  })
  const cardsQ = useQuery({ queryKey: ['cardsBasic'], queryFn: fetchCardsBasic })
  const debitCardsQ = useQuery({ queryKey: ['debitCardsBasic'], queryFn: fetchDebitCardsBasic })
  const benefitsQ = useQuery({ queryKey: ['benefitsBasic'], queryFn: fetchBenefitsBasic })

  const searchQ = useQuery({
    queryKey: ['transactions', 'search', query],
    queryFn: () => searchTransactions(query),
    enabled: searching && query.length >= MIN_SEARCH,
  })
  const monthNames = new Map(months.map((m) => [m.id, m.name]))

  const monthTxs = data ?? []
  const all = searching ? (searchQ.data ?? []) : monthTxs
  // Entre digitar e a busca responder, ainda não há resultado pra este texto.
  const loadingList = searching ? searchQ.isPending || query !== searchText.trim() : isLoading
  const hasActiveFilters =
    filter !== 'todos' || categoryFilter !== '' || methodFilter !== '' || cardFilter !== '' || dateFilterMode !== 'todas'
  const txs = all
    .filter((t) => {
      if (filter === 'entradas') return IS_INCOME[t.type]
      if (filter === 'saidas') return !IS_INCOME[t.type]
      return true
    })
    .filter((t) => !categoryFilter || (t.category || 'Outros') === categoryFilter)
    .filter((t) => !methodFilter || t.payment_method === methodFilter)
    .filter((t) => !cardFilter || t.card_id === Number(cardFilter))
    .filter((t) => {
      if (dateFilterMode === 'dia') return !dateSingle || txDate(t) === dateSingle
      if (dateFilterMode === 'periodo') {
        if (dateFrom && txDate(t) < dateFrom) return false
        if (dateTo && txDate(t) > dateTo) return false
      }
      return true
    })
    .sort((a, b) => {
      const da = txSortKey(a)
      const db_ = txSortKey(b)
      return sortOrder === 'recentes' ? (da < db_ ? 1 : da > db_ ? -1 : 0) : da < db_ ? -1 : da > db_ ? 1 : 0
    })

  const real = txs.filter((t) => !t.is_expectation)
  const sumOf = (income: boolean) =>
    real.filter((t) => IS_INCOME[t.type] === income).reduce((s, t) => s + Number(t.amount), 0)

  const handleExport = async () => {
    if (exporting || monthTxs.length === 0) return
    setExporting(true)
    try {
      // Carregado sob demanda: exceljs é pesado (~1MB), só baixa quem exporta.
      const { exportMonthXlsx } = await import('../lib/exportXlsx')
      await exportMonthXlsx(selected?.name ?? 'lancamentos', monthTxs)
    } finally {
      setExporting(false)
    }
  }

  const chip = (f: Filter, label: string) => (
    <button
      key={f}
      onClick={() => setFilter(f)}
      className="rounded-full px-4 py-1.5 text-sm font-semibold"
      style={{
        background: filter === f ? 'var(--primary)' : 'var(--card2)',
        color: filter === f ? '#fff' : 'var(--muted)',
      }}
    >
      {label}
    </button>
  )

  return (
    <div className="p-4">
      <div className="mb-1 flex items-start justify-between gap-2">
        <h1 className="text-2xl font-bold">Lançamentos</h1>
        <button
          onClick={handleExport}
          disabled={exporting || monthTxs.length === 0}
          className="flex shrink-0 items-center gap-1.5 rounded-lg border px-3 py-2 text-xs font-semibold disabled:opacity-50"
          style={{ borderColor: 'var(--border-l)', color: 'var(--text)', background: 'var(--card)' }}
        >
          <Download size={14} strokeWidth={2} />
          {exporting ? 'Exportando…' : 'Exportar Excel'}
        </button>
      </div>
      <p className="mb-4 text-xs" style={{ color: 'var(--muted)' }}>
        {searching ? 'Todos os meses' : selected?.name}
      </p>

      <div
        className="mb-3 flex items-center gap-2 rounded-lg border px-3"
        style={{ background: 'var(--card2)', borderColor: 'var(--border-l)' }}
      >
        <Search size={16} strokeWidth={2} className="shrink-0" style={{ color: 'var(--muted)' }} />
        <input
          value={searchText}
          onChange={(e) => setSearchText(e.target.value)}
          placeholder="Buscar em todos os meses"
          aria-label="Buscar lançamentos em todos os meses"
          className="min-w-0 flex-1 bg-transparent py-2.5 text-base outline-none sm:text-sm"
          style={{ color: 'var(--text)' }}
        />
        {searchText && (
          <button
            type="button"
            onClick={() => setSearchText('')}
            aria-label="Limpar busca"
            className="shrink-0 p-1"
            style={{ color: 'var(--muted)' }}
          >
            <X size={16} strokeWidth={2} />
          </button>
        )}
      </div>

      <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
        <div className="flex gap-2">
          {chip('todos', 'Todos')}
          {chip('entradas', 'Entradas')}
          {chip('saidas', 'Saídas')}
        </div>
        <button
          onClick={() => setSortOrder((o) => (o === 'recentes' ? 'antigos' : 'recentes'))}
          className="flex shrink-0 items-center gap-1.5 rounded-full px-3 py-1.5 text-xs font-semibold"
          style={{ background: 'var(--card2)', color: 'var(--muted)' }}
        >
          {sortOrder === 'recentes' ? (
            <ArrowDownWideNarrow size={14} strokeWidth={2} />
          ) : (
            <ArrowUpWideNarrow size={14} strokeWidth={2} />
          )}
          {sortOrder === 'recentes' ? 'Mais recentes' : 'Mais antigos'}
        </button>
      </div>

      <div className="mb-4 flex flex-wrap items-center gap-2">
        <select
          value={categoryFilter}
          onChange={(e) => setCategoryFilter(e.target.value)}
          className="rounded-lg border px-2.5 py-1.5 text-xs font-semibold outline-none"
          style={{ background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--text)' }}
        >
          <option value="">Todas as categorias</option>
          {CATEGORIES.map((c) => (
            <option key={c} value={c}>{c}</option>
          ))}
        </select>
        <select
          value={methodFilter}
          onChange={(e) => {
            setMethodFilter(e.target.value)
            if (e.target.value !== 'credito') setCardFilter('')
          }}
          className="rounded-lg border px-2.5 py-1.5 text-xs font-semibold outline-none"
          style={{ background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--text)' }}
        >
          <option value="">Todas as formas de pagamento</option>
          {Object.entries(PAYMENT_METHODS).map(([k, label]) => (
            <option key={k} value={k}>{label}</option>
          ))}
        </select>
        {methodFilter === 'credito' && (
          <select
            value={cardFilter}
            onChange={(e) => setCardFilter(e.target.value)}
            className="rounded-lg border px-2.5 py-1.5 text-xs font-semibold outline-none"
            style={{ background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--text)' }}
          >
            <option value="">Todos os cartões</option>
            {(cardsQ.data ?? []).map((c) => (
              <option key={c.id} value={c.id}>{c.name}</option>
            ))}
          </select>
        )}
        <select
          value={dateFilterMode}
          onChange={(e) => setDateFilterMode(e.target.value as DateFilterMode)}
          className="rounded-lg border px-2.5 py-1.5 text-xs font-semibold outline-none"
          style={{ background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--text)' }}
        >
          <option value="todas">Todas as datas</option>
          <option value="periodo">Período</option>
          <option value="dia">Dia específico</option>
        </select>
        {dateFilterMode === 'periodo' && (
          <>
            <label className="flex items-center gap-1 text-xs" style={{ color: 'var(--muted)' }}>
              De
              <input
                type="date"
                value={dateFrom}
                onChange={(e) => setDateFrom(e.target.value)}
                className="rounded-lg border px-2 py-1.5 text-xs font-semibold outline-none"
                style={{ background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--text)' }}
              />
            </label>
            <label className="flex items-center gap-1 text-xs" style={{ color: 'var(--muted)' }}>
              Até
              <input
                type="date"
                value={dateTo}
                onChange={(e) => setDateTo(e.target.value)}
                className="rounded-lg border px-2 py-1.5 text-xs font-semibold outline-none"
                style={{ background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--text)' }}
              />
            </label>
          </>
        )}
        {dateFilterMode === 'dia' && (
          <input
            type="date"
            value={dateSingle}
            onChange={(e) => setDateSingle(e.target.value)}
            className="rounded-lg border px-2 py-1.5 text-xs font-semibold outline-none"
            style={{ background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--text)' }}
          />
        )}
        {hasActiveFilters && (
          <button
            onClick={() => {
              setFilter('todos')
              setCategoryFilter('')
              setMethodFilter('')
              setCardFilter('')
              setDateFilterMode('todas')
              setDateFrom('')
              setDateTo('')
              setDateSingle('')
            }}
            className="flex shrink-0 items-center gap-1 rounded-full px-2.5 py-1 text-[11px] font-semibold"
            style={{ color: 'var(--muted)' }}
          >
            <X size={12} strokeWidth={2.5} />
            Limpar filtros
          </button>
        )}
      </div>

      {searching && !loadingList && !searchQ.isError && txs.length > 0 && (
        <p className="mb-3 text-sm" style={{ color: 'var(--muted)' }}>
          {real.length} {real.length === 1 ? 'lançamento' : 'lançamentos'}
          {sumOf(false) > 0 && <> · saídas <strong style={{ color: 'var(--red)' }}>{formatCurrency(sumOf(false))}</strong></>}
          {sumOf(true) > 0 && <> · entradas <strong style={{ color: 'var(--primary)' }}>{formatCurrency(sumOf(true))}</strong></>}
          {txs.length > real.length && ` · mais ${txs.length - real.length} previsto(s), fora da soma`}
        </p>
      )}

      {!searching && selectedId != null && filter !== 'entradas' && (
        <OpenBillBlock key={selectedId} monthId={selectedId} cards={cardsQ.data ?? []} />
      )}

      {loadingList ? (
        <div className="flex flex-col gap-2">
          {Array.from({ length: 6 }).map((_, i) => (
            <Skeleton key={i} className="h-16 w-full rounded-xl" />
          ))}
        </div>
      ) : searching && searchQ.isError ? (
        <p className="py-8 text-center text-sm" style={{ color: 'var(--red)' }}>
          Não foi possível buscar os lançamentos.
        </p>
      ) : txs.length === 0 ? (
        <p className="py-8 text-center text-sm" style={{ color: 'var(--muted)' }}>
          {searching ? `Nenhum lançamento encontrado com "${searchText.trim()}".` : 'Nenhum lançamento neste filtro.'}
        </p>
      ) : (
        <ul className="flex flex-col gap-2">
          {txs.map((t) => {
            const income = IS_INCOME[t.type]
            const color = income ? 'var(--primary)' : 'var(--red)'
            const tag = origemTag(t, cardsQ.data ?? [], debitCardsQ.data ?? [], benefitsQ.data ?? [])
            return (
              <li
                key={t.id}
                onClick={() => openEdit(t)}
                className="flex cursor-pointer items-center justify-between rounded-xl border p-3 active:opacity-70"
                style={{ background: 'var(--card)', borderColor: 'var(--border)' }}
              >
                <div className="min-w-0 flex-1">
                  <p
                    onClick={(e) => {
                      e.stopPropagation()
                      toggleExpanded(t.id)
                    }}
                    className={`font-semibold ${expandedIds.has(t.id) ? 'whitespace-normal break-words' : 'truncate'}`}
                    style={{ color: t.is_expectation ? 'var(--muted)' : 'var(--text)' }}
                  >
                    {txDisplayDesc(t)}
                  </p>
                  <div className="mt-1 flex flex-wrap items-center gap-1.5">
                    <span className="text-xs" style={{ color: 'var(--muted)' }}>
                      {t.category || 'Outros'}
                    </span>
                    {searching && (
                      <span className="text-xs" style={{ color: 'var(--muted)' }}>
                        · {monthNames.get(t.month_id)}
                      </span>
                    )}
                    {t.is_expectation && (
                      <span
                        className="rounded px-1.5 py-0.5 text-[10px] font-bold"
                        style={{ background: 'var(--card2)', color: 'var(--accent)' }}
                      >
                        previsto
                      </span>
                    )}
                    {tag && (
                      <span
                        className="rounded px-1.5 py-0.5 text-[10px] font-bold"
                        style={{ background: 'var(--card2)', color: 'var(--muted)' }}
                      >
                        {tag}
                      </span>
                    )}
                    {t.payment_date && (
                      <span className="text-[10px]" style={{ color: 'var(--muted)' }}>
                        {formatDate(t.payment_date)}
                        {t.payment_time && ` ${t.payment_time.slice(0, 5)}`}
                      </span>
                    )}
                  </div>
                </div>
                <span className="ml-3 shrink-0 font-bold" style={{ color }}>
                  {income ? '' : '- '}
                  {formatCurrency(Math.abs(t.amount))}
                </span>
              </li>
            )
          })}
        </ul>
      )}
    </div>
  )
}
