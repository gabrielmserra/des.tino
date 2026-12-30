"""Área principal: header + tabs customizadas + conteúdo."""
import customtkinter as ctk
from tkinter import filedialog
from datetime import date
from typing import Optional, Callable

import database as db
import ui.theme as T
from ui.theme import F
from ui.dashboard    import Dashboard
from ui.transactions import TransactionsTab
from ui.planning     import PlanningTab
from utils.helpers   import TRANSACTION_TYPES, MONTHS_PT

_TABS = ([("dashboard", "Dashboard"), ("planejamento", "Planejamento")]
         + list(TRANSACTION_TYPES.items()))


class MainContent(ctk.CTkFrame):
    def __init__(self, parent, month_id: int, month_name: str,
                 on_investments: Optional[Callable] = None,
                 on_open_tx: Optional[Callable] = None):
        super().__init__(parent, corner_radius=0, fg_color=T.BG)
        self.month_id        = month_id
        self.month_name      = month_name
        self._on_investments = on_investments
        self._on_open_tx     = on_open_tx   # (month_id, tx_type) — resultado da busca

        self.grid_rowconfigure(2, weight=1)
        self.grid_columnconfigure(0, weight=1)

        self._active_tab = "dashboard"
        self._tab_btns: dict = {}
        self._frames:   dict = {}
        self._stale_tabs: set = set()
        self._uninitialized_tabs: set = set()

        self._build()

    # ------------------------------------------------------------------
    def _build(self) -> None:
        # ── Header ────────────────────────────────────────────────────
        header = ctk.CTkFrame(self, fg_color=T.BG, corner_radius=0)
        header.grid(row=0, column=0, sticky="ew", padx=28, pady=(20, 0))
        header.grid_columnconfigure(0, weight=1)

        title_box = ctk.CTkFrame(header, fg_color="transparent")
        title_box.grid(row=0, column=0, sticky="w")

        self._title_lbl = ctk.CTkLabel(
            title_box, text=self.month_name,
            font=F(26, "bold"), text_color=T.TEXT, anchor="w",
        )
        self._title_lbl.pack(anchor="w")
        self._date_lbl = ctk.CTkLabel(
            title_box, text=self._today_str(),
            font=F(12), text_color=T.MUTED, anchor="w",
        )
        self._date_lbl.pack(anchor="w", pady=(2, 0))
        self._date_after_id: str | None = None
        self._schedule_date_tick()

        ctk.CTkButton(
            header, text="🔍  Buscar",
            command=self._open_search,
            height=36, width=110, corner_radius=9,
            fg_color=T.CARD, hover_color=T.CARD2,
            border_width=1, border_color=T.BORDER_L,
            text_color=T.TEXT, font=F(13, "bold"),
        ).grid(row=0, column=1, sticky="e", padx=(0, 8))

        ctk.CTkButton(
            header, text="↓  Exportar Excel",
            command=self._export_xlsx,
            height=36, width=150, corner_radius=9,
            fg_color=T.CARD, hover_color=T.CARD2,
            border_width=1, border_color=T.BORDER_L,
            text_color=T.TEXT, font=F(13, "bold"),
        ).grid(row=0, column=2, sticky="e")

        # ── Tab bar (colunas de largura igual, sem scroll) ────────────
        tab_bar = ctk.CTkFrame(
            self,
            fg_color=T.CARD,
            border_width=1, border_color=T.BORDER, corner_radius=10,
            height=48,
        )
        tab_bar.grid(row=1, column=0, sticky="ew", padx=28, pady=(20, 0))
        tab_bar.grid_propagate(False)
        tab_bar.grid_rowconfigure(0, weight=1)
        for i in range(len(_TABS)):
            tab_bar.grid_columnconfigure(i, weight=1)

        for i, (tab_id, label) in enumerate(_TABS):
            btn = ctk.CTkButton(
                tab_bar,
                text=label,
                command=lambda t=tab_id: self._switch_tab(t),
                height=34, corner_radius=7,
                fg_color="transparent", hover_color=T.CARD2,
                text_color=T.MUTED, font=F(11),
                border_width=0,
            )
            btn.grid(row=0, column=i, sticky="ew", padx=3, pady=6)
            self._tab_btns[tab_id] = btn

        # ── Conteúdo das tabs ─────────────────────────────────────────
        content = ctk.CTkFrame(self, fg_color=T.BG, corner_radius=0)
        content.grid(row=2, column=0, sticky="nsew")
        content.grid_rowconfigure(0, weight=1)
        content.grid_columnconfigure(0, weight=1)

        dash = Dashboard(content, self.month_id,
                         on_investments=self._on_investments,
                         on_change=self._on_dashboard_change)
        dash.grid(row=0, column=0, sticky="nsew")
        self._frames["dashboard"] = dash

        for tx_type, label in TRANSACTION_TYPES.items():
            frame = TransactionsTab(
                content, self.month_id, tx_type,
                on_change=self._refresh_dashboard,
                on_type_changed=self._on_dashboard_change,
            )
            frame.grid(row=0, column=0, sticky="nsew")
            self._frames[tx_type] = frame

        planning_frame = PlanningTab(content, self.month_id,
                                     on_change=self._refresh_dashboard)
        planning_frame.grid(row=0, column=0, sticky="nsew")
        self._frames["planejamento"] = planning_frame

        # Marca abas de transação como não inicializadas — carregam no primeiro clique
        self._uninitialized_tabs = set(TRANSACTION_TYPES.keys()) | {"planejamento"}

        self._switch_tab("dashboard")

    # ------------------------------------------------------------------
    def _switch_tab(self, tab_id: str) -> None:
        for f in self._frames.values():
            f.grid_remove()
        self._frames[tab_id].grid()

        needs_refresh = (tab_id in self._stale_tabs
                         or tab_id in self._uninitialized_tabs)
        if needs_refresh:
            frame = self._frames[tab_id]
            if hasattr(frame, "refresh"):
                frame.refresh()
            self._stale_tabs.discard(tab_id)
            self._uninitialized_tabs.discard(tab_id)

        for t, btn in self._tab_btns.items():
            if t == tab_id:
                btn.configure(
                    fg_color=T.BLUE, text_color="#ffffff",
                    font=F(11, "bold"), hover_color=T.BLUE,
                )
            else:
                btn.configure(
                    fg_color="transparent", text_color=T.MUTED,
                    font=F(11), hover_color=T.CARD2,
                )
        self._active_tab = tab_id

    # ------------------------------------------------------------------
    def switch_month(self, month_id: int, month_name: str) -> None:
        self.month_id   = month_id
        self.month_name = month_name
        self._title_lbl.configure(text=month_name)
        for frame in self._frames.values():
            if hasattr(frame, "month_id"):
                frame.month_id = month_id
        # Refresh só a aba ativa; as demais atualizam quando o usuário navegar até elas
        self._stale_tabs = {t for t in self._frames if t != self._active_tab}
        active = self._frames.get(self._active_tab)
        if active and hasattr(active, "refresh"):
            active.refresh()

    # ------------------------------------------------------------------
    def _refresh_dashboard(self) -> None:
        self._frames["dashboard"].refresh()
        # Gastos mudaram → o plano vs. realizado precisa recarregar na próxima visita
        self._stale_tabs.add("planejamento")

    def _on_dashboard_change(self) -> None:
        """Uma ação no dashboard (ex: pagar fatura) alterou lançamentos —
        marca as demais abas para recarregar quando o usuário navegar até elas."""
        self._stale_tabs.update(t for t in self._frames if t != "dashboard")

    def _open_search(self) -> None:
        from ui.search_dialog import SearchDialog
        SearchDialog(self.winfo_toplevel(), on_open=self._on_open_tx or (lambda *_: None))

    def _export_xlsx(self) -> None:
        filename = self.month_name.replace(" ", "_") + ".xlsx"
        path = filedialog.asksaveasfilename(
            defaultextension=".xlsx",
            filetypes=[("Excel", "*.xlsx"), ("Todos os arquivos", "*.*")],
            initialfile=filename,
            title="Exportar lançamentos",
        )
        if not path:
            return
        try:
            wb = db.export_month_xlsx(self.month_id, self.month_name)
            wb.save(path)
            from ui.dialogs import show_info
            show_info(self.winfo_toplevel(), "Exportado", f"Arquivo salvo em:\n{path}")
        except Exception as e:
            from ui.dialogs import show_error
            show_error(self.winfo_toplevel(), "Erro ao exportar", str(e))

    # ------------------------------------------------------------------
    @staticmethod
    def _today_str() -> str:
        today = date.today()
        return f"Hoje, {today.day} de {MONTHS_PT[today.month - 1].lower()} de {today.year}"

    def _schedule_date_tick(self) -> None:
        self._date_after_id = self.after(60_000, self._on_date_tick)

    def _on_date_tick(self) -> None:
        try:
            self._date_lbl.configure(text=self._today_str())
        except Exception:
            return
        self._schedule_date_tick()

    def destroy(self) -> None:
        if self._date_after_id is not None:
            try:
                self.after_cancel(self._date_after_id)
            except Exception:
                pass
        super().destroy()
