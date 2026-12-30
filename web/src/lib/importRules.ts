// Regras do usuário pra categorizar saídas na importação de extrato.
// Uma regra casa quando a descrição contém o texto dela e, se a regra tiver
// valor, o valor também é igual. Manter em sincronia com
// utils/import_rules.py (desktop).
import { stripAccents } from './parsers/common'
import type { ImportRule } from './types'

/** Grupo só de leitura com as palavras-chave do app (parsers/base.ts). */
export const DEFAULT_GROUP = 'Padrão'

function normalize(text: string): string {
  return stripAccents(text).toUpperCase().replace(/\s+/g, ' ').trim()
}

/** Trechos separados por "*": "*IFD*" → ["IFD"]; "PIX*FULANO" → ["PIX", "FULANO"]. */
export function rulePieces(keywords: string): string[] {
  return normalize(keywords)
    .split('*')
    .map((p) => p.trim())
    .filter(Boolean)
}

const cents = (value: number) => Math.round(value * 100)

function ruleMatches(rule: ImportRule, description: string, amount: number): boolean {
  if (rule.amount != null && cents(rule.amount) !== cents(amount)) return false
  const pieces = rulePieces(rule.keywords)
  if (pieces.length === 0) return false
  const text = normalize(description)
  let pos = 0
  for (const piece of pieces) {
    const found = text.indexOf(piece, pos)
    if (found < 0) return false
    pos = found + piece.length
  }
  return true
}

const textLength = (r: ImportRule) => rulePieces(r.keywords).reduce((n, p) => n + p.length, 0)

/** A regra mais específica vence: com valor antes de sem valor, depois o
 * texto mais longo, depois a mais recente. */
export function findRule(rules: ImportRule[], description: string, amount: number): ImportRule | null {
  const hits = rules.filter((r) => ruleMatches(r, description, amount))
  hits.sort(
    (a, b) =>
      Number(b.amount != null) - Number(a.amount != null) || textLength(b) - textLength(a) || b.id - a.id,
  )
  return hits[0] ?? null
}

/** Regra já cadastrada com as mesmas condições (salvar de novo atualiza a que existe). */
export function findSameRule(rules: ImportRule[], keywords: string, amount: number | null): ImportRule | null {
  const key = (k: string, a: number | null) => JSON.stringify([rulePieces(k), a == null ? null : cents(a)])
  const wanted = key(keywords, amount)
  return rules.find((r) => key(r.keywords, r.amount) === wanted) ?? null
}

/** [nome do grupo, regras] em ordem alfabética; as sem grupo (null) por último. */
export function groupRules(rules: ImportRule[]): [string | null, ImportRule[]][] {
  const groups = new Map<string | null, ImportRule[]>()
  for (const r of rules) groups.set(r.group_name, [...(groups.get(r.group_name) ?? []), r])
  return [...groups].sort(([a], [b]) => {
    if (a == null || b == null) return Number(a == null) - Number(b == null)
    const x = normalize(a)
    const y = normalize(b)
    return x < y ? -1 : x > y ? 1 : 0
  })
}

/** Nome digitado → grupo já existente (ignora acento/maiúscula) ou um novo; vazio → null. */
export function resolveGroup(rules: ImportRule[], raw: string): string | null {
  const wanted = normalize(raw)
  if (!wanted) return null
  return rules.find((r) => r.group_name && normalize(r.group_name) === wanted)?.group_name ?? raw.trim()
}

export function isDefaultGroup(raw: string): boolean {
  return normalize(raw) === normalize(DEFAULT_GROUP)
}

/** "" → null (sem valor). Aceita "110", "110,00", "110.00" e "1.110,00".
 * Devolve NaN se não for um valor positivo. */
export function parseRuleAmount(raw: string): number | null {
  let s = raw.replace('R$', '').trim()
  if (!s) return null
  if (s.includes(',')) s = s.replace(/\./g, '').replace(',', '.')
  else if (!/\.\d{1,2}$/.test(s)) s = s.replace(/\./g, '')
  if (!/^\d+(\.\d{1,2})?$/.test(s) || Number(s) <= 0) return NaN
  return Number(s)
}
