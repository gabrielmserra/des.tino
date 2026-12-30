"""Importação de extrato/fatura bancária (Banco Inter: OFX, CSV, PDF —
Bradesco: CSV, PDF)."""
import threading
import difflib
from datetime import date
from tkinter import filedialog
from typing import Callable, List, Optional

import customtkinter as ctk

import database as db
import ui.theme as T
from ui.theme import F
from utils.helpers import CATEGORIES, PAYMENT_METHODS, format_currency, format_date_br
from parsers.base import NormalizedRow
from parsers.registry import detect_parser
from utils.import_rules import find_rule

_METHOD_LABELS = list(PAYMENT_METHODS.values())
_LABEL_TO_METHOD_KEY = {v: k for k, v in PAYMENT_METHODS.items()}


class _Candidate:
    """Uma linha candidata na tela de revisão, com o estado dos widgets."""
    def __init__(self, row: NormalizedRow):
        self.row = row
        self.include_var: Optional[ctk.BooleanVar] = None
        self.desc_var:    Optional[ctk.StringVar]  = None
        self.cat_var:     Optional[ctk.StringVar]  = None
        self.method_var:  Optional[ctk.StringVar]  = None
        self.month_id:    Optional[int] = None
        self.month_name:  str = ""
        self.dup_label:   str = ""
        # Pendência do Calendário que esta saída parece estar pagando (só
        # sugestão — o usuário confirma em settle_var). Ver utils/pending_match.py.
        self.pending:     Optional[dict] = None
        self.settle_var:  Optional[ctk.BooleanVar] = None
        # Categoria sem nenhuma regra, e a última escolhida pelo app: se
        # cat_var ainda é igual a auto_cat, o usuário não mexeu e uma regra
        # nova pode trocá-la.
        self.base_cat:    str = ("Receita" if row.direction == "entrada" and not row.is_investment_like
                                 else row.suggested_category)
        self.auto_cat:    str = self.base_cat
        self.rule_label:  str = ""
        self.info_lbl:    Optional[ctk.CTkLabel] = None
        self.info_text:   str = ""

    def apply_rules(self, rules: List[dict]) -> None:
        """Regras do usuário valem só pra saídas; aporte/resgate mantém
        Investimentos."""
        if self.row.direction != "saida" or self.row.is_investment_like:
            return
        rule      = find_rule(rules, self.row.description, self.row.amount)
        untouched = self.cat_var is None or self.cat_var.get() == self.auto_cat
        self.auto_cat   = rule["category"] if rule else self.base_cat
        self.rule_label = rule["keywords"] if rule else ""
        if self.cat_var is not None and untouched:
            self.cat_var.set(self.auto_cat)
        self.update_info()

    def update_info(self) -> None:
        if self.info_lbl is None:
            return
        text = self.info_text
        if self.rule_label and self.cat_var.get() == self.auto_cat:
            text += f"  •  regra: {self.rule_label}"
        self.info_lbl.configure(text=text)

    @property
    def is_credit_card_charge(self) -> bool:
        return self.row.is_credit_card_charge


class ImportTab(ctk.CTkFrame):
    def __init__(self, parent, on_change: Callable, on_months_changed: Callable = None):
        super().__init__(parent, fg_color=T.BG, corner_radius=0)
        self.on_change          = on_change
        self.on_months_changed  = on_months_changed or (lambda: None)
        self._candidates: List[_Candidate] = []
        self._busy = False
        self._cards: List[dict] = []
        self._card_name_to_id: dict = {}
        self.grid_columnconfigure(0, weight=1)
        self.grid_rowconfigure(2, weight=1)
        self._build()

    # ------------------------------------------------------------------
    def _build(self) -> None:
        header = ctk.CTkFrame(self, fg_color="transparent")
        header.grid(row=0, column=0, sticky="ew", padx=28, pady=(24, 0))
        header.grid_columnconfigure(0, weight=1)
        ctk.CTkLabel(header, text="Importar Extrato",
                     font=F(26, "bold"), text_color=T.TEXT, anchor="w").grid(
            row=0, column=0, sticky="w")
        ctk.CTkLabel(header, text="Banco Inter (.ofx, .csv, .pdf — ou fatura do cartão em .csv) "
                                   "ou Bradesco (.csv, .pdf) — extrato da conta corrente",
                     font=F(12), text_color=T.MUTED, anchor="w").grid(
            row=1, column=0, sticky="w", pady=(2, 0))

        pick = ctk.CTkFrame(self, fg_color=T.CARD, corner_radius=14,
                            border_width=1, border_color=T.BORDER)
        pick.grid(row=1, column=0, sticky="ew", padx=28, pady=(16, 0))
        pick_inner = ctk.CTkFrame(pick, fg_color="transparent")
        pick_inner.pack(fill="x", padx=20, pady=16)
        ctk.CTkButton(
            pick_inner, text="📄  Escolher arquivo", command=self._pick_file,
            height=38, corner_radius=8,
            fg_color=T.BLUE, hover_color=T.BLUE_HOVER,
            text_color="#ffffff", font=F(13, "bold"),
        ).pack(side="left")
        self._file_lbl = ctk.CTkLabel(
            pick_inner, text="Nenhum arquivo selecionado.",
            font=F(12), text_color=T.MUTED, anchor="w")
        self._file_lbl.pack(side="left", padx=(12, 0))
        ctk.CTkButton(
            pick_inner, text="Regras de categoria", command=self._open_rules,
            height=38, width=160, corner_radius=8,
            fg_color=T.CARD2, hover_color=T.BORDER_L,
            border_width=1, border_color=T.BORDER_L,
            text_color=T.TEXT, font=F(12, "bold"),
        ).pack(side="right")

        # Só aparece quando o arquivo importado é uma fatura de cartão de
        # crédito (todas as linhas precisam de um cartão vinculado).
        self._card_picker_frame = ctk.CTkFrame(pick, fg_color="transparent")
        self._card_picker_frame.pack(fill="x", padx=20, pady=(0, 16))
        self._card_picker_frame.pack_forget()
        ctk.CTkLabel(self._card_picker_frame, text="Cartão de crédito da fatura:",
                     font=F(12, "bold"), text_color=T.TEXT).pack(side="left", padx=(0, 8))
        self._card_var = ctk.StringVar(value="")
        self._card_combo = ctk.CTkComboBox(
            self._card_picker_frame, values=[""], variable=self._card_var,
            command=lambda _=None: self._render_candidates(),
            width=200, fg_color=T.CARD2, border_color=T.BORDER_L, text_color=T.TEXT,
            button_color=T.BORDER_L, dropdown_fg_color=T.CARD2, dropdown_text_color=T.TEXT,
            corner_radius=8, state="readonly",
        )
        self._card_combo.pack(side="left")

        self._status_lbl = ctk.CTkLabel(
            self, text="", font=F(12), text_color=T.RED, anchor="w")
        self._status_lbl.grid(row=1, column=0, sticky="sw", padx=28, pady=(0, 0))

        # ── Tabela de revisão ────────────────────────────────────────
        table_wrap = ctk.CTkFrame(self, fg_color=T.CARD, corner_radius=14,
                                  border_width=1, border_color=T.BORDER)
        table_wrap.grid(row=2, column=0, sticky="nsew", padx=28, pady=(16, 0))
        table_wrap.grid_columnconfigure(0, weight=1)
        table_wrap.grid_rowconfigure(1, weight=1)

        top = ctk.CTkFrame(table_wrap, fg_color="transparent")
        top.grid(row=0, column=0, sticky="ew", padx=16, pady=(14, 6))
        top.grid_columnconfigure(0, weight=1)
        self._count_lbl = ctk.CTkLabel(
            top, text="Selecione um arquivo para começar.",
            font=F(13, "bold"), text_color=T.TEXT, anchor="w")
        self._count_lbl.grid(row=0, column=0, sticky="w")
        self._confirm_btn = ctk.CTkButton(
            top, text="Confirmar importação", command=self._confirm,
            height=34, corner_radius=8,
            fg_color=T.GREEN, hover_color=T.BLUE_HOVER,
            text_color="#ffffff", font=F(12, "bold"), state="disabled",
        )
        self._confirm_btn.grid(row=0, column=1, sticky="e")

        self._rows_list = ctk.CTkScrollableFrame(
            table_wrap, fg_color="transparent",
            scrollbar_button_color=T.BORDER,
            scrollbar_button_hover_color=T.MUTED,
        )
        self._rows_list.grid(row=1, column=0, sticky="nsew", padx=8, pady=(0, 14))
        self._rows_list.grid_columnconfigure(0, weight=1)

    # ------------------------------------------------------------------
    def _open_rules(self) -> None:
        from ui.import_rules_dialog import ImportRulesDialog
        ImportRulesDialog(self.winfo_toplevel(), on_change=self._reapply_rules)

    def _reapply_rules(self, rules: List[dict]) -> None:
        for cand in self._candidates:
            cand.apply_rules(rules)

    # ------------------------------------------------------------------
    def _pick_file(self) -> None:
        path = filedialog.askopenfilename(
            title="Selecionar extrato",
            filetypes=[
                ("Extrato bancário", "*.ofx *.csv *.pdf"),
                ("Todos os arquivos", "*.*"),
            ],
        )
        if not path:
            return
        filename = path.rsplit("/", 1)[-1].rsplit("\\", 1)[-1]
        self._file_lbl.configure(text=filename)
        self._status_lbl.configure(text="")
        self._set_busy(True)

        def _work():
            try:
                with open(path, "rb") as f:
                    data = f.read()
                parser = detect_parser(data, filename)
                if parser is None:
                    self.after(0, lambda: self._show_error(
                        "Formato não reconhecido. Verifique se é um extrato do Banco Inter "
                        "(.ofx, .csv ou .pdf) ou do Bradesco (.csv ou .pdf)."))
                    return
                rows = parser.parse(data)
                if not rows:
                    self.after(0, lambda: self._show_error(
                        "Nenhum lançamento encontrado nesse arquivo."))
                    return
                cards = db.get_cards() if any(r.is_credit_card_charge for r in rows) else []
                # Falha nas regras não bloqueia a importação, só avisa.
                try:
                    rules = db.get_import_rules()
                except Exception:
                    rules = []
                    self.after(0, lambda: self._show_error(
                        "Não foi possível carregar suas regras de categoria. "
                        "Confira as categorias antes de confirmar."))
                self.after(0, lambda: self._load_candidates(rows, cards, rules))
            except Exception as e:
                msg = str(e)[:200]
                self.after(0, lambda: self._show_error(f"Erro ao ler o arquivo: {msg}"))
            finally:
                self.after(0, lambda: self._set_busy(False))

        threading.Thread(target=_work, daemon=True).start()

    def _set_busy(self, busy: bool) -> None:
        self._busy = busy

    def _show_error(self, msg: str) -> None:
        self._status_lbl.configure(text=f"⚠  {msg}")

    # ------------------------------------------------------------------
    def _load_candidates(self, rows: List[NormalizedRow], cards: Optional[List[dict]] = None,
                         rules: Optional[List[dict]] = None) -> None:
        from utils.helpers import month_name_from_num, billing_month

        needs_card = any(r.is_credit_card_charge for r in rows)
        self._cards = cards or []
        self._card_name_to_id = {c["name"]: c["id"] for c in self._cards}
        if needs_card:
            if not self._cards:
                self._show_error("Fatura de cartão precisa de pelo menos um cartão de crédito cadastrado.")
                self._card_picker_frame.pack_forget()
                return
            names = list(self._card_name_to_id.keys())
            self._card_combo.configure(values=names)
            if self._card_var.get() not in names:
                self._card_var.set(names[0])
            self._card_picker_frame.pack(fill="x", padx=20, pady=(0, 16))
        else:
            self._card_picker_frame.pack_forget()

        # Agrupa por (ano, mês) de cobrança e garante que cada mês exista.
        # Lançamentos a partir do dia de corte (configurável em Configurações,
        # 24 por padrão) contam pro mês seguinte.
        cutoff_day = db.get_import_cutoff_day()
        existing_months = {m["name"]: m for m in db.get_months()}
        needed = sorted({billing_month(r.date.year, r.date.month, r.date.day, cutoff_day) for r in rows})
        created_any = False
        for year, month in needed:
            name = month_name_from_num(month, year)
            if name not in existing_months:
                m = db._ensure_month(year, month)
                existing_months[name] = m
                created_any = True
        if created_any and self.on_months_changed:
            self.on_months_changed()

        # Cache de transações existentes por mês, pra detecção de duplicata.
        tx_cache: dict = {}

        self._candidates = []
        for r in rows:
            by_year, by_month = billing_month(r.date.year, r.date.month, r.date.day, cutoff_day)
            name  = month_name_from_num(by_month, by_year)
            month = existing_months.get(name)
            cand  = _Candidate(r)
            cand.apply_rules(rules or [])
            cand.month_id   = month["id"] if month else None
            cand.month_name = name

            if cand.month_id is not None:
                if cand.month_id not in tx_cache:
                    tx_cache[cand.month_id] = db.get_transactions(cand.month_id)
                cand.dup_label = _find_duplicate(r, tx_cache[cand.month_id])

            self._candidates.append(cand)

        # Mais recente primeiro.
        self._candidates.sort(key=lambda c: c.row.date, reverse=True)
        _suggest_pending(self._candidates)

        self._render_candidates()

    def _render_candidates(self) -> None:
        for w in self._rows_list.winfo_children():
            w.destroy()

        for cand in self._candidates:
            self._make_row(cand)

        self._update_count()
        self._confirm_btn.configure(state="normal" if self._candidates else "disabled")

    def _make_row(self, cand: _Candidate) -> None:
        r = cand.row
        # Aporte/resgate também vem marcado por padrão — a importação só lê
        # entradas/saídas/saldo, nunca mexe na aba Investimentos por conta
        # própria, então não há risco de contar em dobro.
        default_include = not cand.dup_label

        row = ctk.CTkFrame(self._rows_list, fg_color=T.CARD2, corner_radius=10)
        row.pack(fill="x", pady=(0, 6), padx=6)
        row.grid_columnconfigure(1, weight=1)

        cand.include_var = ctk.BooleanVar(value=default_include)
        ctk.CTkCheckBox(
            row, text="", variable=cand.include_var, width=20,
            command=self._update_count,
        ).grid(row=0, column=0, rowspan=2, padx=(10, 6), pady=10)

        cand.desc_var = ctk.StringVar(value=r.description)
        ctk.CTkEntry(
            row, textvariable=cand.desc_var,
            fg_color=T.CARD, border_color=T.BORDER_L, text_color=T.TEXT, corner_radius=6,
        ).grid(row=0, column=1, sticky="ew", padx=(0, 8), pady=(10, 2))

        info_bits = [format_date_br(r.date), cand.month_name,
                     ("+ " if r.direction == "entrada" else "− ") + format_currency(r.amount)]
        if cand.dup_label:
            info_bits.append(f"⚠ possível duplicata: {cand.dup_label}")
        if r.is_investment_like:
            info_bits.append("💡 parece ser investimento (aporte/resgate)")
        info_color = T.GOLD if (cand.dup_label or r.is_investment_like) else T.MUTED
        cand.info_text = "  •  ".join(info_bits)
        cand.info_lbl  = ctk.CTkLabel(row, text="", font=F(11), text_color=info_color, anchor="w")
        cand.info_lbl.grid(row=1, column=1, sticky="ew", padx=(0, 8), pady=(0, 8))

        if cand.pending:
            p = cand.pending
            when = ("vencida" if p["status"] == "overdue"
                    else f"vence {format_date_br(date.fromisoformat(str(p['event_date'])[:10]))}")
            kind = _PENDING_SOURCE_LABEL.get(p["source"], "pendência")
            cand.settle_var = ctk.BooleanVar(value=True)
            ctk.CTkCheckBox(
                row, variable=cand.settle_var, font=F(11, "bold"), text_color=T.GREEN,
                text=("Confirmar o previsto (sem duplicar): " if p["ref_table"] == "transactions"
                      else "Baixar também: ") + f"{p['label']} ({kind}, "
                     f"{format_currency(float(p['amount']))}, {when})",
                checkbox_width=16, checkbox_height=16,
            ).grid(row=2, column=1, sticky="w", padx=(0, 8), pady=(0, 8))

        cand.cat_var = ctk.StringVar(value=cand.auto_cat)
        cand.update_info()
        ctk.CTkComboBox(
            row, values=sorted(set(CATEGORIES + ["Investimentos", "Receita"])), variable=cand.cat_var,
            command=lambda _=None: cand.update_info(),
            width=150, fg_color=T.CARD, border_color=T.BORDER_L, text_color=T.TEXT,
            button_color=T.BORDER_L, dropdown_fg_color=T.CARD, dropdown_text_color=T.TEXT,
            corner_radius=6,
        ).grid(row=0, column=2, rowspan=2, padx=(0, 6), pady=10)

        cand.method_var = ctk.StringVar(value=PAYMENT_METHODS.get(r.suggested_payment_method, "Outro"))
        if cand.is_credit_card_charge:
            # Fatura de cartão: forma de pagamento é sempre "Crédito", fixa
            # (o cartão em si é escolhido uma vez pra toda a fatura, acima).
            ctk.CTkLabel(
                row, text="💳 Crédito", font=F(11, "bold"), text_color=T.MUTED,
            ).grid(row=0, column=3, rowspan=2, padx=(0, 10), pady=10)
        else:
            ctk.CTkComboBox(
                row, values=_METHOD_LABELS, variable=cand.method_var,
                width=130, fg_color=T.CARD, border_color=T.BORDER_L, text_color=T.TEXT,
                button_color=T.BORDER_L, dropdown_fg_color=T.CARD, dropdown_text_color=T.TEXT,
                corner_radius=6,
            ).grid(row=0, column=3, rowspan=2, padx=(0, 10), pady=10)

    def _update_count(self) -> None:
        n_total = len(self._candidates)
        n_sel   = sum(1 for c in self._candidates if c.include_var and c.include_var.get())
        self._count_lbl.configure(text=f"{n_sel} de {n_total} selecionado(s)")
        self._confirm_btn.configure(
            text=f"Confirmar importação ({n_sel})",
            state="normal" if n_sel > 0 else "disabled",
        )

    # ------------------------------------------------------------------
    def _confirm(self) -> None:
        if self._busy:
            return
        selected = [c for c in self._candidates if c.include_var and c.include_var.get()]
        if not selected:
            return

        selected_card_id = self._card_name_to_id.get(self._card_var.get())

        rows_payload = []
        absorb = []   # (id do previsto, payload) — linha que casou com um PREVISTO
        to_settle = []
        for c in selected:
            if c.month_id is None:
                continue
            settle = c.pending and c.settle_var is not None and c.settle_var.get()
            tx_type = "entrada_variavel" if c.row.direction == "entrada" else "saida_variavel"
            if c.is_credit_card_charge:
                method_key = "credito"
                card_id = selected_card_id
            else:
                method_key = _LABEL_TO_METHOD_KEY.get(c.method_var.get(), "outro")
                card_id = None
            payload = {
                "month_id":       c.month_id,
                "type":           tx_type,
                "description":    c.desc_var.get().strip() or c.row.description,
                "amount":         c.row.amount,
                "category":       c.cat_var.get() or "Outros",
                "payment_method": method_key,
                "payment_date":   c.row.date,
                "payment_time":   c.row.time,
                "card_id":        card_id,
                "import_raw":     c.row.description,
                "is_investment_movement": c.row.is_investment_like,
            }
            # Previsto casado (ex.: parcela de cartão prevista): confirma o
            # previsto com os dados reais da linha, em vez de criar um
            # lançamento novo — senão contaria em dobro.
            if settle and c.pending["ref_table"] == "transactions":
                absorb.append((c.pending["ref_id"], payload))
            else:
                rows_payload.append(payload)
                if settle:
                    to_settle.append(c.pending)

        self._confirm_btn.configure(state="disabled", text="Importando…")

        def _work():
            try:
                db.import_transactions_bulk(rows_payload)
                # Baixa as pendências confirmadas — depois do import, e uma
                # falha aqui não desfaz os lançamentos já importados.
                errors = 0
                for tx_id, payload in absorb:
                    try:
                        db.absorb_expectation(tx_id, payload)
                    except Exception:
                        errors += 1
                for p in to_settle:
                    try:
                        db.mark_calendar_event_done(
                            p["ref_table"], p["ref_id"], date.fromisoformat(str(p["event_date"])[:10]))
                    except Exception:
                        errors += 1
                if errors:
                    self.after(0, lambda: self._show_error(
                        f"{errors} pendência(s) não puderam ser baixadas — marque \"Feito\" no Calendário."))
                self.after(0, self._on_import_done)
            except Exception as e:
                msg = str(e)[:200]
                self.after(0, lambda: self._show_error(f"Erro ao importar: {msg}"))
                self.after(0, lambda: self._confirm_btn.configure(state="normal"))

        threading.Thread(target=_work, daemon=True).start()

    def _on_import_done(self) -> None:
        n = len([c for c in self._candidates if c.include_var and c.include_var.get()])
        self._candidates = []
        for w in self._rows_list.winfo_children():
            w.destroy()
        self._count_lbl.configure(text=f"✓ {n} lançamento(s) importado(s) com sucesso.")
        self._confirm_btn.configure(state="disabled", text="Confirmar importação")
        self._file_lbl.configure(text="Nenhum arquivo selecionado.")
        if self.on_change:
            self.on_change()


_PENDING_SOURCE_LABEL = {
    "fixed_bill": "conta fixa",
    "fixed_bill_projected": "conta fixa",
    "debt": "dívida",
    "goal": "meta",
    "card_invoice": "fatura",
    "card_installment": "parcela de cartão",
    "expectation": "previsto",
}


def _suggest_pending(cands: List[_Candidate]) -> None:
    """Pendências do Calendário na janela do extrato (com folga de 5 dias
    de cada lado, e até hoje — pendência vencida aparece em hoje). Falha
    aqui nunca bloqueia a importação: só não sugere nada."""
    from datetime import timedelta
    from utils.pending_match import match_pending_to_lines
    if not cands:
        return
    dates = sorted(c.row.date for c in cands)
    end = max(dates[-1] + timedelta(days=5), date.today())
    try:
        events = db.get_calendar_events(dates[0] - timedelta(days=5), end)
    except Exception:
        return
    matches = match_pending_to_lines(events, [{
        "description": c.row.description,
        "amount":      c.row.amount,
        "date":        c.row.date,
        "is_expense":  c.row.direction == "saida" and not c.dup_label,
        "is_card":     c.is_credit_card_charge,
    } for c in cands])
    for c, m in zip(cands, matches):
        c.pending = m


_DUPLICATE_DESC_RATIO_MIN = 0.6


def _find_duplicate(row: NormalizedRow, existing: List[dict]) -> str:
    """Retorna uma descrição curta da transação existente que parece ser a
    mesma (mesmo valor, mesmo dia exato, e descrição parecida), ou "" se não
    achar. Não usa tolerância de dias — gastos recorrentes no mesmo lugar e
    valor (ex: café todo dia no trabalho) não podem virar falso positivo só
    por caírem em dias diferentes. A descrição PRECISA ser parecida (ratio
    >= 0.6) — sem isso, dois Pix de mesmo valor/dia mas pra pessoas
    diferentes (ex: "Cp :123-Fulano" vs "Cp :456-Ciclano") eram marcados
    como duplicata só por coincidência de valor. Compara contra
    import_raw (a descrição como foi importada originalmente, nunca
    alterada) quando existe, em vez de description — senão renomear um
    lançamento já importado (uso normal do app) faz reimportar o mesmo
    extrato parar de ser reconhecido como duplicata."""
    for tx in existing:
        # Previsto não é duplicata: se a linha casar com ele, a importação
        # o absorve (ver _suggest_pending/absorb_expectation).
        if tx.get("is_expectation"):
            continue
        if abs(float(tx.get("amount") or 0) - row.amount) > 0.01:
            continue
        tx_date_raw = tx.get("payment_date") or tx.get("created_at")
        if not tx_date_raw:
            continue
        try:
            tx_date = date.fromisoformat(str(tx_date_raw)[:10])
        except ValueError:
            continue
        if tx_date != row.date:
            continue
        compare_desc = tx.get("import_raw") or tx.get("description", "")
        ratio = difflib.SequenceMatcher(
            None, compare_desc.lower(), row.description.lower()).ratio()
        if ratio < _DUPLICATE_DESC_RATIO_MIN:
            continue
        date_str = format_date_br(tx_date)
        return (f'"{tx.get("description", "")}" ({format_currency(float(tx["amount"]))} '
                f'em {date_str})')
    return ""
