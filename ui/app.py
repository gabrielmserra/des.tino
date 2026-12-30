"""Frame principal da aplicação: sidebar + área de conteúdo + diálogos modais."""
from __future__ import annotations
from typing import Callable
import customtkinter as ctk
from datetime import datetime
import threading

import database as db
import ui.theme as T
from ui.theme import F
from ui.sidebar      import Sidebar
from ui.main_content import MainContent
from ui.investments_hub import InvestmentsHub
from utils.helpers   import MONTHS_PT, APP_NAME, APP_VERSION, apply_app_icon, default_month
from utils.plan_strategy import suggest_allocations


class FinanceApp(ctk.CTkFrame):
    def __init__(self, parent, user_email: str = "", on_logout: Callable = None):
        super().__init__(parent, corner_radius=0, fg_color=T.BG)
        self.user_email  = user_email
        self._on_logout  = on_logout

        self._current_id:          int | None          = None
        self._main_content:        MainContent | None  = None
        self._placeholder:         ctk.CTkFrame | None = None
        self._investments_content: InvestmentsHub|None = None
        self._commitments_content                      = None
        self._import_content                           = None
        self._future_commitments_content               = None
        self._calendar_content                         = None

        self.grid_columnconfigure(1, weight=1)
        self.grid_rowconfigure(0, weight=1)

        self._build()
        self._load_months()
        self._check_benefit_renewals()
        self._settle_card_invoices()
        self._sync_theme_from_cloud()

    # ------------------------------------------------------------------
    def _sync_theme_from_cloud(self) -> None:
        """Se o tema foi trocado no site, aplica aqui também (fase 4 do site)."""
        def _work():
            from ui.theme import sync_theme_from_cloud
            new_name = sync_theme_from_cloud()
            if new_name:
                self.after(0, self._rebuild_ui)
        threading.Thread(target=_work, daemon=True).start()

    # ------------------------------------------------------------------
    def _build(self) -> None:
        self._sidebar = Sidebar(
            self,
            on_select      = self._select_month,
            on_add         = self._add_month,
            on_delete      = self._delete_month,
            on_rename      = self._rename_month,
            on_theme       = self._on_theme_change,
            on_logout      = self._logout,
            on_investments = self._show_investments,
            on_commitments = self._show_commitments,
            on_import      = self._show_import,
            on_future_commitments = self._show_future_commitments,
            on_calendar    = self._show_calendar,
            on_cutoff_recompute = self._on_cutoff_recomputed,
            user_email     = self.user_email,
        )
        self._sidebar.grid(row=0, column=0, sticky="nsew")

        self._placeholder = self._make_placeholder()
        self._placeholder.grid(row=0, column=1, sticky="nsew")

    def _make_placeholder(self) -> ctk.CTkFrame:
        frame = ctk.CTkFrame(self, fg_color=T.BG)
        frame.grid_rowconfigure(0, weight=1)
        frame.grid_columnconfigure(0, weight=1)
        box = ctk.CTkFrame(frame, fg_color="transparent")
        box.grid(row=0, column=0)
        ctk.CTkLabel(box, text=APP_NAME,
                     font=F(28, "bold"), text_color=T.TEXT).pack(pady=(0, 8))
        ctk.CTkLabel(
            box,
            text="Selecione um período na barra lateral\nou crie um novo para começar.",
            font=F(14), text_color=T.MUTED, justify="center",
        ).pack()
        return frame

    # ------------------------------------------------------------------
    def _load_months(self) -> None:
        def fetch():
            try:
                months = db.get_months()
                self.after(0, lambda: self._apply_months(months))
            except Exception:
                pass
        threading.Thread(target=fetch, daemon=True).start()

    def _apply_months(self, months: list) -> None:
        self._sidebar.update_months(months)

        if hasattr(self, "_pending_theme_id") and self._pending_theme_id is not None:
            for m in months:
                if m["id"] == self._pending_theme_id:
                    self._select_month(m["id"], m["name"])
                    break
            self._pending_theme_id = None
            return

        current = default_month(months)
        if current:
            self._select_month(current["id"], current["name"])

    # ------------------------------------------------------------------
    def _select_month(self, month_id: int, month_name: str) -> None:
        self._current_id = month_id
        self._sidebar.set_active_month(month_id)
        self._sidebar.set_investments_active(False)
        self._sidebar.set_commitments_active(False)
        self._sidebar.set_import_active(False)
        self._sidebar.set_future_commitments_active(False)
        self._sidebar.set_calendar_active(False)
        if self._investments_content:
            self._investments_content.grid_remove()
        if self._commitments_content:
            self._commitments_content.grid_remove()
        if self._import_content:
            self._import_content.grid_remove()
        if self._future_commitments_content:
            self._future_commitments_content.grid_remove()
        if self._calendar_content:
            self._calendar_content.grid_remove()

        if db.is_cached(month_id):
            self._render_month(month_id, month_name)
        else:
            def fetch():
                try:
                    db.get_transactions(month_id)
                    db.get_month_investment_net(month_id)
                except Exception:
                    pass
                self.after(0, lambda: self._render_month(month_id, month_name))
            threading.Thread(target=fetch, daemon=True).start()

    def _open_transaction(self, month_id: int, tx_type: str) -> None:
        """Resultado da busca: abre o mês e a aba do lançamento."""
        month = next((m for m in db.get_months() if m["id"] == month_id), None)
        if month is None:
            return
        self._main_content._switch_tab(tx_type)
        self._select_month(month["id"], month["name"])

    def _render_month(self, month_id: int, month_name: str) -> None:
        if self._placeholder:
            self._placeholder.grid_forget()
            try:
                self._placeholder.destroy()
            except Exception:
                pass
            self._placeholder = None

        if self._main_content:
            self._main_content.grid()  # restaura se estava oculto pelo InvestmentsTab
            try:
                self._main_content.switch_month(month_id, month_name)
            except Exception:
                import traceback
                from ui.dialogs import show_error
                show_error(self.winfo_toplevel(), "Erro ao trocar mês", traceback.format_exc()[:400])
        else:
            try:
                self._main_content = MainContent(
                    self, month_id, month_name,
                    on_investments=self._show_investments,
                    on_open_tx=self._open_transaction,
                )
                self._main_content.grid(row=0, column=1, sticky="nsew")
            except Exception:
                import traceback
                from ui.dialogs import show_error
                show_error(self.winfo_toplevel(), "Erro ao abrir mês", traceback.format_exc()[:400])

    # ------------------------------------------------------------------
    def _show_investments(self) -> None:
        self._sidebar.set_investments_active(True)
        self._sidebar.set_commitments_active(False)
        self._sidebar.set_import_active(False)
        self._sidebar.set_future_commitments_active(False)
        self._sidebar.set_calendar_active(False)
        self._sidebar.clear_active_month()
        if self._main_content:
            self._main_content.grid_remove()
        if self._placeholder:
            self._placeholder.grid_remove()
        if self._commitments_content:
            self._commitments_content.grid_remove()
        if self._import_content:
            self._import_content.grid_remove()
        if self._future_commitments_content:
            self._future_commitments_content.grid_remove()
        if self._calendar_content:
            self._calendar_content.grid_remove()
        if self._investments_content is None:
            self._investments_content = InvestmentsHub(
                self, on_change=self._on_investments_change,
            )
        else:
            self._investments_content.refresh()
        self._investments_content.grid(row=0, column=1, sticky="nsew")

    def _on_investments_change(self) -> None:
        if self._main_content:
            self._main_content._refresh_dashboard()

    def _on_calendar_change(self) -> None:
        """O Calendário paga fatura e confirma previsto: além do Dashboard,
        as abas de lançamento também ficam desatualizadas."""
        if self._main_content:
            self._main_content._refresh_dashboard()
            self._main_content._on_dashboard_change()

    # ------------------------------------------------------------------
    def _check_benefit_renewals(self) -> None:
        """Aplica renovações de VR/VA pendentes na abertura e mostra um toast."""
        def _work():
            try:
                summary = db.apply_all_due_renewals()
            except Exception:
                summary = []
            if summary:
                self.after(0, lambda: self._show_renewal_toast(summary))
        threading.Thread(target=_work, daemon=True).start()

    def _settle_card_invoices(self) -> None:
        """Quita sozinha qualquer fatura de cartão fechada cujo vencimento
        já passou e que não foi paga manualmente — mesmo padrão de
        _check_benefit_renewals, roda uma vez na abertura do app, sem
        toast (housekeeping silencioso, não é uma novidade "boa")."""
        def _work():
            try:
                count = db.settle_due_card_invoices()
            except Exception:
                count = 0
            if count and self._main_content:
                # As compras quitadas saem do bloco "Fatura em aberto"
                self.after(0, self._main_content._on_dashboard_change)
        threading.Thread(target=_work, daemon=True).start()

    def _show_renewal_toast(self, summary: list) -> None:
        from utils.helpers import format_currency
        lines = []
        for s in summary:
            extra = f" ({s['count']}x)" if s["count"] > 1 else ""
            lines.append(f"{s['name']} ({s['benefit_type']}): "
                         f"+{format_currency(s['total'])}{extra}")
        text = "  •  ".join(lines)

        toast = ctk.CTkFrame(self, fg_color=T.GREEN_DIM, corner_radius=10,
                             border_width=1, border_color=T.GREEN)
        ctk.CTkLabel(toast, text=f"🔄  Benefício renovado:  {text}",
                     font=F(12, "bold"), text_color=T.GREEN).pack(padx=16, pady=10)
        toast.place(relx=0.5, rely=0.02, anchor="n")
        toast.lift()
        self.after(6000, lambda: self._dismiss_toast(toast))

    def _dismiss_toast(self, toast) -> None:
        try:
            toast.destroy()
        except Exception:
            pass

    # ------------------------------------------------------------------
    def _show_commitments(self) -> None:
        from ui.commitments import CommitmentsTab
        self._sidebar.set_commitments_active(True)
        self._sidebar.set_investments_active(False)
        self._sidebar.set_import_active(False)
        self._sidebar.set_future_commitments_active(False)
        self._sidebar.set_calendar_active(False)
        self._sidebar.clear_active_month()
        if self._main_content:
            self._main_content.grid_remove()
        if self._placeholder:
            self._placeholder.grid_remove()
        if self._investments_content:
            self._investments_content.grid_remove()
        if self._import_content:
            self._import_content.grid_remove()
        if self._future_commitments_content:
            self._future_commitments_content.grid_remove()
        if self._calendar_content:
            self._calendar_content.grid_remove()
        if self._commitments_content is None:
            self._commitments_content = CommitmentsTab(
                self, on_change=self._on_investments_change,
            )
        else:
            self._commitments_content.refresh()
        self._commitments_content.grid(row=0, column=1, sticky="nsew")

    # ------------------------------------------------------------------
    def _show_import(self) -> None:
        from ui.import_statement import ImportTab
        self._sidebar.set_import_active(True)
        self._sidebar.set_investments_active(False)
        self._sidebar.set_commitments_active(False)
        self._sidebar.set_future_commitments_active(False)
        self._sidebar.set_calendar_active(False)
        self._sidebar.clear_active_month()
        if self._main_content:
            self._main_content.grid_remove()
        if self._placeholder:
            self._placeholder.grid_remove()
        if self._investments_content:
            self._investments_content.grid_remove()
        if self._commitments_content:
            self._commitments_content.grid_remove()
        if self._future_commitments_content:
            self._future_commitments_content.grid_remove()
        if self._calendar_content:
            self._calendar_content.grid_remove()
        if self._import_content is None:
            self._import_content = ImportTab(
                self, on_change=self._on_investments_change,
                on_months_changed=self._on_months_changed_by_import,
            )
        self._import_content.grid(row=0, column=1, sticky="nsew")

    def _on_months_changed_by_import(self) -> None:
        self._sidebar.update_months(db.get_months())

    # ------------------------------------------------------------------
    def _show_future_commitments(self) -> None:
        from ui.future_commitments import FutureCommitmentsTab
        self._sidebar.set_future_commitments_active(True)
        self._sidebar.set_investments_active(False)
        self._sidebar.set_commitments_active(False)
        self._sidebar.set_import_active(False)
        self._sidebar.set_calendar_active(False)
        self._sidebar.clear_active_month()
        if self._main_content:
            self._main_content.grid_remove()
        if self._placeholder:
            self._placeholder.grid_remove()
        if self._investments_content:
            self._investments_content.grid_remove()
        if self._commitments_content:
            self._commitments_content.grid_remove()
        if self._import_content:
            self._import_content.grid_remove()
        if self._calendar_content:
            self._calendar_content.grid_remove()
        if self._future_commitments_content is None:
            self._future_commitments_content = FutureCommitmentsTab(
                self, on_change=self._on_investments_change,
            )
        else:
            self._future_commitments_content.refresh()
        self._future_commitments_content.grid(row=0, column=1, sticky="nsew")

    # ------------------------------------------------------------------
    def _show_calendar(self) -> None:
        from ui.calendar import CalendarTab
        self._sidebar.set_calendar_active(True)
        self._sidebar.set_investments_active(False)
        self._sidebar.set_commitments_active(False)
        self._sidebar.set_import_active(False)
        self._sidebar.set_future_commitments_active(False)
        self._sidebar.clear_active_month()
        if self._main_content:
            self._main_content.grid_remove()
        if self._placeholder:
            self._placeholder.grid_remove()
        if self._investments_content:
            self._investments_content.grid_remove()
        if self._commitments_content:
            self._commitments_content.grid_remove()
        if self._import_content:
            self._import_content.grid_remove()
        if self._future_commitments_content:
            self._future_commitments_content.grid_remove()
        if self._calendar_content is None:
            self._calendar_content = CalendarTab(
                self, on_change=self._on_calendar_change,
            )
        else:
            self._calendar_content.refresh()
        self._calendar_content.grid(row=0, column=1, sticky="nsew")

    # ------------------------------------------------------------------
    def _add_month(self) -> None:
        try:
            existing_months = db.get_months()
            existing_names  = {m["name"] for m in existing_months}
        except Exception:
            existing_months = []
            existing_names  = set()
        dlg = _AddMonthDialog(self.winfo_toplevel(), existing_names)
        self.winfo_toplevel().wait_window(dlg)
        if dlg.result:
            name, year, month_num = dlg.result
            try:
                db.create_month(name, year, month_num)
                months = db.get_months()
                # Mês imediatamente anterior ao novo (a lista vem do mais recente
                # ao mais antigo e pode ter meses futuros, das parcelas)
                prev_month = next((m for m in existing_months
                                   if (m["year"], m["month"]) < (year, month_num)), None)
                new_month  = next((m for m in months if m["name"] == name), None)
                if prev_month and new_month:
                    self._auto_generate_plan(new_month["id"], prev_month["id"])
                self._after_add_month(name, months)
            except Exception as e:
                from ui.dialogs import show_error
                show_error(self.winfo_toplevel(), "Erro ao criar período", str(e))

    def _after_add_month(self, name: str, months: list) -> None:
        self._sidebar.update_months(months)
        for m in months:
            if m["name"] == name:
                self._select_month(m["id"], m["name"])
                break

    def _auto_generate_plan(self, month_id: int, prev_month_id: int) -> None:
        """Cria o plano do mês novo sozinho, sem exigir clique em "Salvar
        plano": copia as entradas de renda esperadas do mês anterior (mesmo
        dia, mesmo valor -- corrente contínua, editável depois em Editar
        entradas) e gera a sugestão de categorias com a mesma fórmula do
        botão manual (suggest_allocations, histórico ponderado). Não faz
        nada se o mês anterior não tinha plano (nada pra copiar -- ex.:
        primeiro mês de uso) ou se o mês novo já tem plano por algum motivo
        (nunca sobrescreve um plano existente)."""
        try:
            if db.get_plan(month_id) is not None:
                return
            prev_plan = db.get_plan(prev_month_id)
            if prev_plan is None:
                return
            prev_income_items = db.get_plan_income_items(prev_plan["id"])
            if not prev_income_items:
                return
            income_items = [{"amount": float(it["amount"]), "expected_day": int(it["expected_day"]),
                             "is_last_business_day": bool(it.get("is_last_business_day"))}
                            for it in prev_income_items]
            income = sum(it["amount"] for it in income_items)

            expenses_hist, income_hist = db.get_plan_history(month_id)
            debt_totals = db.get_month_debt_totals_for(month_id)
            free_income = max(0.0, income - sum(debt_totals.values()))
            suggestions = suggest_allocations(expenses_hist, income_hist, free_income)

            rows = [{
                "category":         cat,
                "planned_amount":   round(total, 2),
                "suggested_amount": round(total, 2),
                "is_eventual":      False,
                "is_mandatory":     True,
            } for cat, total in debt_totals.items()]
            rows += [{
                "category":         cat,
                "planned_amount":   s["amount"],
                "suggested_amount": s["amount"],
                "is_eventual":      s["eventual"],
                "is_mandatory":     False,
            } for cat, s in suggestions.items() if cat not in debt_totals]

            db.save_plan(month_id, income, rows, income_items)
        except Exception:
            # Auto-geração é um bônus, não pode travar a criação do mês --
            # se falhar, o usuário sempre pode gerar o plano manualmente
            # na aba Planejamento, igual antes desta feature existir.
            pass

    # ------------------------------------------------------------------
    def _rename_month(self, month_id: int) -> None:
        try:
            months = db.get_months()
        except Exception:
            months = []
        current = next((m for m in months if m["id"] == month_id), None)
        if not current:
            return
        existing_names = {m["name"] for m in months if m["id"] != month_id}
        dlg = _RenameMonthDialog(self.winfo_toplevel(), current, existing_names)
        self.winfo_toplevel().wait_window(dlg)
        if dlg.result:
            new_name, new_year, new_month_num, opening_balance = dlg.result
            try:
                db.rename_month(month_id, new_name, new_year, new_month_num)
                db.set_month_opening_balance(month_id, opening_balance)
                months = db.get_months()
                self._sidebar.update_months(months)
                if self._current_id == month_id and self._main_content:
                    self._main_content.switch_month(month_id, new_name)
            except Exception as e:
                from ui.dialogs import show_error
                show_error(self.winfo_toplevel(), "Erro ao renomear", str(e))

    # ------------------------------------------------------------------
    def _delete_month(self, month_id: int) -> None:
        dlg = _ConfirmDialog(
            self.winfo_toplevel(),
            title="Excluir período?",
            message="Todos os lançamentos deste período serão\npermanentemente excluídos.",
        )
        self.winfo_toplevel().wait_window(dlg)
        if not dlg.confirmed:
            return

        db.delete_month(month_id)

        if self._current_id == month_id:
            self._current_id = None
            if self._main_content:
                self._main_content.grid_forget()
                self._main_content.destroy()
                self._main_content = None
            self._placeholder = self._make_placeholder()
            self._placeholder.grid(row=0, column=1, sticky="nsew")

        self._sidebar.update_months(db.get_months())

    # ------------------------------------------------------------------
    def _on_theme_change(self, theme_name: str) -> None:
        """Recria toda a UI com o novo tema."""
        self.after(30, lambda: self._rebuild_ui())

    def _on_cutoff_recomputed(self) -> None:
        """Recria toda a UI depois que lançamentos mudaram de mês (dia de corte)."""
        self.after(30, self._rebuild_ui)

    def _rebuild_ui(self) -> None:
        saved_id = self._current_id

        # Destroy old widgets
        try:
            self._sidebar.destroy()
        except Exception:
            pass
        if self._main_content:
            try:
                self._main_content.destroy()
            except Exception:
                pass
            self._main_content = None
        if self._investments_content:
            try:
                self._investments_content.destroy()
            except Exception:
                pass
            self._investments_content = None
        if self._commitments_content:
            try:
                self._commitments_content.destroy()
            except Exception:
                pass
            self._commitments_content = None
        if self._placeholder:
            try:
                self._placeholder.destroy()
            except Exception:
                pass
            self._placeholder = None

        # Update own background
        self.configure(fg_color=T.BG)

        # Rebuild
        self._current_id = None
        self._pending_theme_id = saved_id
        self._build()
        self._load_months()

    # ------------------------------------------------------------------
    def _logout(self) -> None:
        from config import get_client, clear_session
        try:
            get_client().auth.sign_out()
        except Exception:
            pass
        clear_session()
        db.clear_cache()
        self.destroy()
        if self._on_logout:
            self._on_logout()


# ──────────────────────────────────────────────────────────────────────
def _center_on_parent(dialog: ctk.CTkToplevel, parent, w: int, h: int) -> None:
    dialog.update_idletasks()
    px = parent.winfo_x() + (parent.winfo_width()  - w) // 2
    py = parent.winfo_y() + (parent.winfo_height() - h) // 2
    dialog.geometry(f"{w}x{h}+{px}+{py}")


class _AddMonthDialog(ctk.CTkToplevel):
    def __init__(self, parent, existing_names: set = None):
        super().__init__(parent)
        self.title("Novo Período")
        self.resizable(False, False)
        self.grab_set()
        self.configure(fg_color=T.CARD)
        self.result = None
        self._existing = existing_names or set()
        apply_app_icon(self)
        self._build()
        _center_on_parent(self, parent, 380, 240)
        self.lift()
        self.focus()

    def _build(self) -> None:
        self.grid_columnconfigure(0, weight=1)
        now = datetime.now()

        ctk.CTkLabel(self, text="Selecione o Mês e o Ano",
                     font=F(15, "bold"), text_color=T.TEXT).grid(
            row=0, column=0, pady=(24, 14))

        row = ctk.CTkFrame(self, fg_color="transparent")
        row.grid(row=1, column=0, padx=28, sticky="ew")
        row.grid_columnconfigure((0, 1), weight=1)

        self._month_var = ctk.StringVar(value=MONTHS_PT[now.month - 1])
        ctk.CTkComboBox(
            row, values=MONTHS_PT, variable=self._month_var,
            fg_color=T.CARD2, border_color=T.BORDER_L, text_color=T.TEXT,
            button_color=T.BORDER_L, dropdown_fg_color=T.CARD2,
            dropdown_text_color=T.TEXT, corner_radius=8,
        ).grid(row=0, column=0, padx=(0, 6), sticky="ew")

        years = [str(y) for y in range(2020, 2041)]
        self._year_var = ctk.StringVar(value=str(now.year))
        ctk.CTkComboBox(
            row, values=years, variable=self._year_var,
            fg_color=T.CARD2, border_color=T.BORDER_L, text_color=T.TEXT,
            button_color=T.BORDER_L, dropdown_fg_color=T.CARD2,
            dropdown_text_color=T.TEXT, corner_radius=8,
        ).grid(row=0, column=1, padx=(6, 0), sticky="ew")

        self._error_lbl = ctk.CTkLabel(self, text="", font=F(12), text_color=T.RED)
        self._error_lbl.grid(row=2, column=0, pady=(10, 0))

        btns = ctk.CTkFrame(self, fg_color="transparent")
        btns.grid(row=3, column=0, pady=16)

        ctk.CTkButton(
            btns, text="Cancelar", width=110,
            fg_color=T.CARD2, hover_color=T.BORDER_L,
            border_width=1, border_color=T.BORDER_L,
            text_color=T.MUTED, command=self.destroy,
        ).pack(side="left", padx=6)

        ctk.CTkButton(
            btns, text="Criar Período", width=130,
            fg_color=T.BLUE, hover_color=T.BLUE_HOVER,
            text_color="#ffffff", command=self._create,
        ).pack(side="left", padx=6)

    def _create(self) -> None:
        month_name = self._month_var.get()
        year       = int(self._year_var.get())
        month_num  = MONTHS_PT.index(month_name) + 1
        full_name  = f"{month_name} {year}"
        if full_name in self._existing:
            self._error_lbl.configure(text=f"  {full_name} já existe.")
            return
        self.result = (full_name, year, month_num)
        self.destroy()


class _ConfirmDialog(ctk.CTkToplevel):
    def __init__(self, parent, title: str, message: str):
        super().__init__(parent)
        self.title(title)
        self.resizable(False, False)
        self.grab_set()
        self.configure(fg_color=T.CARD)
        self.confirmed = False
        apply_app_icon(self)
        self._build(title, message)
        _center_on_parent(self, parent, 380, 180)
        self.lift()
        self.focus()

    def _build(self, title: str, message: str) -> None:
        self.grid_columnconfigure(0, weight=1)

        ctk.CTkLabel(self, text=title, font=F(15, "bold"), text_color=T.TEXT).grid(
            row=0, column=0, pady=(24, 6))
        ctk.CTkLabel(self, text=message, font=F(13), text_color=T.MUTED,
                     justify="center").grid(row=1, column=0, pady=(0, 12))

        btns = ctk.CTkFrame(self, fg_color="transparent")
        btns.grid(row=2, column=0, pady=10)

        ctk.CTkButton(
            btns, text="Cancelar", width=110,
            fg_color=T.CARD2, hover_color=T.BORDER_L,
            border_width=1, border_color=T.BORDER_L,
            text_color=T.MUTED, font=F(13), command=self.destroy,
        ).pack(side="left", padx=6)

        ctk.CTkButton(
            btns, text="Excluir", width=110,
            fg_color=T.RED, hover_color="#e05555",
            text_color="#ffffff", font=F(13, "bold"), command=self._confirm,
        ).pack(side="left", padx=6)

    def _confirm(self) -> None:
        self.confirmed = True
        self.destroy()


class _RenameMonthDialog(ctk.CTkToplevel):
    def __init__(self, parent, current: dict, existing_names: set):
        super().__init__(parent)
        self.title("Editar Período")
        self.resizable(False, False)
        self.grab_set()
        self.configure(fg_color=T.CARD)
        self.result = None
        self._existing = existing_names
        self._current  = current
        apply_app_icon(self)
        self._build()
        _center_on_parent(self, parent, 380, 380)
        self.lift()
        self.focus()

    def _build(self) -> None:
        self.grid_columnconfigure(0, weight=1)

        ctk.CTkLabel(self, text="Editar Mês e Ano",
                     font=F(15, "bold"), text_color=T.TEXT).grid(
            row=0, column=0, pady=(24, 14))

        row = ctk.CTkFrame(self, fg_color="transparent")
        row.grid(row=1, column=0, padx=28, sticky="ew")
        row.grid_columnconfigure((0, 1), weight=1)

        cur_month_name = self._current["name"].rsplit(" ", 1)[0]
        cur_year       = self._current["name"].rsplit(" ", 1)[-1]

        self._month_var = ctk.StringVar(value=cur_month_name)
        ctk.CTkComboBox(
            row, values=MONTHS_PT, variable=self._month_var,
            fg_color=T.CARD2, border_color=T.BORDER_L, text_color=T.TEXT,
            button_color=T.BORDER_L, dropdown_fg_color=T.CARD2,
            dropdown_text_color=T.TEXT, corner_radius=8,
        ).grid(row=0, column=0, padx=(0, 6), sticky="ew")

        years = [str(y) for y in range(2020, 2041)]
        self._year_var = ctk.StringVar(value=cur_year)
        ctk.CTkComboBox(
            row, values=years, variable=self._year_var,
            fg_color=T.CARD2, border_color=T.BORDER_L, text_color=T.TEXT,
            button_color=T.BORDER_L, dropdown_fg_color=T.CARD2,
            dropdown_text_color=T.TEXT, corner_radius=8,
        ).grid(row=0, column=1, padx=(6, 0), sticky="ew")

        ctk.CTkLabel(self, text="Saldo inicial (opcional)",
                     font=F(11, "bold"), text_color=T.MUTED, anchor="w").grid(
            row=2, column=0, padx=28, pady=(14, 2), sticky="w")
        opening = self._current.get("opening_balance")
        self._opening_var = ctk.StringVar(
            value="" if opening is None else str(opening).replace(".", ","))
        ctk.CTkEntry(
            self, textvariable=self._opening_var, placeholder_text="Ex: 1.500,00",
            fg_color=T.CARD2, border_color=T.BORDER_L, text_color=T.TEXT, corner_radius=8,
        ).grid(row=3, column=0, padx=28, sticky="ew")
        ctk.CTkLabel(
            self, text="Marca este mês como ponto de partida do saldo acumulado.\nDeixe em branco pra herdar o saldo final do mês anterior.",
            font=F(10), text_color=T.SUBTLE, anchor="w", justify="left",
        ).grid(row=4, column=0, padx=28, pady=(4, 0), sticky="w")

        self._error_lbl = ctk.CTkLabel(self, text="", font=F(12), text_color=T.RED)
        self._error_lbl.grid(row=5, column=0, pady=(10, 0))

        btns = ctk.CTkFrame(self, fg_color="transparent")
        btns.grid(row=6, column=0, pady=16)

        ctk.CTkButton(
            btns, text="Cancelar", width=110,
            fg_color=T.CARD2, hover_color=T.BORDER_L,
            border_width=1, border_color=T.BORDER_L,
            text_color=T.MUTED, command=self.destroy,
        ).pack(side="left", padx=6)

        ctk.CTkButton(
            btns, text="Salvar", width=130,
            fg_color=T.BLUE, hover_color=T.BLUE_HOVER,
            text_color="#ffffff", command=self._save,
        ).pack(side="left", padx=6)

    def _save(self) -> None:
        month_name = self._month_var.get()
        year       = int(self._year_var.get())
        month_num  = MONTHS_PT.index(month_name) + 1
        full_name  = f"{month_name} {year}"
        if full_name in self._existing:
            self._error_lbl.configure(text=f'  "{full_name}" já existe.')
            return

        raw = self._opening_var.get().strip()
        if not raw:
            opening_balance = None
        else:
            try:
                opening_balance = float(raw.replace(".", "").replace(",", "."))
            except ValueError:
                self._error_lbl.configure(text="  Saldo inicial inválido.")
                return

        self.result = (full_name, year, month_num, opening_balance)
        self.destroy()
