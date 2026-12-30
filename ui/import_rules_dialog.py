"""Janela de regras de categoria da importação de extrato."""
import threading
from typing import Callable, List, Optional

import customtkinter as ctk

import database as db
import ui.theme as T
from parsers.base import default_keywords
from ui.theme import F
from utils.helpers import CATEGORIES, apply_app_icon, format_currency
from utils.import_rules import (
    DEFAULT_GROUP, find_same_rule, group_rules, is_default_group, parse_rule_amount,
    resolve_group, rule_pieces,
)


class ImportRulesDialog(ctk.CTkToplevel):
    """on_change recebe a lista nova pra tela de revisão reaplicar as regras
    nas linhas já carregadas."""

    def __init__(self, parent, on_change: Callable[[List[dict]], None]):
        super().__init__(parent)
        self.title("Regras de categoria")
        self.configure(fg_color=T.CARD)
        self.grab_set()
        apply_app_icon(self)
        self._on_change = on_change
        self._rules: List[dict] = []
        self._editing: Optional[dict] = None
        self._closed: set = {DEFAULT_GROUP}  # grupos recolhidos
        w, h = 800, 580
        x = parent.winfo_rootx() + (parent.winfo_width() - w) // 2
        y = parent.winfo_rooty() + (parent.winfo_height() - h) // 2
        self.geometry(f"{w}x{h}+{max(0, x)}+{max(0, y)}")
        self.grid_columnconfigure(0, weight=1)
        self.grid_rowconfigure(3, weight=1)
        self._build()
        self._run(lambda: None, notify=False)
        self.after(100, self._keywords.focus)

    def _build(self) -> None:
        ctk.CTkLabel(self, text="Regras de categoria", font=F(16, "bold"),
                     text_color=T.TEXT, anchor="w").grid(
            row=0, column=0, sticky="ew", padx=24, pady=(20, 10))

        form = ctk.CTkFrame(self, fg_color="transparent")
        form.grid(row=1, column=0, sticky="ew", padx=24)
        form.grid_columnconfigure(0, weight=1)
        for col, text in enumerate(("Se o nome contém", "E o valor é (opcional)", "Usar a categoria", "Grupo (opcional)")):
            ctk.CTkLabel(form, text=text, font=F(11), text_color=T.MUTED, anchor="w").grid(
                row=0, column=col, sticky="w", padx=(0, 8))
        entry = dict(height=34, corner_radius=8, fg_color=T.CARD2, border_color=T.BORDER_L,
                     text_color=T.TEXT, placeholder_text_color=T.SUBTLE, font=F(12))
        self._keywords = ctk.CTkEntry(form, placeholder_text="FULANO", **entry)
        self._keywords.grid(row=1, column=0, sticky="ew", padx=(0, 8))
        self._amount = ctk.CTkEntry(form, placeholder_text="100,00", width=120, **entry)
        self._amount.grid(row=1, column=1, sticky="w", padx=(0, 8))
        combo = dict(width=150, height=34, corner_radius=8, fg_color=T.CARD2,
                     border_color=T.BORDER_L, text_color=T.TEXT, button_color=T.BORDER_L,
                     dropdown_fg_color=T.CARD2, dropdown_text_color=T.TEXT, font=F(12))
        self._category = ctk.CTkComboBox(form, values=CATEGORIES, state="readonly", **combo)
        self._category.set(CATEGORIES[0])
        self._category.grid(row=1, column=2, padx=(0, 8))
        # Editável: escolhe um grupo existente ou digita o nome de um novo
        self._group = ctk.CTkComboBox(form, values=[], **combo)
        self._group.set("")
        self._group.grid(row=1, column=3, padx=(0, 8))
        self._add_btn = ctk.CTkButton(
            form, text="Adicionar", command=self._save, width=100, height=34, corner_radius=8,
            fg_color=T.BLUE, hover_color=T.BLUE_HOVER, text_color="#ffffff", font=F(12, "bold"))
        self._add_btn.grid(row=1, column=4)
        for e in (self._keywords, self._amount, self._group):
            e.bind("<Return>", lambda _=None: self._save())

        self._error_lbl = ctk.CTkLabel(self, text="", font=F(11), text_color=T.RED, anchor="w")
        self._error_lbl.grid(row=2, column=0, sticky="ew", padx=24, pady=(4, 0))
        self._cancel_btn = ctk.CTkButton(
            self, text="Cancelar edição", command=self._cancel_edit, width=110, height=26,
            corner_radius=6, fg_color="transparent", hover_color=T.CARD2,
            text_color=T.MUTED, font=F(11))

        self._list = ctk.CTkScrollableFrame(
            self, fg_color="transparent",
            scrollbar_button_color=T.BORDER, scrollbar_button_hover_color=T.MUTED)
        self._list.grid(row=3, column=0, sticky="nsew", padx=16, pady=(4, 0))
        self._list.grid_columnconfigure(0, weight=1)

        ctk.CTkLabel(
            self, font=F(11), text_color=T.MUTED, justify="left", anchor="w", wraplength=740,
            text="Valem só para saídas, nas próximas importações. Se duas regras servirem, "
                 "vence a que tem valor; depois, a de texto mais longo.",
        ).grid(row=4, column=0, sticky="ew", padx=24, pady=(8, 18))

    # ------------------------------------------------------------------
    def _fill(self, keywords: str = "", amount: str = "") -> None:
        for entry, value in ((self._keywords, keywords), (self._amount, amount)):
            entry.delete(0, "end")
            if value:
                entry.insert(0, value)
        self._keywords.focus()

    def _edit(self, rule: dict) -> None:
        self._editing = rule
        amount = rule.get("amount")
        self._fill(rule["keywords"], "" if amount is None else f"{float(amount):.2f}".replace(".", ","))
        self._category.set(rule["category"])
        self._group.set(rule.get("group_name") or "")
        self._error_lbl.configure(text="")
        self._add_btn.configure(text="Salvar")
        self._cancel_btn.grid(row=2, column=0, sticky="e", padx=24, pady=(4, 0))

    def _cancel_edit(self) -> None:
        """Limpa o formulário. O grupo fica, pra cadastrar várias regras seguidas nele."""
        self._editing = None
        self._fill()
        self._error_lbl.configure(text="")
        self._add_btn.configure(text="Adicionar")
        self._cancel_btn.grid_remove()

    def _save(self) -> None:
        if self._add_btn.cget("state") == "disabled":
            return
        keywords = self._keywords.get().strip()
        if not rule_pieces(keywords):
            self._error_lbl.configure(text="Digite o texto que o lançamento precisa conter.")
            return
        try:
            amount = parse_rule_amount(self._amount.get())
        except ValueError:
            self._error_lbl.configure(text="Valor inválido. Use, por exemplo, 100,00.")
            return
        if is_default_group(self._group.get()):
            self._error_lbl.configure(text='"Padrão" é o grupo do app. Escolha outro nome.')
            return
        category = self._category.get()
        same = find_same_rule(self._rules, keywords, amount)
        editing = self._editing
        if editing and same and same["id"] != editing["id"]:
            self._error_lbl.configure(text="Já existe outra regra com esse texto e valor.")
            return
        group = resolve_group(self._rules, self._group.get())
        if group is None and same and not editing:
            group = same.get("group_name")  # repetir a regra não a tira do grupo dela
        target = editing or same
        self._run(lambda: db.save_import_rule(keywords, amount, category, group,
                                              target["id"] if target else None),
                  on_ok=self._cancel_edit)

    def _delete(self, rule: dict) -> None:
        def _deleted():
            if self._editing and self._editing["id"] == rule["id"]:
                self._cancel_edit()
        self._run(lambda: db.delete_import_rule(rule["id"]), on_ok=_deleted)

    def _toggle(self, group: Optional[str]) -> None:
        self._closed ^= {group}
        self._render()

    def _run(self, action: Callable, notify: bool = True, on_ok: Callable = None) -> None:
        """Executa a escrita e relê a lista fora da thread da interface."""
        self._add_btn.configure(state="disabled")
        self._error_lbl.configure(text="")

        def _work():
            try:
                action()
                rules, error = db.get_import_rules(), ""
            except Exception as e:
                rules, error = None, str(e)[:120]
            # Pela janela principal: mesmo se esta fechar antes de terminar, a
            # tela de revisão recebe as regras novas.
            self.master.after(0, lambda: _done(rules, error))

        def _done(rules, error):
            if rules is not None and notify:
                self._on_change(rules)
            if not self.winfo_exists():
                return
            if rules is None:
                self._error_lbl.configure(text=f"Erro nas regras: {error}")
                # Sem a lista carregada, salvar poderia duplicar uma regra
                if notify:
                    self._add_btn.configure(state="normal")
                return
            self._add_btn.configure(state="normal")
            self._rules = rules
            self._render()
            if on_ok:
                on_ok()

        threading.Thread(target=_work, daemon=True).start()

    def _render(self) -> None:
        for w in self._list.winfo_children():
            w.destroy()
        groups = group_rules(self._rules)
        self._group.configure(values=[name for name, _ in groups if name])
        row = 0
        for name, rules in groups:
            self._render_header(row, name, len(rules))
            row += 1
            for r in () if name in self._closed else rules:
                self._render_rule(row, r)
                row += 1

        defaults = default_keywords()
        self._render_header(row, DEFAULT_GROUP, sum(len(terms) for _, terms in defaults))
        if DEFAULT_GROUP in self._closed:
            return
        for text, color in [
            ("Já vêm com o app, para todas as contas. Para mudar um termo, crie uma regra sua "
             "com ele: ela tem prioridade.", T.MUTED),
            *((f"{category}:  {', '.join(terms)}", T.TEXT) for category, terms in defaults),
        ]:
            row += 1
            ctk.CTkLabel(self._list, text=text, font=F(11), text_color=color, anchor="w",
                         justify="left", wraplength=700).grid(
                row=row, column=0, columnspan=4, sticky="ew", padx=16, pady=4)

    def _render_header(self, row: int, name: Optional[str], count: int) -> None:
        ctk.CTkButton(
            self._list,
            text=f"{'▸' if name in self._closed else '▾'}  {name or 'Sem grupo'}  ({count})",
            command=lambda: self._toggle(name), height=30, corner_radius=6, anchor="w",
            fg_color=T.CARD2, hover_color=T.BORDER, text_color=T.TEXT, font=F(12, "bold"),
        ).grid(row=row, column=0, columnspan=4, sticky="ew", padx=4, pady=(8, 2))

    def _render_rule(self, row: int, r: dict) -> None:
        cond = r["keywords"]
        if r.get("amount") is not None:
            cond += f"  e valor {format_currency(float(r['amount']))}"
        ctk.CTkLabel(self._list, text=cond, font=F(12), text_color=T.TEXT,
                     anchor="w", justify="left", wraplength=400).grid(
            row=row, column=0, sticky="ew", padx=(16, 8), pady=2)
        ctk.CTkLabel(self._list, text=f"→  {r['category']}", font=F(12),
                     text_color=T.MUTED, anchor="w").grid(row=row, column=1, sticky="w", padx=8)
        for col, text, color, command in (
            (2, "Editar", T.MUTED, lambda: self._edit(r)),
            (3, "Excluir", T.RED, lambda: self._delete(r)),
        ):
            ctk.CTkButton(
                self._list, text=text, width=60, height=26, corner_radius=6, command=command,
                fg_color="transparent", hover_color=T.CARD2, text_color=color, font=F(11),
            ).grid(row=row, column=col, padx=2)
