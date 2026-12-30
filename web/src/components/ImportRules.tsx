import { useState, type ReactNode } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { ChevronDown, Pencil, Trash2 } from 'lucide-react'
import { fetchImportRules, saveImportRule, deleteImportRule } from '../lib/api'
import {
  DEFAULT_GROUP, findSameRule, groupRules, isDefaultGroup, parseRuleAmount, resolveGroup, rulePieces,
} from '../lib/importRules'
import { defaultKeywords } from '../lib/parsers/base'
import { formatCurrency } from '../lib/format'
import { CATEGORIES } from '../lib/constants'
import type { ImportRule } from '../lib/types'

const fieldStyle = { background: 'var(--card2)', borderColor: 'var(--border-l)', color: 'var(--text)' }

const defaults = defaultKeywords()
const defaultsCount = defaults.reduce((n, [, terms]) => n + terms.length, 0)

function RuleGroup({ name, count, startOpen = true, children }: {
  name: string
  count: number
  startOpen?: boolean
  children: ReactNode
}) {
  const [open, setOpen] = useState(startOpen)
  return (
    <section className="mt-4">
      <button
        type="button"
        onClick={() => setOpen((o) => !o)}
        aria-expanded={open}
        className="flex w-full items-center gap-2 border-b py-2 text-left text-sm font-bold"
        style={{ borderColor: 'var(--border)' }}
      >
        <span className="min-w-0 flex-1 break-words">
          {name} <span style={{ color: 'var(--muted)' }}>({count})</span>
        </span>
        <ChevronDown
          size={14}
          strokeWidth={2}
          className={`shrink-0 transition-transform ${open ? 'rotate-180' : ''}`}
          style={{ color: 'var(--muted)' }}
        />
      </button>
      {open && children}
    </section>
  )
}

// onChange recebe a lista nova pra tela de revisão reaplicar as regras nas
// linhas já carregadas.
export function ImportRules({ onChange }: { onChange: (rules: ImportRule[]) => void }) {
  const qc = useQueryClient()
  const [open, setOpen] = useState(false)
  const [keywords, setKeywords] = useState('')
  const [amount, setAmount] = useState('')
  const [category, setCategory] = useState(CATEGORIES[0])
  const [group, setGroup] = useState('')
  const [editing, setEditing] = useState<ImportRule | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const rulesQ = useQuery({ queryKey: ['importRules'], queryFn: fetchImportRules })
  const rules = rulesQ.data ?? []
  const groups = groupRules(rules)

  const run = async (action: () => Promise<void>) => {
    setBusy(true)
    setError('')
    try {
      await action()
      const fresh = await fetchImportRules()
      qc.setQueryData(['importRules'], fresh)
      onChange(fresh)
    } catch (e) {
      setError('Erro ao salvar: ' + (e as Error).message)
    } finally {
      setBusy(false)
    }
  }

  // O grupo fica preenchido, pra cadastrar várias regras seguidas nele.
  const clearForm = () => {
    setEditing(null)
    setKeywords('')
    setAmount('')
  }

  const edit = (r: ImportRule) => {
    setEditing(r)
    setKeywords(r.keywords)
    setAmount(r.amount == null ? '' : r.amount.toFixed(2).replace('.', ','))
    setCategory(r.category)
    setGroup(r.group_name ?? '')
    setError('')
  }

  const save = () => {
    if (rulePieces(keywords).length === 0) return setError('Digite o texto que o lançamento precisa conter.')
    const value = parseRuleAmount(amount)
    if (Number.isNaN(value)) return setError('Valor inválido. Use, por exemplo, 100,00.')
    if (isDefaultGroup(group)) return setError('"Padrão" é o grupo do app. Escolha outro nome.')
    const same = findSameRule(rules, keywords, value)
    if (editing && same && same.id !== editing.id) return setError('Já existe outra regra com esse texto e valor.')
    // Repetir uma regra sem informar o grupo não a tira do grupo dela.
    const groupName = resolveGroup(rules, group) ?? (editing ? null : same?.group_name ?? null)
    run(async () => {
      await saveImportRule(
        { keywords: keywords.trim(), amount: value, category, group_name: groupName },
        (editing ?? same)?.id,
      )
      clearForm()
    })
  }

  return (
    <div className="mb-4 rounded-2xl border" style={{ background: 'var(--card)', borderColor: 'var(--border)' }}>
      <button
        type="button"
        onClick={() => setOpen((o) => !o)}
        aria-expanded={open}
        className="flex w-full items-center gap-2 p-4 text-left"
      >
        <span className="min-w-0 flex-1">
          <span className="block text-sm font-bold">Regras de categoria{rules.length > 0 && ` (${rules.length})`}</span>
          <span className="block text-xs" style={{ color: 'var(--muted)' }}>
            Escolha a categoria de um gasto pelo nome e, se quiser, pelo valor
          </span>
        </span>
        <ChevronDown
          size={16}
          strokeWidth={2}
          className={`shrink-0 transition-transform ${open ? 'rotate-180' : ''}`}
          style={{ color: 'var(--muted)' }}
        />
      </button>

      {open && (
        <div className="border-t p-4" style={{ borderColor: 'var(--border)' }}>
          <form
            onSubmit={(e) => {
              e.preventDefault()
              if (!busy) save()
            }}
            className="grid gap-2 sm:grid-cols-2 sm:items-end"
          >
            <label className="text-xs font-semibold" style={{ color: 'var(--muted)' }}>
              Se o nome contém
              <input
                value={keywords}
                onChange={(e) => setKeywords(e.target.value)}
                placeholder="FULANO"
                className="mt-1 w-full rounded-lg border px-3 py-2 text-base outline-none sm:text-sm"
                style={fieldStyle}
              />
            </label>
            <label className="text-xs font-semibold" style={{ color: 'var(--muted)' }}>
              E o valor é (opcional)
              <input
                value={amount}
                onChange={(e) => setAmount(e.target.value)}
                inputMode="decimal"
                placeholder="100,00"
                className="mt-1 w-full rounded-lg border px-3 py-2 text-base outline-none sm:text-sm"
                style={fieldStyle}
              />
            </label>
            <label className="text-xs font-semibold" style={{ color: 'var(--muted)' }}>
              Usar a categoria
              <select
                value={category}
                onChange={(e) => setCategory(e.target.value)}
                className="mt-1 w-full rounded-lg border px-3 py-2 text-base outline-none sm:text-sm"
                style={fieldStyle}
              >
                {CATEGORIES.map((c) => (
                  <option key={c} value={c}>{c}</option>
                ))}
              </select>
            </label>
            <label className="text-xs font-semibold" style={{ color: 'var(--muted)' }}>
              Grupo (opcional)
              <input
                value={group}
                onChange={(e) => setGroup(e.target.value)}
                list="import-rule-groups"
                placeholder="Escolha ou digite um novo"
                className="mt-1 w-full rounded-lg border px-3 py-2 text-base outline-none sm:text-sm"
                style={fieldStyle}
              />
              <datalist id="import-rule-groups">
                {groups.map(([name]) => name && <option key={name} value={name} />)}
              </datalist>
            </label>
            <div className="flex gap-2 sm:col-span-2 sm:justify-end">
              {editing && (
                <button
                  type="button"
                  onClick={() => {
                    clearForm()
                    setError('')
                  }}
                  className="flex-1 rounded-lg border px-4 py-2 text-sm font-bold sm:flex-none"
                  style={{ borderColor: 'var(--border-l)', color: 'var(--muted)' }}
                >
                  Cancelar
                </button>
              )}
              <button
                type="submit"
                disabled={busy || !rulesQ.isSuccess}
                className="flex-1 rounded-lg px-4 py-2 text-sm font-bold text-white disabled:opacity-60 sm:flex-none"
                style={{ background: 'var(--primary)' }}
              >
                {editing ? 'Salvar' : 'Adicionar'}
              </button>
            </div>
          </form>
          {error && (
            <p className="mt-2 text-xs font-semibold" style={{ color: 'var(--red)' }}>{error}</p>
          )}
          {rulesQ.isError && (
            <p className="mt-3 text-xs" style={{ color: 'var(--red)' }}>Não foi possível carregar as regras.</p>
          )}
          {groups.map(([name, items]) => (
            <RuleGroup key={name ?? ''} name={name ?? 'Sem grupo'} count={items.length}>
              <ul className="mt-1 flex flex-col">
                {items.map((r) => (
                  <li key={r.id} className="flex items-center text-sm">
                    <span className="min-w-0 flex-1 break-words">
                      <strong>{r.keywords}</strong>
                      {r.amount != null && ` e valor ${formatCurrency(r.amount)}`}
                      <span style={{ color: 'var(--muted)' }}> → {r.category}</span>
                    </span>
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() => edit(r)}
                      aria-label={`Editar regra ${r.keywords}`}
                      className="shrink-0 p-2 disabled:opacity-50"
                      style={{ color: 'var(--muted)' }}
                    >
                      <Pencil size={16} strokeWidth={2} />
                    </button>
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() =>
                        run(async () => {
                          await deleteImportRule(r.id)
                          if (editing?.id === r.id) clearForm()
                        })
                      }
                      aria-label={`Excluir regra ${r.keywords}`}
                      className="shrink-0 p-2 disabled:opacity-50"
                      style={{ color: 'var(--muted)' }}
                    >
                      <Trash2 size={16} strokeWidth={2} />
                    </button>
                  </li>
                ))}
              </ul>
            </RuleGroup>
          ))}
          <RuleGroup name={DEFAULT_GROUP} count={defaultsCount} startOpen={false}>
            <p className="mt-2 text-xs" style={{ color: 'var(--muted)' }}>
              Já vêm com o app, para todas as contas. Para mudar um termo, crie uma regra sua com ele: ela tem
              prioridade.
            </p>
            {defaults.map(([name, terms]) => (
              <p key={name} className="mt-2 break-words text-xs">
                <strong>{name}:</strong> {terms.join(', ')}
              </p>
            ))}
          </RuleGroup>
          <p className="mt-3 text-xs" style={{ color: 'var(--muted)' }}>
            Valem só para saídas, nas próximas importações. Se duas regras servirem, vence a que tem valor; depois, a de
            texto mais longo.
          </p>
        </div>
      )}
    </div>
  )
}
