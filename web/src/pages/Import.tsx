import { useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { detectAndParse } from '../lib/parsers/registry'
import type { NormalizedRow } from '../lib/parsers/types'
import {
  ensureMonth, importTransactionsBulk, fetchMonths, fetchTransactions, fetchImportCutoffDay, fetchCardsBasic,
  autoGeneratePlan, fetchCalendarEvents, markCalendarEventDone, absorbExpectation, fetchImportRules, type CalendarEvent,
} from '../lib/api'
import { matchPendingToLines } from '../lib/pendingMatch'
import { formatCurrency, formatDate, MONTHS_PT, billingMonth } from '../lib/format'
import { CATEGORIES, PAYMENT_METHODS } from '../lib/constants'
import { descriptionSimilarity } from '../lib/textSimilarity'
import { findRule } from '../lib/importRules'
import { ImportRules } from '../components/ImportRules'
import type { ImportRule, Transaction } from '../lib/types'

type Candidate = NormalizedRow & {
  include: boolean
  monthId: number | null
  monthName: string
  dupLabel: string
  category: string
  // Categoria sem nenhuma regra, e a última escolhida pelo app: se `category`
  // ainda é igual a autoCategory, o usuário não mexeu e uma regra nova pode
  // trocá-la.
  baseCategory: string
  autoCategory: string
  ruleLabel: string
  paymentMethod: string
  description: string
  // Descrição exatamente como o parser leu, antes de qualquer edição do
  // usuário na revisão — usada só pra checagem de duplicata em futuras
  // reimportações (ver findDuplicate), nunca mostrada/editada na UI.
  importRaw: string
  // Pendência do Calendário que esta saída parece estar pagando (só
  // sugestão — o usuário confirma em `settle`). Ver lib/pendingMatch.ts.
  pending: CalendarEvent | null
  settle: boolean
}

// Regras do usuário valem só pra saídas; aporte/resgate mantém Investimentos.
function applyRules(c: Candidate, rules: ImportRule[]): Candidate {
  if (c.direction !== 'saida' || c.isInvestmentLike) return c
  const rule = findRule(rules, c.importRaw, c.amount)
  const autoCategory = rule?.category ?? c.baseCategory
  return {
    ...c,
    autoCategory,
    ruleLabel: rule?.keywords ?? '',
    category: c.category === c.autoCategory ? autoCategory : c.category,
  }
}

const PENDING_SOURCE_LABEL: Record<string, string> = {
  fixed_bill: 'conta fixa',
  fixed_bill_projected: 'conta fixa',
  debt: 'dívida',
  goal: 'meta',
  card_invoice: 'fatura',
  card_installment: 'parcela de cartão',
  expectation: 'previsto',
}

function isoDate(d: Date): string {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

function shiftIso(iso: string, days: number): string {
  const d = new Date(+iso.slice(0, 4), +iso.slice(5, 7) - 1, +iso.slice(8, 10))
  d.setDate(d.getDate() + days)
  return isoDate(d)
}

// Pendências do Calendário na janela do extrato (com folga de 5 dias de
// cada lado, e até hoje — pendência vencida aparece em hoje). Falha aqui
// nunca bloqueia a importação: só não sugere nada.
async function suggestPending(cands: Candidate[]): Promise<void> {
  const dates = cands.map((c) => c.date).sort()
  if (dates.length === 0) return
  const today = isoDate(new Date())
  const end = shiftIso(dates[dates.length - 1], 5)
  let events: CalendarEvent[] = []
  try {
    events = await fetchCalendarEvents(shiftIso(dates[0], -5), end > today ? end : today)
  } catch {
    return
  }
  const matches = matchPendingToLines(
    events,
    cands.map((c) => ({
      description: c.description,
      amount: c.amount,
      date: c.date,
      isExpense: c.direction === 'saida' && !c.dupLabel,
      isCard: c.isCreditCardCharge,
    })),
  )
  matches.forEach((m, i) => {
    cands[i].pending = m
    cands[i].settle = m != null
  })
}

const DUPLICATE_DESC_RATIO_MIN = 0.6

// Mesmo valor + mesmo dia exato (sem tolerância) — gastos recorrentes no
// mesmo lugar e valor (ex: café todo dia no trabalho) não podem virar
// falso positivo só por caírem em dias diferentes. A descrição também
// precisa ser parecida (ratio >= 0.6): sem isso, dois Pix de mesmo valor/dia
// pra pessoas diferentes (ex: "Cp :123-Fulano" vs "Cp :456-Ciclano") eram
// marcados como duplicata só por coincidência de valor. Compara contra
// import_raw (a descrição como foi importada originalmente, nunca
// alterada) quando existe, em vez de description — senão renomear um
// lançamento já importado (uso normal do app) faz reimportar o mesmo
// extrato parar de ser reconhecido como duplicata.
function findDuplicate(row: NormalizedRow, existing: Transaction[]): string {
  for (const tx of existing) {
    // Previsto não é duplicata: se a linha casar com ele, a importação o
    // absorve (ver suggestPending/absorbExpectation).
    if (tx.is_expectation) continue
    if (Math.abs(tx.amount - row.amount) > 0.01) continue
    const txDateRaw = tx.payment_date || tx.created_at
    if (!txDateRaw) continue
    const txDate = txDateRaw.slice(0, 10)
    if (txDate !== row.date) continue
    const compareDesc = tx.import_raw || tx.description
    if (descriptionSimilarity(compareDesc, row.description) < DUPLICATE_DESC_RATIO_MIN) continue
    return `"${tx.description}" (${formatCurrency(tx.amount)} em ${formatDate(txDate)})`
  }
  return ''
}

export function Import() {
  const qc = useQueryClient()
  const [status, setStatus] = useState('')
  const [busy, setBusy] = useState(false)
  const [candidates, setCandidates] = useState<Candidate[]>([])
  const [fileName, setFileName] = useState('')
  const [importing, setImporting] = useState(false)
  const [doneCount, setDoneCount] = useState<number | null>(null)
  const [cardId, setCardId] = useState<number | null>(null)
  const cardsQ = useQuery({ queryKey: ['cardsBasic'], queryFn: fetchCardsBasic })
  const needsCard = candidates.some((c) => c.isCreditCardCharge)

  const patch = (i: number, changes: Partial<Candidate>) =>
    setCandidates((prev) => prev.map((p, pi) => (pi === i ? { ...p, ...changes } : p)))

  const loadCandidates = async (rows: NormalizedRow[]) => {
    const cutoffDay = await fetchImportCutoffDay()
    const months = await fetchMonths()
    // Falha nas regras não bloqueia a importação, só avisa.
    let rules: ImportRule[] = []
    try {
      rules = await qc.fetchQuery({ queryKey: ['importRules'], queryFn: fetchImportRules })
    } catch {
      setStatus('Não foi possível carregar suas regras de categoria. Confira as categorias antes de confirmar.')
    }
    const byName = new Map(months.map((m) => [m.name, m]))
    const needed = Array.from(
      new Set(
        rows.map((r) => {
          const { year, month } = billingMonth(
            Number(r.date.slice(0, 4)),
            Number(r.date.slice(5, 7)),
            Number(r.date.slice(8, 10)),
            cutoffDay,
          )
          return `${year}-${String(month).padStart(2, '0')}`
        }),
      ),
    )
    let createdAny = false
    for (const key of needed) {
      const [y, m] = key.split('-').map(Number)
      const name = `${MONTHS_PT[m - 1]} ${y}`
      if (!byName.has(name)) {
        const id = await ensureMonth(name, y, m)
        const newMonth = { id, name, year: y, month: m, opening_balance: null }
        // Usa os meses já vistos nesta mesma importação (não só o snapshot
        // inicial) -- um extrato que precisa criar vários meses seguidos
        // (raro, mas possível) encontra o mês anterior certo pra copiar.
        await autoGeneratePlan(Array.from(byName.values()), newMonth)
        byName.set(name, newMonth)
        createdAny = true
      }
    }
    if (createdAny) await qc.invalidateQueries({ queryKey: ['months'] })

    const txCache = new Map<number, Transaction[]>()
    const cands: Candidate[] = []
    for (const r of rows) {
      const { year: y, month: m } = billingMonth(
        Number(r.date.slice(0, 4)),
        Number(r.date.slice(5, 7)),
        Number(r.date.slice(8, 10)),
        cutoffDay,
      )
      const name = `${MONTHS_PT[m - 1]} ${y}`
      const month = byName.get(name)
      const monthId = month ? month.id : null
      let dupLabel = ''
      if (monthId != null) {
        if (!txCache.has(monthId)) txCache.set(monthId, await fetchTransactions(monthId))
        dupLabel = findDuplicate(r, txCache.get(monthId)!)
      }
      const category = r.direction === 'entrada' && !r.isInvestmentLike ? 'Receita' : r.suggestedCategory
      cands.push(applyRules({
        ...r,
        // Aporte/resgate também vem marcado por padrão — a importação só lê
        // entradas/saídas/saldo, nunca mexe na aba Investimentos por conta
        // própria, então não há risco de contar em dobro.
        include: !dupLabel,
        monthId,
        monthName: name,
        dupLabel,
        category,
        baseCategory: category,
        autoCategory: category,
        ruleLabel: '',
        paymentMethod: r.suggestedPaymentMethod,
        description: r.description,
        importRaw: r.description,
        pending: null,
        settle: false,
      }, rules))
    }
    // Mais recente primeiro.
    cands.sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0))
    await suggestPending(cands)
    setCandidates(cands)
    if (cands.some((c) => c.isCreditCardCharge) && cardId == null) {
      const cards = cardsQ.data ?? (await fetchCardsBasic())
      if (cards.length > 0) setCardId(cards[0].id)
    }
  }

  const onFile = async (file: File) => {
    setStatus('')
    setDoneCount(null)
    setFileName(file.name)
    setCandidates([])
    setCardId(null)
    setBusy(true)
    try {
      const buf = await file.arrayBuffer()
      const result = await detectAndParse(buf, file.name)
      if (!result.parser) {
        setStatus(
          result.sniffMatched
            ? 'Nenhum lançamento encontrado nesse arquivo.'
            : 'Formato não reconhecido. Verifique se é um extrato do Banco Inter '
              + '(.ofx, .csv ou .pdf) ou do Bradesco (.csv ou .pdf).',
        )
        return
      }
      await loadCandidates(result.rows)
    } catch (e) {
      setStatus('Erro ao ler o arquivo: ' + (e as Error).message)
    } finally {
      setBusy(false)
    }
  }

  const confirm = async () => {
    const selected = candidates.filter((c) => c.include && c.monthId != null)
    if (selected.length === 0) return
    if (needsCard && cardId == null) {
      setStatus('Escolha o cartão de crédito da fatura antes de confirmar.')
      return
    }
    setImporting(true)
    setStatus('')
    try {
      const toRow = (c: Candidate) => ({
        month_id: c.monthId!,
        type: c.direction === 'entrada' ? 'entrada_variavel' : 'saida_variavel',
        description: c.description.trim() || 'Lançamento importado',
        amount: c.amount,
        category: c.category || 'Outros',
        payment_method: c.isCreditCardCharge ? 'credito' : c.paymentMethod,
        payment_date: c.date,
        payment_time: c.time ?? null,
        card_id: c.isCreditCardCharge ? cardId : null,
        import_raw: c.importRaw,
        is_investment_movement: c.isInvestmentLike,
      })
      // Linha que casou com um PREVISTO (ex.: parcela de cartão) e o usuário
      // manteve marcada: confirma o previsto com os dados reais da linha, em
      // vez de criar um lançamento novo — senão contaria em dobro.
      const absorbs = (c: Candidate) => c.settle && c.pending?.ref_table === 'transactions'
      await importTransactionsBulk(selected.filter((c) => !absorbs(c)).map(toRow))
      let settleErrors = 0
      for (const c of selected) {
        if (!c.settle || !c.pending) continue
        try {
          if (absorbs(c)) {
            await absorbExpectation(c.pending.ref_id, toRow(c))
          } else {
            await markCalendarEventDone(c.pending.ref_table, c.pending.ref_id, c.pending.event_date)
          }
        } catch {
          settleErrors += 1
        }
      }
      if (settleErrors > 0) {
        setStatus(`${settleErrors} pendência(s) não puderam ser baixadas — marque "Feito" no Calendário.`)
      }
      setDoneCount(selected.length)
      setCandidates([])
      setFileName('')
      await Promise.all([
        qc.invalidateQueries({ queryKey: ['transactions'] }),
        qc.invalidateQueries({ queryKey: ['summary'] }),
        qc.invalidateQueries({ queryKey: ['cats'] }),
        qc.invalidateQueries({ queryKey: ['expensesByMethod'] }),
        qc.invalidateQueries({ queryKey: ['calendarEvents'] }),
        qc.invalidateQueries({ queryKey: ['livreParaGastar'] }),
        qc.invalidateQueries({ queryKey: ['fixedBillInstances'] }),
        qc.invalidateQueries({ queryKey: ['installments'] }),
        qc.invalidateQueries({ queryKey: ['goals'] }),
        qc.invalidateQueries({ queryKey: ['goalInstallments'] }),
        qc.invalidateQueries({ queryKey: ['cardsOverview'] }),
      ])
    } catch (e) {
      setStatus('Erro ao importar: ' + (e as Error).message)
    } finally {
      setImporting(false)
    }
  }

  const nSelected = candidates.filter((c) => c.include).length

  return (
    <div className="p-4 pb-8">
      <h1 className="mb-1 text-2xl font-bold">Importar extrato</h1>
      <p className="mb-4 text-xs" style={{ color: 'var(--muted)' }}>
        Banco Inter (.ofx, .csv, .pdf — ou fatura do cartão em .csv) ou Bradesco (.csv, .pdf) — extrato da conta corrente
      </p>

      <div className="mb-4 rounded-2xl border p-4" style={{ background: 'var(--card)', borderColor: 'var(--border)' }}>
        <label>
          <span
            className="mb-2 block cursor-pointer rounded-lg py-2.5 text-center text-sm font-bold text-white"
            style={{ background: 'var(--primary)' }}
          >
            📄 Escolher arquivo
          </span>
          <input
            type="file"
            // O iOS filtra o seletor de arquivos por tipo de sistema (UTI), não
            // pela extensão em si — ".ofx" não tem UTI reconhecido, então o
            // Safari no iPhone escondia/bloqueava esses arquivos (só .csv/.pdf
            // apareciam, que têm UTI padrão). Adicionar os MIME types cobre
            // esse caso; a validação de verdade é pelo conteúdo do arquivo
            // (detectParser), não por essa lista — só afeta o que aparece
            // pré-filtrado no seletor.
            accept=".ofx,.csv,.pdf,application/x-ofx,application/vnd.intu.qfx,text/csv,application/csv,application/pdf,application/octet-stream"
            className="hidden"
            onChange={(e) => {
              const f = e.target.files?.[0]
              if (f) onFile(f)
              e.target.value = ''
            }}
          />
        </label>
        {fileName && (
          <p className="text-xs" style={{ color: 'var(--muted)' }}>
            {fileName}
          </p>
        )}
        {busy && (
          <p className="mt-2 text-xs" style={{ color: 'var(--muted)' }}>
            Lendo arquivo…
          </p>
        )}
        {needsCard && (
          <div className="mt-3">
            <label className="mb-1 block text-xs font-bold" style={{ color: 'var(--text)' }}>
              Cartão de crédito da fatura
            </label>
            <select
              value={cardId ?? ''}
              onChange={(e) => setCardId(Number(e.target.value))}
              className="w-full rounded-lg border px-3 py-2 text-sm outline-none"
              style={{ background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--text)' }}
            >
              {(cardsQ.data ?? []).map((c) => (
                <option key={c.id} value={c.id}>{c.name}</option>
              ))}
            </select>
          </div>
        )}
        {status && (
          <p className="mt-2 text-sm" style={{ color: 'var(--red)' }}>
            {status}
          </p>
        )}
        {doneCount != null && (
          <p className="mt-2 text-sm font-semibold" style={{ color: 'var(--primary)' }}>
            ✓ {doneCount} lançamento(s) importado(s) com sucesso.
          </p>
        )}
      </div>

      <ImportRules onChange={(rules) => setCandidates((prev) => prev.map((c) => applyRules(c, rules)))} />

      {candidates.length > 0 && (
        <>
          <div className="mb-3 flex items-center justify-between">
            <span className="text-sm font-bold">
              {nSelected} de {candidates.length} selecionado(s)
            </span>
            <button
              onClick={confirm}
              disabled={nSelected === 0 || importing || (needsCard && cardId == null)}
              className="rounded-lg px-4 py-2 text-sm font-bold text-white disabled:opacity-60"
              style={{ background: 'var(--primary)' }}
            >
              {importing ? 'Importando…' : `Confirmar importação (${nSelected})`}
            </button>
          </div>

          <div className="flex flex-col gap-2">
            {candidates.map((c, i) => (
              <div
                key={i}
                className="rounded-xl border p-3"
                style={{ background: 'var(--card)', borderColor: 'var(--border)' }}
              >
                <div className="flex items-start gap-2">
                  <input
                    type="checkbox"
                    checked={c.include}
                    onChange={(e) => patch(i, { include: e.target.checked })}
                    className="mt-1 shrink-0"
                  />
                  <div className="min-w-0 flex-1">
                    <input
                      value={c.description}
                      onChange={(e) => patch(i, { description: e.target.value })}
                      className="w-full bg-transparent text-sm font-semibold outline-none"
                      style={{ color: 'var(--text)' }}
                    />
                    <p
                      className="mt-0.5 text-[11px]"
                      style={{ color: c.dupLabel || c.isInvestmentLike ? 'var(--accent)' : 'var(--muted)' }}
                    >
                      {formatDate(c.date)} · {c.monthName} · {c.direction === 'entrada' ? '+' : '−'}{' '}
                      {formatCurrency(c.amount)}
                      {c.dupLabel && ` · ⚠ possível duplicata: ${c.dupLabel}`}
                      {c.ruleLabel && c.category === c.autoCategory && ` · regra: ${c.ruleLabel}`}
                      {c.isInvestmentLike && ' · 💡 parece ser investimento (aporte/resgate)'}
                    </p>
                    {c.pending && (
                      <label
                        className="mt-1.5 flex items-start gap-1.5 rounded-lg px-2 py-1.5 text-[11px] font-semibold"
                        style={{ background: 'var(--card2)', color: c.include ? 'var(--primary)' : 'var(--muted)' }}
                      >
                        <input
                          type="checkbox"
                          checked={c.settle && c.include}
                          disabled={!c.include}
                          onChange={(e) => patch(i, { settle: e.target.checked })}
                          className="mt-0.5 shrink-0"
                        />
                        <span>
                          {c.pending.ref_table === 'transactions'
                            ? 'Confirmar o previsto (sem duplicar): '
                            : 'Baixar também: '}
                          {c.pending.label} ({PENDING_SOURCE_LABEL[c.pending.source] ?? 'pendência'},{' '}
                          {formatCurrency(Number(c.pending.amount))}
                          {c.pending.status === 'overdue' ? ', vencida' : `, vence ${formatDate(c.pending.event_date)}`})
                        </span>
                      </label>
                    )}
                  </div>
                </div>
                <div className="mt-2 flex gap-2 pl-6">
                  <select
                    value={c.category}
                    onChange={(e) => patch(i, { category: e.target.value })}
                    className="flex-1 rounded border px-2 py-1.5 text-xs outline-none"
                    style={{ background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--text)' }}
                  >
                    {[...new Set([...CATEGORIES, 'Investimentos', 'Receita'])].map((cat) => (
                      <option key={cat} value={cat}>
                        {cat}
                      </option>
                    ))}
                  </select>
                  {c.isCreditCardCharge ? (
                    <span
                      className="flex flex-1 items-center justify-center rounded border px-2 py-1.5 text-xs font-semibold"
                      style={{ background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--muted)' }}
                    >
                      💳 Crédito
                    </span>
                  ) : (
                    <select
                      value={c.paymentMethod}
                      onChange={(e) => patch(i, { paymentMethod: e.target.value })}
                      className="flex-1 rounded border px-2 py-1.5 text-xs outline-none"
                      style={{ background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--text)' }}
                    >
                      {Object.entries(PAYMENT_METHODS).map(([k, label]) => (
                        <option key={k} value={k}>
                          {label}
                        </option>
                      ))}
                    </select>
                  )}
                </div>
              </div>
            ))}
          </div>
        </>
      )}
    </div>
  )
}
