"""
Módulo de dados — todas as operações via Supabase (PostgreSQL na nuvem).
Cada usuário vê apenas os próprios dados via Row Level Security (RLS).
"""

from typing import Optional, List, Dict
from datetime import date, time
from config import get_client
from utils.target_allocation_defaults import DEFAULT_TARGET_ALLOCATIONS

# Cache em memória: evita re-buscar transações do mesmo mês a cada ação
_tx_cache: Dict[int, List[dict]] = {}

# Cache da lista de meses — evita re-buscar a mesma lista várias vezes
# dentro de um único refresh do Dashboard (get_saldo_acumulado chama
# get_months() internamente pra cada mês que resume, e é chamado várias
# vezes por refresh).
_months_cache: Optional[List[dict]] = None

# Compras no cartão de meses anteriores ainda não faturadas, por mês de
# referência (bloco "Fatura em aberto"). Qualquer escrita em transactions
# pode mudar a lista de vários meses, então é sempre descartado inteiro.
_open_card_cache: Dict[int, List[dict]] = {}


def _invalidate_open_card() -> None:
    # Troca o dict em vez de esvaziar: uma busca em andamento em outra
    # thread grava no dict antigo e não ressuscita dado velho.
    global _open_card_cache
    _open_card_cache = {}


def _invalidate_all_tx() -> None:
    _tx_cache.clear()
    _invalidate_open_card()


def _invalidate(month_id: int) -> None:
    _tx_cache.pop(month_id, None)
    _invalidate_open_card()
    _inv_net_cache.pop(month_id, None)
    _bill_cache.pop(month_id, None)


def _invalidate_months() -> None:
    global _months_cache
    _months_cache = None


def is_cached(month_id: int) -> bool:
    return month_id in _tx_cache


def init_db() -> None:
    get_client()


# ---------------------------------------------------------------------------
# Operações de Meses
# ---------------------------------------------------------------------------

def get_months() -> List[dict]:
    """Retorna os meses do usuário logado, do mais recente ao mais antigo."""
    global _months_cache
    if _months_cache is None:
        resp = get_client().table("months") \
            .select("*") \
            .order("year", desc=True) \
            .order("month", desc=True) \
            .execute()
        _months_cache = resp.data or []
    return list(_months_cache)


def create_month(name: str, year: int, month: int) -> Optional[dict]:
    """Cria um novo mês para o usuário logado (ignora se já existir)."""
    client  = get_client()
    user_id = client.auth.get_user().user.id

    existing = client.table("months").select("*").eq("name", name).execute()
    if existing.data:
        return existing.data[0]

    resp = client.table("months").insert({
        "name": name, "year": year, "month": month, "user_id": user_id,
    }).execute()
    _invalidate_months()
    return resp.data[0] if resp.data else None


def get_month_by_name(name: str) -> Optional[dict]:
    resp = get_client().table("months").select("*").eq("name", name).execute()
    return resp.data[0] if resp.data else None


def rename_month(month_id: int, new_name: str, new_year: int, new_month: int) -> None:
    client  = get_client()
    user_id = client.auth.get_user().user.id
    existing = client.table("months").select("id").eq("name", new_name).eq("user_id", user_id).execute()
    if existing.data and existing.data[0]["id"] != month_id:
        raise ValueError(f'"{new_name}" já existe.')
    client.table("months").update({
        "name": new_name, "year": new_year, "month": new_month,
    }).eq("id", month_id).execute()
    _invalidate_months()


def delete_month(month_id: int) -> None:
    get_client().table("months").delete().eq("id", month_id).execute()
    _invalidate_months()


# ---------------------------------------------------------------------------
# Operações de Transações
# ---------------------------------------------------------------------------

def get_transactions(month_id: int, tx_type: Optional[str] = None) -> List[dict]:
    if month_id not in _tx_cache:
        resp = get_client().table("transactions") \
            .select("*") \
            .eq("month_id", month_id) \
            .order("id", desc=True) \
            .execute()
        _tx_cache[month_id] = resp.data or []
    txs = _tx_cache[month_id]
    if tx_type:
        return [t for t in txs if t["type"] == tx_type]
    return list(txs)


def add_transaction(
    month_id: int,
    tx_type: str,
    description: str,
    amount: float,
    category: str = "Outros",
    card_id: Optional[int] = None,
    is_expectation: bool = False,
    benefit_id: Optional[int] = None,
    debit_card_id: Optional[int] = None,
    payment_method: Optional[str] = None,
    payment_date: Optional[date] = None,
    imported: bool = False,
    payment_time: Optional[time] = None,
    import_raw: Optional[str] = None,
    is_investment_movement: bool = False,
) -> None:
    client  = get_client()
    user_id = client.auth.get_user().user.id
    row = {
        "month_id":       month_id,
        "user_id":        user_id,
        "type":           tx_type,
        "description":    description,
        "amount":         amount,
        "category":       category,
        "is_expectation": is_expectation,
        "imported":       imported,
        "is_investment_movement": is_investment_movement,
    }
    if import_raw is not None:
        row["import_raw"] = import_raw
    if card_id is not None:
        row["card_id"] = card_id
    if benefit_id is not None:
        row["benefit_id"] = benefit_id
    if debit_card_id is not None:
        row["debit_card_id"] = debit_card_id
    if payment_method is not None:
        row["payment_method"] = payment_method
    if payment_date is not None:
        row["payment_date"] = payment_date.isoformat()
    if payment_time is not None:
        row["payment_time"] = payment_time.isoformat()
    client.table("transactions").insert(row).execute()
    # Gasto pago com benefício debita o saldo na hora (previsões não debitam)
    if benefit_id is not None and not is_expectation:
        _adjust_benefit_balance(benefit_id, -float(amount))
    _invalidate(month_id)


def _find_tx(month_id: int, transaction_id: int) -> Optional[dict]:
    return next((t for t in get_transactions(month_id)
                 if t["id"] == transaction_id), None)


def update_transaction(
    transaction_id: int,
    month_id: int,
    description: str,
    amount: float,
    category: str,
    card_id: Optional[int] = None,
    is_expectation: Optional[bool] = None,
    benefit_id: Optional[int] = None,
    debit_card_id: Optional[int] = None,
    payment_method: Optional[str] = None,
    payment_date: Optional[date] = None,
    payment_time: Optional[time] = None,
    tx_type: Optional[str] = None,
) -> None:
    # Estorna o efeito antigo no saldo do benefício antes de aplicar o novo
    old = _find_tx(month_id, transaction_id)
    if old and old.get("benefit_id") and not old.get("is_expectation"):
        _adjust_benefit_balance(old["benefit_id"], float(old["amount"] or 0))

    update = {
        "description":    description,
        "amount":         amount,
        "category":       category,
        "card_id":        card_id,
        "benefit_id":     benefit_id,
        "debit_card_id":  debit_card_id,
        "payment_method": payment_method,
        "payment_date":   payment_date.isoformat() if payment_date else None,
        "payment_time":   payment_time.isoformat() if payment_time else None,
    }
    if is_expectation is not None:
        update["is_expectation"] = is_expectation
    if tx_type is not None:
        update["type"] = tx_type
    get_client().table("transactions").update(update).eq("id", transaction_id).execute()

    debit_now = benefit_id is not None and not (
        is_expectation if is_expectation is not None
        else bool(old and old.get("is_expectation")))
    if debit_now:
        _adjust_benefit_balance(benefit_id, -float(amount))
    _invalidate(month_id)


def absorb_expectation(transaction_id: int, row: dict) -> None:
    """Importação que casou uma linha com um PREVISTO (ex.: parcela de
    cartão prevista): confirma o previsto com os dados reais da linha —
    mesmos campos que um lançamento importado teria — em vez de criar um
    novo. Réplica de api.ts:absorbExpectation."""
    pd = row.get("payment_date")
    pt = row.get("payment_time")
    get_client().table("transactions").update({
        "month_id":       row["month_id"],
        "description":    row["description"],
        "amount":         row["amount"],
        "category":       row.get("category") or "Outros",
        "payment_method": row.get("payment_method"),
        "payment_date":   pd.isoformat() if pd else None,
        "payment_time":   pt.isoformat() if pt else None,
        "card_id":        row.get("card_id"),
        "import_raw":     row.get("import_raw"),
        "is_investment_movement": bool(row.get("is_investment_movement")),
        "is_expectation": False,
        "imported":       True,
    }).eq("id", transaction_id).execute()
    _invalidate_all_tx()


def import_transactions_bulk(rows: List[dict]) -> None:
    """Confirma uma importação de extrato/fatura: chama add_transaction pra
    cada linha já revisada pelo usuário. Cada dict precisa ter month_id,
    type, description, amount e pode ter category/payment_method/
    payment_date/card_id/benefit_id/debit_card_id. is_expectation é sempre
    False (lançamento importado já é real, nunca previsto)."""
    for r in rows:
        add_transaction(
            month_id=r["month_id"],
            tx_type=r["type"],
            description=r["description"],
            amount=r["amount"],
            category=r.get("category") or "Outros",
            card_id=r.get("card_id"),
            is_expectation=False,
            benefit_id=r.get("benefit_id"),
            debit_card_id=r.get("debit_card_id"),
            payment_method=r.get("payment_method"),
            payment_date=r.get("payment_date"),
            payment_time=r.get("payment_time"),
            imported=True,
            import_raw=r.get("import_raw"),
            is_investment_movement=bool(r.get("is_investment_movement")),
        )


def delete_transaction(transaction_id: int, month_id: int) -> None:
    old = _find_tx(month_id, transaction_id)
    if old and old.get("benefit_id") and not old.get("is_expectation"):
        _adjust_benefit_balance(old["benefit_id"], float(old["amount"] or 0))
    get_client().table("transactions").delete().eq("id", transaction_id).execute()
    _invalidate(month_id)


def confirm_expectation(transaction_id: int, month_id: int,
                        description: str, amount: float) -> None:
    """Confirma uma transação prevista: atualiza valor/descrição e marca como real."""
    old = _find_tx(month_id, transaction_id)
    get_client().table("transactions").update({
        "is_expectation": False,
        "description":    description,
        "amount":         amount,
    }).eq("id", transaction_id).execute()
    # Previsão com benefício só debita o saldo ao ser confirmada
    if old and old.get("benefit_id"):
        _adjust_benefit_balance(old["benefit_id"], -float(amount))
    _invalidate(month_id)


def get_total_investments() -> float:
    """Soma líquida de todas as movimentações de investimento do usuário (aportes − saques)."""
    client  = get_client()
    user_id = client.auth.get_user().user.id
    resp = client.table("investment_movements") \
        .select("movement_type,amount") \
        .eq("user_id", user_id) \
        .execute()
    total = 0.0
    for r in (resp.data or []):
        amt = float(r["amount"] or 0)
        if r["movement_type"] == "saque":
            total -= amt
        else:
            total += amt
    return total


def get_month_summary(month_id: int) -> Dict[str, float]:
    rows = get_transactions(month_id)

    # "Exibição" (cards Entradas/Saídas, e tudo derivado deles pra análise —
    # ex. Guru Financeiro): pula aporte/resgate de investimento
    # (is_investment_movement) — é dinheiro que só mudou de lugar, não
    # renda nem gasto de verdade.
    display: Dict[str, float] = {
        "entrada_fixa": 0.0, "entrada_variavel": 0.0,
        "saida_fixa":   0.0, "saida_variavel":   0.0,
    }
    # "Completo" (Saldo): inclui tudo, sem exclusão de investimento — o
    # dinheiro que entra/sai da conta corrente num resgate/aporte é real e
    # precisa bater com o saldo do banco (pedido explícito do usuário).
    full: Dict[str, float] = {
        "entrada_fixa": 0.0, "entrada_variavel": 0.0,
        "saida_fixa":   0.0, "saida_variavel":   0.0,
    }
    proj_extra: Dict[str, float] = {
        "entrada_fixa": 0.0, "entrada_variavel": 0.0,
        "saida_fixa":   0.0, "saida_variavel":   0.0,
    }
    n_expectations = 0
    for row in rows:
        t   = row["type"]
        amt = float(row["amount"] or 0)
        if t not in full:
            continue
        # Compras no cartão nunca afetam o saldo/saídas/entradas, pagas ou
        # não — o dinheiro saindo de verdade só é contado quando o extrato
        # da CONTA CORRENTE (não a fatura do cartão) trouxer a transação
        # real do pagamento. A fatura do cartão é só controle/
        # acompanhamento (aba Cartões + histórico de faturas).
        if row.get("card_id") and t == "saida_variavel":
            continue
        # Gastos com VR/VA saem do saldo carimbado, não do caixa do mês
        if row.get("benefit_id") and t in ("saida_fixa", "saida_variavel"):
            continue
        if row.get("is_expectation"):
            proj_extra[t] += amt
            n_expectations += 1
            continue

        full[t] += amt
        if row.get("is_investment_movement"):
            continue
        display[t] += amt

    total_entradas       = display["entrada_fixa"] + display["entrada_variavel"]
    total_saidas         = display["saida_fixa"]   + display["saida_variavel"]
    full_entradas         = full["entrada_fixa"] + full["entrada_variavel"]
    full_saidas           = full["saida_fixa"]   + full["saida_variavel"]
    total_investimentos  = get_month_investment_net(month_id)
    saldo = full_entradas - full_saidas

    proj_entradas   = full_entradas + proj_extra["entrada_fixa"] + proj_extra["entrada_variavel"]
    proj_saidas     = full_saidas   + proj_extra["saida_fixa"]   + proj_extra["saida_variavel"]
    saldo_projetado = proj_entradas - proj_saidas

    return {
        **display,
        "total_entradas":      total_entradas,
        "total_saidas":        total_saidas,
        "total_investimentos": total_investimentos,
        "saldo":               saldo,
        "saldo_projetado":     saldo_projetado,
        "saldo_acumulado":     get_saldo_acumulado(month_id),
        "n_expectations":      float(n_expectations),
        "has_expectations":    n_expectations > 0,
    }


def _month_real_flow(month_id: int) -> tuple:
    """(entradas, saídas) reais de um mês — mesma regra de get_month_summary
    (ignora previstos, compras no cartão, gastos em VR/VA), usado pelo
    cálculo do saldo acumulado."""
    rows = get_transactions(month_id)
    entradas = saidas = 0.0
    for row in rows:
        t = row["type"]
        if t not in ("entrada_fixa", "entrada_variavel", "saida_fixa", "saida_variavel"):
            continue
        if row.get("card_id") and t == "saida_variavel":
            continue
        if row.get("benefit_id") and t in ("saida_fixa", "saida_variavel"):
            continue
        if row.get("is_expectation"):
            continue
        amt = float(row["amount"] or 0)
        if t.startswith("entrada"):
            entradas += amt
        else:
            saidas += amt
    return entradas, saidas


def get_saldo_acumulado(month_id: int) -> float:
    """Saldo real acumulado até (e incluindo) este mês: parte da âncora
    (opening_balance) mais recente em ou antes deste mês — ou do mês mais
    antigo do usuário, com R$0, se nenhuma âncora existir — e soma o fluxo
    real de cada mês em ordem cronológica até o mês alvo."""
    months = get_months()
    target = next((m for m in months if m["id"] == month_id), None)
    if target is None:
        return 0.0

    chronological = sorted(months, key=lambda m: (m["year"], m["month"]))
    target_key = (target["year"], target["month"])

    anchor = None
    for m in chronological:
        if m.get("opening_balance") is None:
            continue
        if (m["year"], m["month"]) <= target_key:
            anchor = m  # o loop está em ordem crescente, então o último achado é o mais recente <= alvo

    if anchor is not None:
        start_balance = float(anchor["opening_balance"])
        start_key = (anchor["year"], anchor["month"])
    elif chronological:
        start_balance = 0.0
        start_key = (chronological[0]["year"], chronological[0]["month"])
    else:
        return 0.0

    total = start_balance
    for m in chronological:
        key = (m["year"], m["month"])
        if start_key <= key <= target_key:
            entradas, saidas = _month_real_flow(m["id"])
            total += entradas - saidas
    return total


def set_month_opening_balance(month_id: int, value) -> None:
    """value=None limpa a âncora desse mês (volta a herdar do mês anterior)."""
    get_client().table("months").update({"opening_balance": value}).eq("id", month_id).execute()
    _invalidate_months()


def get_daily_spending(days: int = 7) -> list:
    """Gasto real por dia nos últimos `days` dias (hoje incluso), mesma regra
    de exclusão do resto do app (ignora previstos, compras no cartão ainda
    não pagas, gastos em VR/VA). Não depende do mês/período — olha a data
    real do lançamento (payment_date, ou created_at se não tiver).
    Retorna [{"date": "YYYY-MM-DD", "total": float}, ...] do mais antigo pro
    mais recente, com todos os dias presentes mesmo sem gasto (total 0)."""
    from datetime import date as _date, timedelta

    today  = _date.today()
    window = [today - timedelta(days=i) for i in range(days - 1, -1, -1)]
    totals = {d: 0.0 for d in window}

    resp = get_client().table("transactions").select(
        "type,amount,card_id,benefit_id,is_expectation,payment_date,created_at"
    ).execute()
    for row in (resp.data or []):
        t = row["type"]
        if t not in ("saida_fixa", "saida_variavel"):
            continue
        if row.get("is_expectation"):
            continue
        if row.get("card_id") and t == "saida_variavel":
            continue
        if row.get("benefit_id"):
            continue
        raw = row.get("payment_date") or row.get("created_at")
        try:
            d = _date.fromisoformat(str(raw)[:10])
        except (ValueError, TypeError):
            continue
        if d in totals:
            totals[d] += float(row["amount"] or 0)

    return [{"date": d.isoformat(), "total": totals[d]} for d in window]


def get_expenses_by_category(month_id: int) -> List[dict]:
    rows   = get_transactions(month_id)
    totals: Dict[str, float] = {}
    for row in rows:
        if (row["type"] in ("saida_fixa", "saida_variavel")
                and not row.get("is_expectation")
                and not row.get("benefit_id")):   # carimbado: fora dos envelopes
            cat = row["category"] or "Outros"
            totals[cat] = totals.get(cat, 0.0) + float(row["amount"] or 0)
    result = [{"category": c, "total": t} for c, t in totals.items()]
    result.sort(key=lambda x: x["total"], reverse=True)
    return result


def get_expenses_by_payment_method(month_id: int) -> List[dict]:
    """Igual a get_expenses_by_category, mas agrupado por forma de pagamento.
    Inclui gastos com VR/VA (aqui é uma fatia própria, ao contrário do
    card de categorias, que os exclui por já terem envelope separado)."""
    rows   = get_transactions(month_id)
    totals: Dict[str, float] = {}
    for row in rows:
        if row["type"] in ("saida_fixa", "saida_variavel") and not row.get("is_expectation"):
            pm = row.get("payment_method") or "outro"
            totals[pm] = totals.get(pm, 0.0) + float(row["amount"] or 0)
    result = [{"payment_method": pm, "total": t} for pm, t in totals.items()]
    result.sort(key=lambda x: x["total"], reverse=True)
    return result


# ---------------------------------------------------------------------------
# Operações de Metas
# ---------------------------------------------------------------------------

def get_goals() -> List[dict]:
    resp = get_client().table("goals").select("*").order("created_at", desc=False).execute()
    return resp.data or []


def create_goal(name: str, target_amount: float) -> Optional[dict]:
    client  = get_client()
    user_id = client.auth.get_user().user.id
    resp = client.table("goals").insert({
        "name": name, "target_amount": target_amount,
        "saved_amount": 0, "user_id": user_id,
    }).execute()
    return resp.data[0] if resp.data else None


def add_goal_contribution(goal_id: int, amount: float) -> None:
    resp = get_client().table("goals").select("saved_amount").eq("id", goal_id).execute()
    if resp.data:
        current = float(resp.data[0]["saved_amount"] or 0)
        get_client().table("goals").update(
            {"saved_amount": max(0.0, current + amount)}
        ).eq("id", goal_id).execute()


def update_goal(goal_id: int, name: str, target_amount: Optional[float]) -> None:
    get_client().table("goals").update({
        "name": name, "target_amount": target_amount,
    }).eq("id", goal_id).execute()


def delete_goal(goal_id: int) -> None:
    get_client().table("goals").delete().eq("id", goal_id).execute()


# ---------------------------------------------------------------------------
# Metas com recorrência mensal — mesmo mecanismo de checklist das Dívidas
# (parcelas por mês, marcar como guardado), mas nunca cria lançamento nem
# mexe no saldo (mesma decisão aplicada em pay_installment). target_amount
# é opcional: meta recorrente "sem fim" (sem valor final em mente) não tem
# alvo, só o valor mensal — a UI mostra "guardado até agora" nesse caso.
# ---------------------------------------------------------------------------

def create_recurring_goal(name: str, target_amount: Optional[float],
                          monthly_amount: float, installments: List[dict]) -> dict:
    """installments: [{"number", "amount", "year", "month"}]"""
    client  = get_client()
    user_id = client.auth.get_user().user.id
    resp = client.table("goals").insert({
        "name": name, "target_amount": target_amount, "saved_amount": 0,
        "monthly_amount": monthly_amount, "user_id": user_id,
    }).execute()
    goal = resp.data[0]
    rows = [{
        "goal_id":            goal["id"],
        "user_id":            user_id,
        "installment_number": it["number"],
        "amount":             float(it["amount"]),
        "due_year":           int(it["year"]),
        "due_month":          int(it["month"]),
    } for it in installments]
    if rows:
        client.table("goal_installments").insert(rows).execute()
    return goal


def set_goal_due_day(goal_id: int, day: Optional[int]) -> None:
    """Dia de vencimento opcional da meta recorrente (migração 052) — vale
    pra todas as parcelas sem dia próprio; só muda o dia em que aparecem
    no Calendário. None = sem dia certo (cai no dia 1)."""
    get_client().table("goals").update({"due_day": day}).eq("id", goal_id).execute()


def add_goal_installments(goal_id: int, installments: List[dict]) -> None:
    """Gera mais parcelas pra uma meta recorrente já existente, ou
    adiciona uma parcela avulsa a uma meta de cronograma personalizado.
    installments: [{"number","amount","year","month","day"?}] — "day" é
    opcional (parcela mensal não tem dia; personalizada tem)."""
    client  = get_client()
    user_id = client.auth.get_user().user.id
    rows = [{
        "goal_id":            goal_id,
        "user_id":            user_id,
        "installment_number": it["number"],
        "amount":             float(it["amount"]),
        "due_year":           int(it["year"]),
        "due_month":          int(it["month"]),
        "due_day":            int(it["day"]) if it.get("day") else None,
    } for it in installments]
    if rows:
        client.table("goal_installments").insert(rows).execute()


def create_custom_goal(name: str, target_amount: Optional[float],
                       installments: List[dict]) -> dict:
    """Meta de cronograma personalizado: parcelas com qualquer dia e
    qualquer valor, sem cadência mensal. Nunca tem monthly_amount —
    schedule_type='custom' é o que a distingue de meta simples.
    installments: [{"number","amount","year","month","day"}]"""
    client  = get_client()
    user_id = client.auth.get_user().user.id
    resp = client.table("goals").insert({
        "name": name, "target_amount": target_amount, "saved_amount": 0,
        "monthly_amount": None, "schedule_type": "custom", "user_id": user_id,
    }).execute()
    goal = resp.data[0]
    rows = [{
        "goal_id":            goal["id"],
        "user_id":            user_id,
        "installment_number": it["number"],
        "amount":             float(it["amount"]),
        "due_year":           int(it["year"]),
        "due_month":          int(it["month"]),
        "due_day":            int(it["day"]),
    } for it in installments]
    if rows:
        client.table("goal_installments").insert(rows).execute()
    return goal


def get_all_goal_installments() -> List[dict]:
    resp = get_client().table("goal_installments").select("*") \
        .order("due_year").order("due_month").order("installment_number").execute()
    return resp.data or []


def contribute_goal_installment(inst: dict) -> None:
    """Marca a parcela como guardada; soma o valor no progresso da meta.
    Não cria lançamento nem mexe no saldo."""
    from datetime import datetime, timezone
    if inst.get("contributed_at"):
        return
    client = get_client()
    client.table("goal_installments").update({
        "contributed_at": datetime.now(timezone.utc).isoformat(),
    }).eq("id", inst["id"]).execute()
    goal_resp = client.table("goals").select("saved_amount").eq("id", inst["goal_id"]).execute()
    if goal_resp.data:
        current = float(goal_resp.data[0]["saved_amount"] or 0)
        client.table("goals").update(
            {"saved_amount": max(0.0, current + float(inst["amount"]))}
        ).eq("id", inst["goal_id"]).execute()


def undo_goal_installment_contribution(inst: dict) -> None:
    if not inst.get("contributed_at"):
        return
    client = get_client()
    client.table("goal_installments").update({"contributed_at": None}).eq("id", inst["id"]).execute()
    goal_resp = client.table("goals").select("saved_amount").eq("id", inst["goal_id"]).execute()
    if goal_resp.data:
        current = float(goal_resp.data[0]["saved_amount"] or 0)
        client.table("goals").update(
            {"saved_amount": max(0.0, current - float(inst["amount"]))}
        ).eq("id", inst["goal_id"]).execute()


def update_goal_installment_amount(inst: dict, new_amount: float) -> None:
    """Edita o valor de uma parcela; se já guardada, ajusta saved_amount
    pela diferença; se a meta tem target_amount, recalcula como soma."""
    client = get_client()
    delta  = new_amount - float(inst["amount"])
    client.table("goal_installments").update({"amount": new_amount}).eq("id", inst["id"]).execute()

    goal_resp = client.table("goals").select("saved_amount,target_amount,schedule_type").eq("id", inst["goal_id"]).execute()
    if not goal_resp.data:
        return
    goal = goal_resp.data[0]
    if inst.get("contributed_at") and delta != 0:
        current = float(goal["saved_amount"] or 0)
        client.table("goals").update(
            {"saved_amount": max(0.0, current + delta)}
        ).eq("id", inst["goal_id"]).execute()
    # Meta de cronograma personalizado tem alvo independente — só meta
    # mensal recalcula o alvo como soma das parcelas.
    if goal.get("target_amount") is not None and goal.get("schedule_type") != "custom":
        remaining = client.table("goal_installments").select("amount").eq("goal_id", inst["goal_id"]).execute()
        total = sum(float(r["amount"]) for r in (remaining.data or []))
        client.table("goals").update({"target_amount": total}).eq("id", inst["goal_id"]).execute()


def delete_goal_installment(inst: dict) -> None:
    client = get_client()
    client.table("goal_installments").delete().eq("id", inst["id"]).execute()

    goal_resp = client.table("goals").select("saved_amount,target_amount,schedule_type").eq("id", inst["goal_id"]).execute()
    if not goal_resp.data:
        return
    goal = goal_resp.data[0]
    if inst.get("contributed_at"):
        current = float(goal["saved_amount"] or 0)
        client.table("goals").update(
            {"saved_amount": max(0.0, current - float(inst["amount"]))}
        ).eq("id", inst["goal_id"]).execute()
    if goal.get("target_amount") is not None and goal.get("schedule_type") != "custom":
        remaining = client.table("goal_installments").select("amount").eq("goal_id", inst["goal_id"]).execute()
        total = sum(float(r["amount"]) for r in (remaining.data or []))
        client.table("goals").update({"target_amount": total}).eq("id", inst["goal_id"]).execute()


# ---------------------------------------------------------------------------
# Cartões de Crédito
# ---------------------------------------------------------------------------

_card_tx_cache: Dict[str, list] = {}  # key: "{card_id}_{month_id}"
_inv_net_cache: Dict[int, float] = {}  # key: month_id → net investment do mês
_bill_cache:    Dict[int, list]  = {}  # key: month_id → credit_card_payments


def get_cards() -> List[dict]:
    resp = get_client().table("credit_cards").select("*").order("created_at").execute()
    return resp.data or []


def create_card(name: str, limit: float, due_day: int, closing_day: int, color: str) -> Optional[dict]:
    client  = get_client()
    user_id = client.auth.get_user().user.id
    resp = client.table("credit_cards").insert({
        "name": name, "limit": limit, "due_day": due_day,
        "closing_day": closing_day, "color": color, "user_id": user_id,
    }).execute()
    return resp.data[0] if resp.data else None


def update_card(card_id: int, name: str, limit: float, due_day: int, closing_day: int, color: str) -> None:
    get_client().table("credit_cards").update({
        "name": name, "limit": limit, "due_day": due_day,
        "closing_day": closing_day, "color": color,
    }).eq("id", card_id).execute()


def delete_card(card_id: int) -> None:
    get_client().table("credit_cards").delete().eq("id", card_id).execute()
    # Limpa cache de transações deste cartão
    keys = [k for k in _card_tx_cache if k.startswith(f"{card_id}_")]
    for k in keys:
        _card_tx_cache.pop(k, None)
    _invalidate_all_tx()   # os lançamentos perdem o vínculo com o cartão


# ---------------------------------------------------------------------------
# Parcelamento real de compra no cartão — cada parcela é uma transação
# normal (mesmo mecanismo de qualquer gasto no cartão), uma por mês. A
# parcela do mês corrente é gasto real; as futuras entram como previstas.
# Criação é atômica (compra + N transações + meses garantidos numa única
# chamada), por isso via RPC em vez de reimplementar em várias chamadas.
# ---------------------------------------------------------------------------

def create_card_purchase(card_id: int, description: str, category: str,
                         installments: List[dict]) -> int:
    """installments: [{"amount","year","month"}]"""
    resp = get_client().rpc("create_card_purchase", {
        "p_card_id": card_id, "p_description": description,
        "p_category": category, "p_installments": installments,
    }).execute()
    _invalidate_cards_tx_cache()
    return resp.data


def delete_remaining_card_purchase_installments(purchase_id: int) -> None:
    """Apaga só as parcelas ainda previstas (futuras) — a parcela real do
    mês corrente/passado fica intacta."""
    get_client().rpc("delete_remaining_card_purchase_installments", {
        "p_purchase_id": purchase_id,
    }).execute()
    _invalidate_cards_tx_cache()


def get_future_commitments(months: int = 6) -> List[dict]:
    """Agrega, mês a mês a partir do corrente: parcelas de cartão
    previstas + dívidas em aberto + contas fixas pendentes."""
    resp = get_client().rpc("get_future_commitments", {"p_months": months}).execute()
    return resp.data or []


def _invalidate_cards_tx_cache() -> None:
    """Uma compra parcelada mexe em `transactions` de vários meses de uma
    vez — invalida tudo em vez de tentar rastrear quais month_ids foram
    tocados. Também pode criar meses novos (parcelas futuras)."""
    _invalidate_all_tx()
    _invalidate_months()


def get_card_transactions(card_id: int, month_id: int) -> List[dict]:
    key = f"{card_id}_{month_id}"
    if key not in _card_tx_cache:
        resp = get_client().table("card_transactions") \
            .select("*") \
            .eq("card_id", card_id) \
            .eq("month_id", month_id) \
            .order("id", desc=True) \
            .execute()
        _card_tx_cache[key] = resp.data or []
    return list(_card_tx_cache[key])


def add_card_transaction(card_id: int, month_id: int, description: str, amount: float) -> None:
    client  = get_client()
    user_id = client.auth.get_user().user.id
    client.table("card_transactions").insert({
        "card_id": card_id, "month_id": month_id,
        "description": description, "amount": amount, "user_id": user_id,
    }).execute()
    _card_tx_cache.pop(f"{card_id}_{month_id}", None)


def delete_card_transaction(tx_id: int, card_id: int, month_id: int) -> None:
    get_client().table("card_transactions").delete().eq("id", tx_id).execute()
    _card_tx_cache.pop(f"{card_id}_{month_id}", None)


def get_card_transactions_since(card_ids: List[int]) -> List[dict]:
    """Todas as compras (saida_variavel) desses cartões, em qualquer mês do
    app — o ciclo de fatura do cartão é independente do month_id (mês do
    app é uma organização à parte, sujeita ao dia de corte). O filtro por
    início de ciclo é aplicado por quem chama, igual já fazia antes com
    o resultado (agora sem escopo) de get_transactions(month_id)."""
    if not card_ids:
        return []
    resp = get_client().table("transactions") \
        .select("*") \
        .in_("card_id", card_ids) \
        .eq("type", "saida_variavel") \
        .execute()
    return resp.data or []


def get_cards_overview(month_id: int) -> List[dict]:
    """Gasto/disponível/dias até fechar-vencer por cartão, calculado no
    banco (get_cards_overview) — fonte única de verdade compartilhada com
    o site, evita reimplementar (e divergir de novo) a lógica de ciclo de
    fatura aqui."""
    resp = get_client().rpc("get_cards_overview", {"p_month_id": month_id}).execute()
    return resp.data or []


def pay_card_bill(card_id: int, month_id: int) -> float:
    """Paga a fatura fechada do cartão: marca as transações do ciclo como
    faturadas (invoice_id) em vez de apagá-las — elas continuam existindo
    e aparecem no histórico de faturas. Retorna o valor pago (0.0 se não
    havia fatura em aberto)."""
    resp = get_client().rpc("pay_card_bill", {
        "p_card_id": card_id, "p_month_id": month_id,
    }).execute()
    _invalidate(month_id)
    return float(resp.data or 0)


def settle_due_card_invoices() -> int:
    """Quita sozinha qualquer fatura fechada cujo vencimento já passou e
    que não foi paga manualmente — chamada uma vez por sessão (mesmo
    padrão de apply_due_renewals pras renovações de VR/VA). Retorna
    quantos cartões foram quitados."""
    resp = get_client().rpc("settle_due_card_invoices").execute()
    count = int(resp.data or 0)
    if count > 0:
        _invalidate_all_tx()
    return count


def get_open_card_purchases(month_id: int) -> List[dict]:
    """Compras no cartão de meses anteriores a `month_id` cuja fatura ainda
    não foi paga nem venceu (RPC da migração 057). Só exibição: não entra
    em nenhum total do mês."""
    cache = _open_card_cache
    if month_id not in cache:
        resp = get_client().rpc("get_open_card_purchases", {"p_month_id": month_id}).execute()
        cache[month_id] = resp.data or []
    return list(cache[month_id])


def get_card_invoices(card_id: int) -> List[dict]:
    """Histórico de faturas já resolvidas (pagas ou vencidas) de um cartão."""
    resp = get_client().rpc("get_card_invoices", {"p_card_id": card_id}).execute()
    return resp.data or []


def get_card_invoice_transactions(invoice_id: int) -> List[dict]:
    """Lançamentos que compõem uma fatura específica do histórico."""
    resp = get_client().table("transactions") \
        .select("*") \
        .eq("invoice_id", invoice_id) \
        .order("payment_date", desc=True) \
        .execute()
    return resp.data or []


# ---------------------------------------------------------------------------
# Cartões de Débito
# ---------------------------------------------------------------------------
# Entidade simples (só nome/cor): débito não tem fatura/limite/vencimento —
# a transação já debita o saldo na hora, igual a "Nenhuma origem".

def get_debit_cards() -> List[dict]:
    """Usado só pelo seletor de forma de pagamento (não há mais UI pra
    cadastrar cartão de débito novo — só lista os que já existem)."""
    resp = get_client().table("debit_cards").select("*").order("created_at").execute()
    return resp.data or []


def clear_cache() -> None:
    """Limpa todo o cache (chamado no logout). Todo cache novo do módulo
    precisa entrar aqui, senão vaza dado de uma conta pra outra."""
    _invalidate_all_tx()
    _invalidate_months()
    _card_tx_cache.clear()
    _inv_net_cache.clear()
    _bill_cache.clear()
    _plan_cache.clear()
    _plan_items_cache.clear()
    _plan_income_items_cache.clear()
    _invalidate_debts()
    _invalidate_fixed_bills()
    _invalidate_benefits()


# ---------------------------------------------------------------------------
# Investimentos
# ---------------------------------------------------------------------------

def get_month_investment_net(month_id: int) -> float:
    """Retorna o valor líquido de investimentos do mês (aportes − saques). Usa cache."""
    if month_id not in _inv_net_cache:
        resp = get_client().table("investment_movements") \
            .select("movement_type,amount") \
            .eq("month_id", month_id) \
            .execute()
        total = 0.0
        for r in (resp.data or []):
            amt = float(r["amount"] or 0)
            if r["movement_type"] == "saque":
                total -= amt
            else:
                total += amt
        _inv_net_cache[month_id] = total
    return _inv_net_cache[month_id]


def get_investments(include_archived: bool = False) -> List[dict]:
    """Retorna todos os investimentos do usuário. Por padrão exclui arquivados."""
    query = get_client().table("investments") \
        .select("*") \
        .order("created_at", desc=False)
    if not include_archived:
        query = query.is_("archived_at", "null")
    return query.execute().data or []


def create_investment(
    name: str,
    category: str,
    month_id: int,
    amount: float,
    note: str = "",
) -> dict:
    """Cria a entidade de investimento e registra o aporte inicial."""
    client  = get_client()
    user_id = client.auth.get_user().user.id

    inv_resp = client.table("investments").insert({
        "user_id":  user_id,
        "name":     name,
        "category": category,
    }).execute()
    if not inv_resp.data:
        raise RuntimeError("Falha ao criar investimento.")
    inv = inv_resp.data[0]

    client.table("investment_movements").insert({
        "investment_id": inv["id"],
        "user_id":       user_id,
        "month_id":      month_id,
        "movement_type": "aporte_inicial",
        "amount":        amount,
        "note":          note or None,
    }).execute()
    _inv_net_cache.pop(month_id, None)
    return inv


def get_investment_movements(investment_id: int) -> List[dict]:
    """Retorna todas as movimentações de um investimento, mais recente primeiro."""
    resp = get_client().table("investment_movements") \
        .select("*") \
        .eq("investment_id", investment_id) \
        .order("created_at", desc=True) \
        .execute()
    return resp.data or []


def add_movement(
    investment_id: int,
    month_id: int,
    movement_type: str,
    amount: float,
    note: str = "",
) -> None:
    """Adiciona um aporte ou saque a um investimento existente."""
    client  = get_client()
    user_id = client.auth.get_user().user.id
    client.table("investment_movements").insert({
        "investment_id": investment_id,
        "user_id":       user_id,
        "month_id":      month_id,
        "movement_type": movement_type,
        "amount":        amount,
        "note":          note or None,
    }).execute()
    _inv_net_cache.pop(month_id, None)


_ASSET_CLASS_UNSET = object()


def update_investment(investment_id: int, name: str, category: str,
                       asset_class=_ASSET_CLASS_UNSET) -> None:
    """asset_class omitido não mexe no valor já salvo (evita apagar a
    classificação em edições que só mudam nome/categoria); passe None
    explicitamente para "Não classificado"."""
    payload = {"name": name, "category": category}
    if asset_class is not _ASSET_CLASS_UNSET:
        payload["asset_class"] = asset_class
    get_client().table("investments").update(payload).eq("id", investment_id).execute()


def update_movement(movement_id: int, amount: float, note: str) -> None:
    get_client().table("investment_movements").update({
        "amount": amount, "note": note or None,
    }).eq("id", movement_id).execute()
    _inv_net_cache.clear()


def delete_movement(movement_id: int) -> None:
    get_client().table("investment_movements").delete().eq("id", movement_id).execute()
    _inv_net_cache.clear()


def archive_investment(investment_id: int) -> None:
    """Arquiva o investimento (some da lista mas mantém saldo nos totais)."""
    from datetime import datetime, timezone
    get_client().table("investments").update({
        "archived_at": datetime.now(timezone.utc).isoformat(),
    }).eq("id", investment_id).execute()


def delete_investment(investment_id: int) -> None:
    """Exclui permanentemente o investimento e todas as suas movimentações."""
    client = get_client()
    client.table("investment_movements").delete().eq("investment_id", investment_id).execute()
    client.table("investments").delete().eq("id", investment_id).execute()
    _inv_net_cache.clear()


def get_all_investment_movements() -> List[dict]:
    """Retorna todas as movimentações do usuário (para cálculo de saldos em lote)."""
    client  = get_client()
    user_id = client.auth.get_user().user.id
    resp = client.table("investment_movements") \
        .select("*") \
        .eq("user_id", user_id) \
        .order("created_at", desc=True) \
        .execute()
    return resp.data or []


# ---------------------------------------------------------------------------
# Perfil de Investidor
# ---------------------------------------------------------------------------

def save_investor_profile_result(score: float, profile: str, answers: dict) -> dict:
    """Registra uma nova tentativa do questionário (nunca atualiza uma
    existente -- "perfil atual" é sempre a linha mais recente)."""
    client  = get_client()
    user_id = client.auth.get_user().user.id
    resp = client.table("investor_profile_results").insert({
        "user_id": user_id, "score": score, "profile": profile, "answers": answers,
    }).execute()
    return resp.data[0] if resp.data else None


def get_investor_profile_history() -> List[dict]:
    """Todas as tentativas do usuário, mais recente primeiro. O perfil
    atual é history[0] (ou None se a lista vier vazia)."""
    resp = get_client().table("investor_profile_results") \
        .select("*") \
        .order("created_at", desc=True) \
        .execute()
    return resp.data or []


# ---------------------------------------------------------------------------
# Metas de Alocação (editáveis pelo usuário)
# ---------------------------------------------------------------------------

def get_target_allocations(profile: str) -> List[dict]:
    """Metas de alocação do usuário pro perfil. Na primeira vez (sem
    nenhuma linha salva ainda), semeia com os valores-padrão de
    utils/target_allocation_defaults.py e retorna já gravado -- depois
    disso é sempre o que o usuário tiver editado."""
    client  = get_client()
    user_id = client.auth.get_user().user.id
    resp = client.table("investor_target_allocations").select("*") \
        .eq("profile", profile).execute()
    if resp.data:
        return resp.data

    defaults = DEFAULT_TARGET_ALLOCATIONS.get(profile, {})
    if not defaults:
        return []
    rows = [{
        "user_id": user_id, "profile": profile, "asset_class": cls,
        "target_pct": vals["target_pct"], "tolerance_pct": vals["tolerance_pct"],
    } for cls, vals in defaults.items()]
    insert_resp = client.table("investor_target_allocations").insert(rows).execute()
    return insert_resp.data or []


def save_target_allocation(profile: str, asset_class: str,
                            target_pct: float, tolerance_pct: float) -> None:
    client  = get_client()
    user_id = client.auth.get_user().user.id
    client.table("investor_target_allocations").upsert({
        "user_id": user_id, "profile": profile, "asset_class": asset_class,
        "target_pct": target_pct, "tolerance_pct": tolerance_pct,
    }, on_conflict="user_id,profile,asset_class").execute()


def reset_target_allocations(profile: str) -> List[dict]:
    """Apaga as metas customizadas do usuário pro perfil e semeia de
    novo com os valores-padrão."""
    get_client().table("investor_target_allocations").delete() \
        .eq("profile", profile).execute()
    return get_target_allocations(profile)


# ---------------------------------------------------------------------------
# Carteiras Fictícias (simulação -- nunca escreve em transactions nem
# em investment_movements)
# ---------------------------------------------------------------------------

def create_mock_portfolio_bulk(name: str, source: str, value_mode: str,
                                items: List[dict]) -> int:
    """Cria a carteira fictícia + todos os itens numa única operação.
    items: [{"asset_class": str, "label": str|None, "value": float}]."""
    resp = get_client().rpc("create_mock_portfolio_bulk", {
        "p_name": name, "p_source": source, "p_value_mode": value_mode,
        "p_items": items,
    }).execute()
    return resp.data


def get_mock_portfolios() -> List[dict]:
    resp = get_client().table("mock_portfolios").select("*") \
        .order("created_at", desc=True).execute()
    return resp.data or []


def get_mock_portfolio_items(mock_portfolio_id: int) -> List[dict]:
    resp = get_client().table("mock_portfolio_items").select("*") \
        .eq("mock_portfolio_id", mock_portfolio_id).execute()
    return resp.data or []


def rename_mock_portfolio(mock_portfolio_id: int, name: str) -> None:
    get_client().table("mock_portfolios").update({"name": name}) \
        .eq("id", mock_portfolio_id).execute()


def delete_mock_portfolio(mock_portfolio_id: int) -> None:
    """Cascade apaga os itens (on delete cascade na migração 048)."""
    get_client().table("mock_portfolios").delete() \
        .eq("id", mock_portfolio_id).execute()


def update_mock_portfolio_item(item_id: int, asset_class: str,
                                label: str, value: float) -> None:
    get_client().table("mock_portfolio_items").update({
        "asset_class": asset_class, "label": label, "value": value,
    }).eq("id", item_id).execute()


def delete_mock_portfolio_item(item_id: int) -> None:
    get_client().table("mock_portfolio_items").delete() \
        .eq("id", item_id).execute()


# ---------------------------------------------------------------------------
# Planejamento Mensal
# ---------------------------------------------------------------------------

_plan_cache:       Dict[int, Optional[dict]] = {}  # month_id → plano (ou None)
_plan_items_cache: Dict[int, List[dict]]     = {}  # plan_id  → itens
_plan_income_items_cache: Dict[int, List[dict]] = {}  # plan_id → entradas de renda


def get_plan(month_id: int) -> Optional[dict]:
    """Retorna o plano do mês, ou None se ainda não existir."""
    if month_id not in _plan_cache:
        resp = get_client().table("monthly_plans") \
            .select("*") \
            .eq("month_id", month_id) \
            .execute()
        _plan_cache[month_id] = resp.data[0] if resp.data else None
    return _plan_cache[month_id]


def get_plan_items(plan_id: int) -> List[dict]:
    """Retorna os itens (alocações por categoria) de um plano."""
    if plan_id not in _plan_items_cache:
        resp = get_client().table("monthly_plan_items") \
            .select("*") \
            .eq("plan_id", plan_id) \
            .order("planned_amount", desc=True) \
            .execute()
        _plan_items_cache[plan_id] = resp.data or []
    return list(_plan_items_cache[plan_id])


def get_plan_income_items(plan_id: int) -> List[dict]:
    """Retorna as entradas de renda (valor + dia do mês) de um plano."""
    if plan_id not in _plan_income_items_cache:
        resp = get_client().table("plan_income_items") \
            .select("*") \
            .eq("plan_id", plan_id) \
            .order("expected_day") \
            .execute()
        _plan_income_items_cache[plan_id] = resp.data or []
    return list(_plan_income_items_cache[plan_id])


def save_plan(month_id: int, income: float, items: List[dict],
             income_items: Optional[List[dict]] = None) -> dict:
    """Cria ou atualiza o plano do mês e substitui seus itens.

    Nunca duplica: se o plano já existe (constraint unique month_id),
    edita o existente. Ao criar um plano novo, fecha automaticamente
    planos `ativo` de meses anteriores.

    items: [{"category", "planned_amount", "suggested_amount", "is_eventual"}]
    income_items: [{"amount", "expected_day"}] — detalhamento da renda,
    só uma estimativa (nunca cria lançamento real).
    """
    from datetime import datetime, timezone
    client  = get_client()
    user_id = client.auth.get_user().user.id
    now_iso = datetime.now(timezone.utc).isoformat()

    _plan_cache.pop(month_id, None)
    plan   = get_plan(month_id)
    is_new = plan is None

    if is_new:
        try:
            resp = client.table("monthly_plans").insert({
                "month_id": month_id, "user_id": user_id, "income": income,
            }).execute()
            plan = resp.data[0]
        except Exception:
            # Plano criado em paralelo (unique month_id) → edita o existente
            _plan_cache.pop(month_id, None)
            plan = get_plan(month_id)
            if plan is None:
                raise
            is_new = False

    if not is_new:
        client.table("monthly_plans").update({
            "income": income, "updated_at": now_iso,
        }).eq("id", plan["id"]).execute()
        client.table("monthly_plan_items").delete().eq("plan_id", plan["id"]).execute()
    else:
        _close_previous_plans(month_id)

    rows = [{
        "plan_id":          plan["id"],
        "user_id":          user_id,
        "category":         it["category"],
        "planned_amount":   float(it.get("planned_amount") or 0),
        "suggested_amount": it.get("suggested_amount"),
        "is_eventual":      bool(it.get("is_eventual")),
        "is_mandatory":     bool(it.get("is_mandatory")),
    } for it in items]
    if rows:
        client.table("monthly_plan_items").insert(rows).execute()

    client.table("plan_income_items").delete().eq("plan_id", plan["id"]).execute()
    income_rows = [{
        "plan_id":      plan["id"],
        "user_id":      user_id,
        "amount":       float(it["amount"]),
        "expected_day": int(it["expected_day"]),
        "is_last_business_day": bool(it.get("is_last_business_day")),
    } for it in (income_items or [])]
    if income_rows:
        client.table("plan_income_items").insert(income_rows).execute()

    _plan_cache.pop(month_id, None)
    _plan_items_cache.pop(plan["id"], None)
    _plan_income_items_cache.pop(plan["id"], None)
    return plan


def _close_previous_plans(month_id: int) -> None:
    """Fecha planos `ativo` de meses anteriores ao mês dado."""
    months  = get_months()
    current = next((m for m in months if m["id"] == month_id), None)
    if current is None:
        return
    key       = (current["year"], current["month"])
    prior_ids = [m["id"] for m in months if (m["year"], m["month"]) < key]
    if not prior_ids:
        return
    get_client().table("monthly_plans") \
        .update({"status": "fechado"}) \
        .eq("status", "ativo") \
        .in_("month_id", prior_ids) \
        .execute()
    for mid in prior_ids:
        _plan_cache.pop(mid, None)


def get_plan_history(month_id: int, n: int = 3) -> tuple:
    """Histórico para a sugestão do plano: até n meses anteriores ao mês dado.

    Retorna (gastos, rendas), ambos do mês mais recente ao mais antigo:
      gastos: [{categoria: total}, ...]
      rendas: [total_entradas, ...]  (apenas entradas confirmadas)
    """
    months  = get_months()  # já vem ordenado do mais recente ao mais antigo
    current = next((m for m in months if m["id"] == month_id), None)
    if current is None:
        return [], []
    key   = (current["year"], current["month"])
    prior = [m for m in months if (m["year"], m["month"]) < key][:n]

    expenses, incomes = [], []
    for m in prior:
        cat_totals = {r["category"]: float(r["total"]) for r in get_expenses_by_category(m["id"])}
        inv_net = get_month_investment_net(m["id"])
        if inv_net > 0:
            cat_totals["Investimentos"] = inv_net
        expenses.append(cat_totals)
        incomes.append(get_month_income(m["id"]))
    return expenses, incomes


def get_plan_realized(month_id: int) -> Dict[str, float]:
    """Realizado por categoria para o plano: gastos + aportes líquidos do mês."""
    realized = {r["category"]: float(r["total"]) for r in get_expenses_by_category(month_id)}
    inv_net = get_month_investment_net(month_id)
    if inv_net > 0:
        realized["Investimentos"] = inv_net
    return realized


def get_month_income(month_id: int, include_expectations: bool = False) -> float:
    """Soma das entradas do mês (fixas + variáveis)."""
    total = 0.0
    for r in get_transactions(month_id):
        if r["type"] not in ("entrada_fixa", "entrada_variavel"):
            continue
        if r.get("is_expectation") and not include_expectations:
            continue
        total += float(r["amount"] or 0)
    return total


# ---------------------------------------------------------------------------
# Dívidas
# ---------------------------------------------------------------------------

_debts_cache: Optional[List[dict]] = None
_inst_cache:  Optional[List[dict]] = None


def _invalidate_debts() -> None:
    global _debts_cache, _inst_cache
    _debts_cache = None
    _inst_cache  = None


def get_debts() -> List[dict]:
    global _debts_cache
    if _debts_cache is None:
        resp = get_client().table("debts").select("*") \
            .order("created_at", desc=False).execute()
        _debts_cache = resp.data or []
    return list(_debts_cache)


def get_all_installments() -> List[dict]:
    global _inst_cache
    if _inst_cache is None:
        resp = get_client().table("debt_installments").select("*") \
            .order("due_year").order("due_month").order("installment_number") \
            .execute()
        _inst_cache = resp.data or []
    return list(_inst_cache)


def installment_status(inst: dict) -> str:
    """Status derivado: paga | atrasada | pendente (nada é gravado no banco)."""
    from datetime import date
    if inst.get("paid_at"):
        return "paga"
    today = date.today()
    if (inst["due_year"], inst["due_month"]) < (today.year, today.month):
        return "atrasada"
    return "pendente"


def create_debt(description: str, creditor: str, total_amount: float,
                category: str, notes: str, installments: List[dict],
                interest_rate: Optional[float] = None) -> dict:
    """Cria a dívida e suas parcelas.

    installments: [{"number", "amount", "year", "month"}]
    interest_rate: taxa mensal em % (ex: 1.5), guardada só como referência
    — quem já calculou o valor das parcelas com juros (Tabela Price) é o
    chamador, antes de montar `installments`.
    """
    client  = get_client()
    user_id = client.auth.get_user().user.id
    resp = client.table("debts").insert({
        "user_id":      user_id,
        "description":  description,
        "creditor":     creditor or None,
        "total_amount": total_amount,
        "category":     category or "Dívidas",
        "notes":        notes or None,
        "interest_rate": interest_rate,
    }).execute()
    debt = resp.data[0]
    rows = [{
        "debt_id":            debt["id"],
        "user_id":            user_id,
        "installment_number": it["number"],
        "amount":             float(it["amount"]),
        "due_year":           int(it["year"]),
        "due_month":          int(it["month"]),
    } for it in installments]
    client.table("debt_installments").insert(rows).execute()
    _invalidate_debts()
    return debt


def update_debt(debt_id: int, description: str, creditor: str,
                category: str, notes: str,
                interest_rate: Optional[float] = None) -> None:
    get_client().table("debts").update({
        "description": description,
        "creditor":    creditor or None,
        "category":    category or "Dívidas",
        "notes":       notes or None,
        "interest_rate": interest_rate,
    }).eq("id", debt_id).execute()
    _invalidate_debts()


def update_installment_amount(inst_id: int, debt_id: int, amount: float) -> None:
    """Atualiza o valor de uma parcela e recalcula o total da dívida."""
    client = get_client()
    client.table("debt_installments").update({"amount": amount}) \
        .eq("id", inst_id).execute()
    _invalidate_debts()
    total = sum(float(i["amount"]) for i in get_all_installments()
                if i["debt_id"] == debt_id)
    client.table("debts").update({"total_amount": total}).eq("id", debt_id).execute()
    _invalidate_debts()


def reschedule_installment(inst_id: int, year: int, month: int) -> None:
    get_client().table("debt_installments").update({
        "due_year": year, "due_month": month,
    }).eq("id", inst_id).execute()
    _invalidate_debts()


def set_debt_due_day(debt_id: int, day: Optional[int]) -> None:
    """Dia de vencimento opcional da dívida (migração 052) — vale pra todas
    as parcelas; só muda o dia em que aparecem no Calendário. None = sem
    dia certo (cai no dia 1)."""
    get_client().table("debts").update({"due_day": day}).eq("id", debt_id).execute()
    _invalidate_debts()


def pay_installment(inst: dict) -> None:
    """Marca a parcela como paga. Não lança gasto nem mexe no saldo — é só
    um checklist (decisão do usuário: dívida paga não é a mesma coisa que
    dinheiro saindo da conta pelo app; quem quiser refletir isso no saldo
    lança manualmente)."""
    from datetime import datetime, timezone
    get_client().table("debt_installments").update({
        "paid_at":    datetime.now(timezone.utc).isoformat(),
        "expense_id": None,
    }).eq("id", inst["id"]).execute()
    _invalidate_debts()


def undo_payment(inst: dict) -> None:
    """Desfaz o pagamento; remove o gasto vinculado, se houver."""
    client = get_client()
    if inst.get("expense_id"):
        client.table("transactions").delete().eq("id", inst["expense_id"]).execute()
        _invalidate_all_tx()
    client.table("debt_installments").update({
        "paid_at": None, "expense_id": None,
    }).eq("id", inst["id"]).execute()
    _invalidate_debts()


def delete_installment(inst: dict, delete_expense: bool = False) -> None:
    client = get_client()
    if delete_expense and inst.get("expense_id"):
        client.table("transactions").delete().eq("id", inst["expense_id"]).execute()
        _invalidate_all_tx()
    client.table("debt_installments").delete().eq("id", inst["id"]).execute()
    _invalidate_debts()
    # Recalcula o total da dívida (ou remove a dívida se ficou sem parcelas)
    remaining = [i for i in get_all_installments() if i["debt_id"] == inst["debt_id"]]
    if remaining:
        total = sum(float(i["amount"]) for i in remaining)
        client.table("debts").update({"total_amount": total}) \
            .eq("id", inst["debt_id"]).execute()
    else:
        client.table("debts").delete().eq("id", inst["debt_id"]).execute()
    _invalidate_debts()


def delete_debt(debt_id: int, delete_expenses: bool = False) -> None:
    client = get_client()
    if delete_expenses:
        ids = [i["expense_id"] for i in get_all_installments()
               if i["debt_id"] == debt_id and i.get("expense_id")]
        for eid in ids:
            client.table("transactions").delete().eq("id", eid).execute()
        if ids:
            _invalidate_all_tx()
    client.table("debts").delete().eq("id", debt_id).execute()
    _invalidate_debts()


def _ensure_month(year: int, month: int) -> dict:
    """Retorna o período (year, month), criando-o se ainda não existir."""
    from utils.helpers import month_name_from_num
    name = month_name_from_num(month, year)
    existing = get_month_by_name(name)
    if existing:
        return existing
    created = create_month(name, year, month)
    if created is None:
        raise RuntimeError(f"Falha ao criar o período {name}.")
    return created


def get_month_debt_totals(year: int, month: int) -> Dict[str, float]:
    """Parcelas não pagas com vencimento no mês, somadas por categoria."""
    debts_by_id = {d["id"]: d for d in get_debts()}
    totals: Dict[str, float] = {}
    for i in get_all_installments():
        if i.get("paid_at") or i["due_year"] != year or i["due_month"] != month:
            continue
        cat = debts_by_id.get(i["debt_id"], {}).get("category") or "Dívidas"
        totals[cat] = totals.get(cat, 0.0) + float(i["amount"])
    return totals


def get_month_debt_totals_for(month_id: int) -> Dict[str, float]:
    months  = get_months()
    current = next((m for m in months if m["id"] == month_id), None)
    if current is None:
        return {}
    return get_month_debt_totals(current["year"], current["month"])


def sync_debts_into_plan(month_id: int) -> bool:
    """Garante que o plano ativo do mês reflita as parcelas pendentes.

    Soma as parcelas não pagas do mês por categoria e faz upsert nos itens
    do plano com is_mandatory=true; remove itens obrigatórios cuja dívida
    sumiu. Retorna True se o plano foi alterado.
    """
    plan = get_plan(month_id)
    if not plan or plan.get("status") != "ativo":
        return False
    desired = get_month_debt_totals_for(month_id)
    items   = get_plan_items(plan["id"])

    client  = get_client()
    user_id = client.auth.get_user().user.id
    by_cat  = {i["category"]: i for i in items}
    changed = False

    for cat, total in desired.items():
        cur = by_cat.get(cat)
        if cur is None:
            client.table("monthly_plan_items").insert({
                "plan_id":          plan["id"],
                "user_id":          user_id,
                "category":         cat,
                "planned_amount":   total,
                "suggested_amount": total,
                "is_mandatory":     True,
            }).execute()
            changed = True
        elif (not cur.get("is_mandatory")
              or abs(float(cur["planned_amount"] or 0) - total) > 0.005):
            client.table("monthly_plan_items").update({
                "planned_amount":   total,
                "suggested_amount": total,
                "is_mandatory":     True,
            }).eq("id", cur["id"]).execute()
            changed = True

    for cat, item in by_cat.items():
        if item.get("is_mandatory") and cat not in desired:
            client.table("monthly_plan_items").delete() \
                .eq("id", item["id"]).execute()
            changed = True

    if changed:
        _plan_items_cache.pop(plan["id"], None)
    return changed


def get_debt_overview() -> dict:
    """Resumo: total em aberto, nº de atrasadas e comprometimento futuro (6 meses)."""
    from datetime import date
    insts = get_all_installments()
    total_aberto = 0.0
    n_atrasadas  = 0
    for i in insts:
        st = installment_status(i)
        if st != "paga":
            total_aberto += float(i["amount"])
        if st == "atrasada":
            n_atrasadas += 1

    today = date.today()
    future = []
    y, m = today.year, today.month
    for _ in range(6):
        total = sum(float(i["amount"]) for i in insts
                    if not i.get("paid_at")
                    and i["due_year"] == y and i["due_month"] == m)
        future.append({"year": y, "month": m, "total": total})
        m += 1
        if m > 12:
            m = 1
            y += 1
    return {
        "total_aberto": total_aberto,
        "n_atrasadas":  n_atrasadas,
        "future":       future,
    }


# ---------------------------------------------------------------------------
# Contas Fixas
# ---------------------------------------------------------------------------
# Igual Dívidas/Metas: marcar como paga é só um checklist — nunca cria
# lançamento nem mexe no saldo. As instâncias mensais usam due_year/
# due_month (calendário real), não o mês de cobrança do app — vencimento
# de conta é uma data real, não muda com o dia de corte da importação.

_fixed_bills_cache: Optional[List[dict]] = None
_fixed_bill_instances_cache: Optional[List[dict]] = None


def _invalidate_fixed_bills() -> None:
    global _fixed_bills_cache, _fixed_bill_instances_cache
    _fixed_bills_cache = None
    _fixed_bill_instances_cache = None


def get_fixed_bills() -> List[dict]:
    global _fixed_bills_cache
    if _fixed_bills_cache is None:
        resp = get_client().table("fixed_bills").select("*") \
            .order("created_at", desc=False).execute()
        _fixed_bills_cache = resp.data or []
    return list(_fixed_bills_cache)


def get_fixed_bill_instances() -> List[dict]:
    global _fixed_bill_instances_cache
    if _fixed_bill_instances_cache is None:
        resp = get_client().table("fixed_bill_instances").select("*").execute()
        _fixed_bill_instances_cache = resp.data or []
    return list(_fixed_bill_instances_cache)


def ensure_fixed_bill_instances(year: int, month: int) -> None:
    """Idempotente — garante que toda conta fixa ativa tenha uma instância
    nesse ano/mês REAL (calendário, não o mês de cobrança). Chamar sempre
    que a tela de Contas Fixas ou o Dashboard carregarem."""
    get_client().rpc("ensure_fixed_bill_instances", {"p_year": year, "p_month": month}).execute()
    _invalidate_fixed_bills()


def create_fixed_bill(name: str, amount: float, due_day: int,
                       category: str, payment_method: Optional[str]) -> int:
    resp = get_client().rpc("create_fixed_bill", {
        "p_name": name, "p_amount": amount, "p_due_day": due_day,
        "p_category": category, "p_payment_method": payment_method,
    }).execute()
    _invalidate_fixed_bills()
    return resp.data


def update_fixed_bill(bill_id: int, name: str, amount: float, due_day: int,
                       category: str, payment_method: Optional[str], active: bool) -> None:
    get_client().rpc("update_fixed_bill", {
        "p_bill_id": bill_id, "p_name": name, "p_amount": amount,
        "p_due_day": due_day, "p_category": category,
        "p_payment_method": payment_method, "p_active": active,
    }).execute()
    _invalidate_fixed_bills()


def delete_fixed_bill(bill_id: int) -> None:
    """Cascade apaga as instâncias — transações já criadas por pagamentos
    anteriores continuam existindo normalmente, só perdem o vínculo."""
    get_client().rpc("delete_fixed_bill", {"p_bill_id": bill_id}).execute()
    _invalidate_fixed_bills()


def update_fixed_bill_instance_amount(instance_id: int, amount: float) -> None:
    get_client().rpc("update_fixed_bill_instance_amount", {
        "p_instance_id": instance_id, "p_amount": amount,
    }).execute()
    _invalidate_fixed_bills()


def pay_fixed_bill_instance(instance_id: int) -> None:
    """Só marca a instância como paga — não lança gasto nem mexe no saldo."""
    get_client().rpc("pay_fixed_bill_instance", {"p_instance_id": instance_id}).execute()
    _invalidate_fixed_bills()


def undo_fixed_bill_payment(instance_id: int) -> None:
    get_client().rpc("undo_fixed_bill_payment", {"p_instance_id": instance_id}).execute()
    _invalidate_fixed_bills()


def get_pending_fixed_bills_total(year: int, month: int) -> float:
    resp = get_client().rpc("get_pending_fixed_bills_total", {"p_year": year, "p_month": month}).execute()
    return float(resp.data or 0)


def get_fixed_bill_watch_data(months: int = 2) -> dict:
    """Dados brutos pro Guru Financeiro cruzar contas fixas ativas com o
    extrato importado recente (detectar conta parada / assinatura sem
    conta fixa cadastrada) — a comparação de texto roda em _build_tips."""
    resp = get_client().rpc("get_fixed_bill_watch_data", {"p_months": months}).execute()
    return resp.data or {"bills": [], "transactions": []}


def get_balance_projection(month_id: int) -> Optional[dict]:
    """Simulação dia a dia (feita inteira no banco, migration 043) do saldo
    projetado até o fim do mês corrente — retorna None quando o mês não é
    o mês corrente de verdade, ou quando não acha nenhum dia em que o
    saldo cruzaria zero."""
    resp = get_client().rpc("get_balance_projection", {"p_month_id": month_id}).execute()
    return resp.data or None


# ---------------------------------------------------------------------------
# Calendário financeiro (migration 049) — visão unificada sobre contas
# fixas, dívidas, metas, fatura de cartão e previstos/renda planejada.
# ---------------------------------------------------------------------------

def get_calendar_events(start_date: date, end_date: date) -> List[dict]:
    """Todos os eventos com data dentro de [start_date, end_date] — contas
    fixas, dívidas, metas, fatura de cartão (fechada e em aberto),
    parcelas futuras de cartão e previstos/renda planejada. Pura leitura
    (migration 049, get_calendar_events) — nenhuma tabela nova."""
    resp = get_client().rpc("get_calendar_events", {
        "p_start": start_date.isoformat(), "p_end": end_date.isoformat(),
    }).execute()
    return resp.data or []


def mark_calendar_event_done(ref_table: str, ref_id: int, event_date: date,
                             raw_date: Optional[date] = None, amount: Optional[float] = None) -> None:
    """Despacha a ação de "marcar como feito" do Calendário pro RPC/fluxo
    que já existia antes dessa tela (ref_table vem de get_calendar_events).
    Entrada prevista do planejamento (plan_income_items) vira "Recebido"
    (migração 056): grava a data original + valor em plan_income_receipts
    e ela some da projeção — pra salário que cai dividido em vários Pix,
    que a regra automática não reconhece."""
    if ref_table == "plan_income_items":
        get_client().table("plan_income_receipts").upsert({
            "expected_date": (raw_date or event_date).isoformat(),
            "amount": float(amount or 0),
        }, on_conflict="user_id,expected_date,amount").execute()
    elif ref_table == "fixed_bill_instances":
        pay_fixed_bill_instance(ref_id)
    elif ref_table == "fixed_bills":
        # Conta fixa projetada (mês sem instância ainda): cria a instância
        # do mês e paga ela.
        ensure_fixed_bill_instances(event_date.year, event_date.month)
        resp = get_client().table("fixed_bill_instances").select("id") \
            .eq("bill_id", ref_id).eq("due_year", event_date.year) \
            .eq("due_month", event_date.month).execute()
        if resp.data:
            pay_fixed_bill_instance(resp.data[0]["id"])
    elif ref_table == "debt_installments":
        pay_installment({"id": ref_id})
    elif ref_table == "goal_installments":
        get_client().rpc("contribute_goal_installment", {"p_inst_id": ref_id}).execute()
    elif ref_table == "credit_cards":
        month = _ensure_month(event_date.year, event_date.month)
        pay_card_bill(ref_id, month["id"])
    elif ref_table == "transactions":
        month = _ensure_month(event_date.year, event_date.month)
        get_client().table("transactions").update({"is_expectation": False}).eq("id", ref_id).execute()
        _invalidate(month["id"])


def get_livre_para_gastar(horizon_days: int = 45, extra_amount: float = 0.0,
                          extra_date: Optional[date] = None) -> Optional[dict]:
    """Card "Livre para gastar" (migration 051): saldo real de hoje
    simulado dia a dia pelos próximos horizon_days sobre
    get_calendar_events — livre = menor saldo do período, limite_dia =
    menor saldo(t)/t. None se o usuário ainda não tem nenhum mês.
    extra_amount/extra_date (053): simula uma saída hipotética ("e se eu
    gastar R$ X?") sem gravar nada."""
    params: dict = {"p_horizon_days": horizon_days}
    if extra_amount > 0:
        params["p_extra_amount"] = extra_amount
        params["p_extra_date"] = extra_date.isoformat() if extra_date else None
    resp = get_client().rpc("get_livre_para_gastar", params).execute()
    return resp.data or None


# ---------------------------------------------------------------------------
# Benefícios (VR / VA)
# ---------------------------------------------------------------------------

_benefits_cache: Optional[List[dict]] = None


def _invalidate_benefits() -> None:
    global _benefits_cache
    _benefits_cache = None


def get_benefits(include_archived: bool = False) -> List[dict]:
    global _benefits_cache
    if _benefits_cache is None:
        resp = get_client().table("benefit_cards").select("*") \
            .order("created_at", desc=False).execute()
        _benefits_cache = resp.data or []
    if include_archived:
        return list(_benefits_cache)
    return [b for b in _benefits_cache if not b.get("archived_at")]


def get_benefit_by_id(benefit_id: int) -> Optional[dict]:
    return next((b for b in get_benefits(include_archived=True)
                 if b["id"] == benefit_id), None)


def _clamp_day(year: int, month: int, day: int) -> int:
    import calendar
    return min(day, calendar.monthrange(year, month)[1])


def _renewal_date(year: int, month: int, renewal_day: int):
    from datetime import date
    return date(year, month, _clamp_day(year, month, renewal_day))


def _last_occurrence(renewal_day: int, ref):
    """Data de renovação mais recente <= ref (dia ajustado p/ meses curtos)."""
    d = _renewal_date(ref.year, ref.month, renewal_day)
    if d <= ref:
        return d
    if ref.month == 1:
        y, m = ref.year - 1, 12
    else:
        y, m = ref.year, ref.month - 1
    return _renewal_date(y, m, renewal_day)


def days_until_renewal(benefit: dict) -> int:
    from datetime import date
    today = date.today()
    d = _renewal_date(today.year, today.month, benefit["renewal_day"])
    if d <= today:
        if today.month == 12:
            y, m = today.year + 1, 1
        else:
            y, m = today.year, today.month + 1
        d = _renewal_date(y, m, benefit["renewal_day"])
    return (d - today).days


def create_benefit(name: str, benefit_type: str, balance: float,
                   renewal_day: int, recharge_amount: float,
                   recharge_mode: str, color: str) -> dict:
    """Cria o benefício. O saldo inicial NÃO gera registro de renovação.

    last_renewal é fixado na última renovação já ocorrida, para que a próxima
    abertura do app não dispare uma renovação retroativa sobre o saldo inicial.
    """
    from datetime import date
    client  = get_client()
    user_id = client.auth.get_user().user.id
    last = _last_occurrence(renewal_day, date.today()).isoformat()
    resp = client.table("benefit_cards").insert({
        "user_id":         user_id,
        "name":            name,
        "benefit_type":    benefit_type,
        "balance":         balance,
        "renewal_day":     renewal_day,
        "recharge_amount": recharge_amount,
        "recharge_mode":   recharge_mode,
        "color":           color,
        "last_renewal":    last,
    }).execute()
    _invalidate_benefits()
    return resp.data[0]


def update_benefit(benefit_id: int, name: str, benefit_type: str,
                   renewal_day: int, recharge_amount: float,
                   recharge_mode: str, color: str) -> None:
    """Edita o benefício. Mudanças de recarga/dia valem a partir da próxima
    renovação (sem efeito retroativo). O saldo não é alterado aqui."""
    get_client().table("benefit_cards").update({
        "name":            name,
        "benefit_type":    benefit_type,
        "renewal_day":     renewal_day,
        "recharge_amount": recharge_amount,
        "recharge_mode":   recharge_mode,
        "color":           color,
    }).eq("id", benefit_id).execute()
    _invalidate_benefits()


def set_benefit_balance(benefit_id: int, balance: float) -> None:
    """Ajuste manual de saldo (correção)."""
    get_client().table("benefit_cards").update(
        {"balance": balance}).eq("id", benefit_id).execute()
    _invalidate_benefits()


def archive_benefit(benefit_id: int) -> None:
    """Exclusão = arquivamento: some da lista mas mantém os gastos vinculados."""
    from datetime import datetime, timezone
    get_client().table("benefit_cards").update({
        "archived_at": datetime.now(timezone.utc).isoformat(),
    }).eq("id", benefit_id).execute()
    _invalidate_benefits()


def get_benefit_renewals(benefit_id: int) -> List[dict]:
    resp = get_client().table("benefit_renewals").select("*") \
        .eq("benefit_id", benefit_id) \
        .order("renewed_at", desc=True).execute()
    return resp.data or []


def _adjust_benefit_balance(benefit_id: int, delta: float) -> None:
    """delta < 0 debita (gasto); delta > 0 credita (estorno)."""
    b = get_benefit_by_id(benefit_id)
    if b is None:
        return
    new_balance = float(b["balance"] or 0) + delta
    get_client().table("benefit_cards").update(
        {"balance": new_balance}).eq("id", benefit_id).execute()
    _invalidate_benefits()


def apply_due_renewals(benefit: dict) -> List[dict]:
    """Aplica todas as renovações pendentes entre last_renewal e hoje.

    Modo 'acumula': saldo += recarga a cada renovação.
    Modo 'zera':    saldo = recarga a cada renovação (na prática só a última
                    muda o saldo, mas todas são registradas no histórico).
    Retorna a lista de renovações aplicadas (para feedback na UI).
    """
    from datetime import date
    raw = benefit.get("last_renewal")
    if not raw:
        return []
    last = date.fromisoformat(str(raw)[:10])
    today = date.today()
    recharge = float(benefit.get("recharge_amount") or 0)
    mode     = benefit.get("recharge_mode") or "acumula"
    balance  = float(benefit.get("balance") or 0)

    client  = get_client()
    user_id = client.auth.get_user().user.id

    applied   = []
    rows       = []
    y, m = last.year, last.month
    while True:
        if m == 12:
            y, m = y + 1, 1
        else:
            m += 1
        nxt = _renewal_date(y, m, benefit["renewal_day"])
        if nxt > today:
            break
        before  = balance
        balance = recharge if mode == "zera" else balance + recharge
        rows.append({
            "benefit_id":     benefit["id"],
            "user_id":        user_id,
            "renewed_at":     nxt.isoformat(),
            "amount":         recharge,
            "balance_before": before,
            "balance_after":  balance,
        })
        applied.append({"date": nxt, "amount": recharge,
                        "balance_after": balance})
        last = nxt

    if rows:
        client.table("benefit_renewals").insert(rows).execute()
        client.table("benefit_cards").update({
            "balance":      balance,
            "last_renewal": last.isoformat(),
        }).eq("id", benefit["id"]).execute()
        _invalidate_benefits()
    return applied


def apply_all_due_renewals() -> List[dict]:
    """Roda na abertura do app. Retorna resumo p/ feedback:
    [{"name", "benefit_type", "total", "count", "balance_after"}]."""
    summary = []
    for b in get_benefits():
        applied = apply_due_renewals(b)
        if applied:
            summary.append({
                "name":          b["name"],
                "benefit_type":  b["benefit_type"],
                "total":         sum(a["amount"] for a in applied),
                "count":         len(applied),
                "balance_after": applied[-1]["balance_after"],
            })
    return summary


_EXPORT_TYPE_LABELS = {
    "entrada_fixa":     "Entrada Fixa",
    "entrada_variavel": "Entrada Variável",
    "saida_fixa":       "Saída Fixa",
    "saida_variavel":   "Saída Variável",
    "investimento":     "Investimento",
}


def export_month_xlsx(month_id: int, month_name: str):
    """Monta um Workbook (openpyxl) formatado com os lançamentos do mês —
    cabeçalho destacado, valores como número (não texto), entradas em verde
    e saídas em vermelho, data real de pagamento e uma linha de totais no
    fim. O chamador só precisa dar wb.save(caminho)."""
    from datetime import datetime as _dt
    from openpyxl import Workbook
    from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
    from openpyxl.utils import get_column_letter
    from utils.helpers import PAYMENT_METHODS

    GREEN = "1F8A5B"
    RED   = "C0392B"
    HEADER_BG = "1F2937"

    wb = Workbook()
    ws = wb.active
    ws.title = (month_name or "Lançamentos")[:31]

    headers = ["Tipo", "Descrição", "Categoria", "Forma de Pagamento", "Valor", "Data", "Previsto"]
    ws.append(headers)
    header_font = Font(bold=True, color="FFFFFF", size=11)
    header_fill = PatternFill("solid", fgColor=HEADER_BG)
    for col in range(1, len(headers) + 1):
        cell = ws.cell(row=1, column=col)
        cell.font = header_font
        cell.fill = header_fill
        cell.alignment = Alignment(horizontal="center", vertical="center")
    ws.freeze_panes = "A2"
    ws.auto_filter.ref = f"A1:{get_column_letter(len(headers))}1"

    thin = Side(style="thin", color="DDDDDD")
    border = Border(left=thin, right=thin, top=thin, bottom=thin)

    rows = get_transactions(month_id)
    total_entradas = 0.0
    total_saidas   = 0.0
    r_idx = 2
    for r in rows:
        is_income = r["type"] in ("entrada_fixa", "entrada_variavel")
        amount = float(r["amount"] or 0)
        raw_date = r.get("payment_date") or r.get("created_at")
        try:
            data_val = _dt.fromisoformat(str(raw_date)[:19]).date() if raw_date else None
        except ValueError:
            data_val = None

        values = [
            _EXPORT_TYPE_LABELS.get(r["type"], r["type"]),
            r["description"],
            r["category"] or "Outros",
            PAYMENT_METHODS.get(r.get("payment_method"), "") if r.get("payment_method") else "",
            amount,
            data_val,
            "Sim" if r.get("is_expectation") else "Não",
        ]
        for c, val in enumerate(values, start=1):
            cell = ws.cell(row=r_idx, column=c, value=val)
            cell.border = border
            if c == 5:
                cell.number_format = '"R$" #,##0.00'
                cell.font = Font(color=GREEN if is_income else RED, bold=True)
            elif c == 6 and data_val:
                cell.number_format = "DD/MM/YYYY"

        if not r.get("is_expectation"):
            if is_income:
                total_entradas += amount
            else:
                total_saidas += amount
        r_idx += 1

    # ── Linha de totais ─────────────────────────────────────────────────
    r_idx += 1
    for label, value, color in (
        ("Total Entradas", total_entradas, GREEN),
        ("Total Saídas",   total_saidas,   RED),
        ("Saldo",          total_entradas - total_saidas, None),
    ):
        ws.cell(row=r_idx, column=1, value=label).font = Font(bold=True)
        cell = ws.cell(row=r_idx, column=5, value=value)
        cell.number_format = '"R$" #,##0.00'
        cell.font = Font(bold=True, color=color or ("1F2937"))
        r_idx += 1

    widths = [16, 38, 18, 18, 14, 12, 10]
    for i, w in enumerate(widths, start=1):
        ws.column_dimensions[get_column_letter(i)].width = w

    return wb


# ---------------------------------------------------------------------------
# Configuração do Dashboard (cards habilitados/ordem) — sincronizada com
# o site via user_settings.dashboard_cards. Ao contrário do tema, não
# precisa de cache local: o Dashboard só existe depois do login.
# ---------------------------------------------------------------------------

def get_dashboard_cards() -> Optional[list]:
    """Lista ordenada de {"id": ..., "enabled": ...}, ou None se o usuário
    nunca customizou (o chamador usa o catálogo padrão nesse caso)."""
    resp = get_client().table("user_settings").select("dashboard_cards").execute()
    if not resp.data:
        return None
    return resp.data[0].get("dashboard_cards")


def save_dashboard_cards(config: list) -> None:
    client  = get_client()
    user_id = client.auth.get_user().user.id
    existing = client.table("user_settings").select("user_id").eq("user_id", user_id).execute()
    if existing.data:
        client.table("user_settings").update({"dashboard_cards": config}).eq("user_id", user_id).execute()
    else:
        client.table("user_settings").insert({"user_id": user_id, "dashboard_cards": config}).execute()


# ---------------------------------------------------------------------------
# Dia de corte da importação de extrato (config do usuário — mesma tabela
# user_settings, sincronizada com o site). Lançamentos a partir desse dia do
# mês contam pro mês seguinte. Padrão 1 (sem deslocamento) se o usuário
# nunca configurou, ou se a migration 018 ainda não rodou no Supabase.
# ---------------------------------------------------------------------------

def get_import_rules() -> List[dict]:
    """Regras de categoria da importação (migração 058), da mais nova à mais antiga."""
    resp = get_client().table("import_rules").select("id,keywords,amount,category,group_name") \
        .order("id", desc=True).execute()
    return resp.data or []


def save_import_rule(keywords: str, amount: Optional[float], category: str,
                     group_name: Optional[str] = None, rule_id: Optional[int] = None) -> None:
    """Com rule_id, atualiza a regra existente; sem ele, cria."""
    row   = {"keywords": keywords, "amount": amount, "category": category, "group_name": group_name}
    table = get_client().table("import_rules")
    if rule_id is None:
        table.insert(row).execute()
    else:
        table.update(row).eq("id", rule_id).execute()


def delete_import_rule(rule_id: int) -> None:
    get_client().table("import_rules").delete().eq("id", rule_id).execute()


def search_transactions(query: str) -> List[dict]:
    """Busca por palavras em todos os meses (RPC da migração 058). Pagina
    porque a API devolve no máximo 1000 linhas por chamada."""
    page_size, rows = 1000, []
    while True:
        resp = get_client().rpc("search_transactions", {
            "p_query": query, "p_limit": page_size, "p_offset": len(rows),
        }).execute()
        page = resp.data or []
        rows += page
        if len(page) < page_size:
            return rows


def get_import_cutoff_day() -> int:
    from utils.helpers import DEFAULT_IMPORT_CUTOFF_DAY
    try:
        resp = get_client().table("user_settings").select("import_cutoff_day").execute()
    except Exception:
        return DEFAULT_IMPORT_CUTOFF_DAY
    if not resp.data or resp.data[0].get("import_cutoff_day") is None:
        return DEFAULT_IMPORT_CUTOFF_DAY
    return resp.data[0]["import_cutoff_day"]


def save_import_cutoff_day(day: int) -> int:
    """Salva o dia de corte e recalcula o mês dos lançamentos importados
    que ficaram desalinhados com a regra nova. Retorna quantos lançamentos
    foram movidos."""
    client  = get_client()
    user_id = client.auth.get_user().user.id
    existing = client.table("user_settings").select("user_id").eq("user_id", user_id).execute()
    if existing.data:
        client.table("user_settings").update({"import_cutoff_day": day}).eq("user_id", user_id).execute()
    else:
        client.table("user_settings").insert({"user_id": user_id, "import_cutoff_day": day}).execute()

    resp  = client.rpc("recompute_cutoff_months", {"p_cutoff_day": day}).execute()
    moved = resp.data or 0
    clear_cache()
    return moved
