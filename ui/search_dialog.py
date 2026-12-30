"""Busca de lançamentos por palavras, em todos os meses."""
import threading
from datetime import date
from typing import Callable, List, Optional

import customtkinter as ctk

import database as db
import ui.theme as T
from ui.theme import F
from utils.helpers import apply_app_icon, format_currency, format_date_br

_MAX_ROWS = 150   # acima disso o Tk fica lento; a soma considera tudo


class SearchDialog(ctk.CTkToplevel):
    """on_open(month_id, tx_type) abre o mês e a aba do lançamento."""

    def __init__(self, parent, on_open: Callable[[int, str], None]):
        super().__init__(parent)
        self.title("Buscar lançamentos")
        self.configure(fg_color=T.CARD)
        self.grab_set()
        apply_app_icon(self)
        self._on_open = on_open
        self._token = 0
        w, h = 780, 620
        x = parent.winfo_rootx() + (parent.winfo_width() - w) // 2
        y = parent.winfo_rooty() + (parent.winfo_height() - h) // 2
        self.geometry(f"{w}x{h}+{max(0, x)}+{max(0, y)}")
        self.grid_columnconfigure(0, weight=1)
        self.grid_rowconfigure(2, weight=1)

        bar = ctk.CTkFrame(self, fg_color="transparent")
        bar.grid(row=0, column=0, sticky="ew", padx=24, pady=(20, 8))
        bar.grid_columnconfigure(0, weight=1)
        self._entry = ctk.CTkEntry(
            bar, placeholder_text="Nome, loja ou parte da descrição", height=38, corner_radius=8,
            fg_color=T.CARD2, border_color=T.BORDER_L, text_color=T.TEXT,
            placeholder_text_color=T.SUBTLE, font=F(13))
        self._entry.grid(row=0, column=0, sticky="ew", padx=(0, 8))
        self._entry.bind("<Return>", lambda _=None: self._search())
        ctk.CTkButton(
            bar, text="Buscar", command=self._search, width=100, height=38, corner_radius=8,
            fg_color=T.BLUE, hover_color=T.BLUE_HOVER, text_color="#ffffff", font=F(13, "bold"),
        ).grid(row=0, column=1)

        self._summary = ctk.CTkLabel(
            self, text="Procura em todos os meses.", font=F(12), text_color=T.MUTED, anchor="w")
        self._summary.grid(row=1, column=0, sticky="ew", padx=24, pady=(0, 6))

        self._list = ctk.CTkScrollableFrame(
            self, fg_color="transparent",
            scrollbar_button_color=T.BORDER, scrollbar_button_hover_color=T.MUTED)
        self._list.grid(row=2, column=0, sticky="nsew", padx=16, pady=(0, 16))
        self._list.grid_columnconfigure(0, weight=1)
        self.after(100, self._entry.focus)

    # ------------------------------------------------------------------
    def _search(self) -> None:
        query = self._entry.get().strip()
        if len(query) < 2:
            self._summary.configure(text="Digite pelo menos 2 letras.")
            return
        self._token += 1
        token = self._token
        self._summary.configure(text="Buscando…")

        def _work():
            try:
                rows   = db.search_transactions(query)
                months = {m["id"]: m["name"] for m in db.get_months()}
            except Exception:
                rows, months = None, {}
            try:
                self.after(0, lambda: self._apply(token, query, rows, months))
            except Exception:
                pass   # janela fechada durante a busca
        threading.Thread(target=_work, daemon=True).start()

    def _apply(self, token: int, query: str, rows: Optional[List[dict]], months: dict) -> None:
        if token != self._token or not self.winfo_exists():
            return
        for w in self._list.winfo_children():
            w.destroy()
        if rows is None:
            self._summary.configure(text="Não foi possível buscar os lançamentos.")
            return
        if not rows:
            self._summary.configure(text=f'Nenhum lançamento encontrado com "{query}".')
            return

        real = [t for t in rows if not t.get("is_expectation")]
        out  = sum(float(t["amount"]) for t in real if t["type"].startswith("saida"))
        inc  = sum(float(t["amount"]) for t in real if t["type"].startswith("entrada"))
        bits = [f"{len(real)} {'lançamento' if len(real) == 1 else 'lançamentos'}"]
        if out:
            bits.append(f"saídas {format_currency(out)}")
        if inc:
            bits.append(f"entradas {format_currency(inc)}")
        if len(rows) > len(real):
            bits.append(f"mais {len(rows) - len(real)} previsto(s), fora da soma")
        if len(rows) > _MAX_ROWS:
            bits.append(f"mostrando os {_MAX_ROWS} mais recentes")
        self._summary.configure(text="  ·  ".join(bits))

        for i, tx in enumerate(rows[:_MAX_ROWS]):
            self._make_row(i, tx, months.get(tx["month_id"], ""))
        self._list._parent_canvas.yview_moveto(0)

    def _make_row(self, i: int, tx: dict, month_name: str) -> None:
        is_income = tx["type"].startswith("entrada")
        is_exp    = bool(tx.get("is_expectation"))
        raw = str(tx.get("payment_date") or tx.get("created_at") or "")[:10]
        try:
            when = format_date_br(date.fromisoformat(raw))
        except ValueError:
            when = ""
        info = [b for b in (when, month_name, tx.get("category") or "Outros",
                            "previsto" if is_exp else "") if b]
        row = ctk.CTkFrame(self._list, fg_color=T.CARD2, corner_radius=8)
        row.grid(row=i, column=0, sticky="ew", padx=4, pady=3)
        row.grid_columnconfigure(0, weight=1)
        ctk.CTkLabel(row, text=tx["description"], font=F(13, "bold"), anchor="w", justify="left",
                     text_color=T.SUBTLE if is_exp else T.TEXT, wraplength=440).grid(
            row=0, column=0, sticky="ew", padx=12, pady=(8, 0))
        ctk.CTkLabel(row, text="  ·  ".join(info), font=F(11), text_color=T.MUTED, anchor="w").grid(
            row=1, column=0, sticky="ew", padx=12, pady=(0, 8))
        ctk.CTkLabel(row, text=("+ " if is_income else "− ") + format_currency(float(tx["amount"])),
                     font=F(13, "bold"),
                     text_color=T.SUBTLE if is_exp else (T.GREEN if is_income else T.RED)).grid(
            row=0, column=1, rowspan=2, padx=12)
        ctk.CTkButton(
            row, text="Abrir mês", width=80, height=28, corner_radius=6,
            command=lambda: self._open(tx), fg_color="transparent", hover_color=T.BORDER_L,
            border_width=1, border_color=T.BORDER_L, text_color=T.TEXT, font=F(11),
        ).grid(row=0, column=2, rowspan=2, padx=(0, 12))

    def _open(self, tx: dict) -> None:
        self.destroy()
        self._on_open(tx["month_id"], tx["type"])
