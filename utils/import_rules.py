"""Regras do usuário pra categorizar saídas na importação de extrato.

Uma regra casa quando a descrição contém o texto dela e, se a regra tiver
valor, o valor também é igual. Manter em sincronia com
web/src/lib/importRules.ts."""
import re
from typing import List, Optional, Tuple

from parsers.base import strip_accents


# Grupo só de leitura com as palavras-chave do app (parsers/base.py)
DEFAULT_GROUP = "Padrão"


def normalize(text: str) -> str:
    return re.sub(r"\s+", " ", strip_accents(text or "").upper()).strip()


def rule_pieces(keywords: str) -> List[str]:
    """Trechos separados por "*": "*IFD*" → ["IFD"]; "PIX*FULANO" → ["PIX", "FULANO"]."""
    return [p.strip() for p in normalize(keywords).split("*") if p.strip()]


def _cents(value) -> int:
    return round(float(value) * 100)


def rule_matches(rule: dict, description: str, amount: float) -> bool:
    if rule.get("amount") is not None and _cents(rule["amount"]) != _cents(amount):
        return False
    pieces = rule_pieces(rule["keywords"])
    if not pieces:
        return False
    text, pos = normalize(description), 0
    for piece in pieces:
        found = text.find(piece, pos)
        if found < 0:
            return False
        pos = found + len(piece)
    return True


def find_rule(rules: List[dict], description: str, amount: float) -> Optional[dict]:
    """A regra mais específica vence: com valor antes de sem valor, depois o
    texto mais longo, depois a mais recente."""
    hits = [r for r in rules if rule_matches(r, description, amount)]
    return max(hits, default=None, key=lambda r: (
        r.get("amount") is not None, sum(map(len, rule_pieces(r["keywords"]))), r["id"]))


def find_same_rule(rules: List[dict], keywords: str, amount: Optional[float]) -> Optional[dict]:
    """Regra já cadastrada com as mesmas condições (salvar de novo atualiza a que existe)."""
    key = (rule_pieces(keywords), None if amount is None else _cents(amount))
    return next((r for r in rules if key == (
        rule_pieces(r["keywords"]),
        None if r.get("amount") is None else _cents(r["amount"]))), None)


def group_rules(rules: List[dict]) -> List[Tuple[Optional[str], List[dict]]]:
    """(nome do grupo, regras) em ordem alfabética; as sem grupo (None) por último."""
    groups: dict = {}
    for r in rules:
        groups.setdefault(r.get("group_name"), []).append(r)
    return sorted(groups.items(), key=lambda g: (g[0] is None, normalize(g[0] or "")))


def resolve_group(rules: List[dict], raw: str) -> Optional[str]:
    """Nome digitado → grupo já existente (ignora acento/maiúscula) ou um novo; vazio → None."""
    wanted = normalize(raw)
    if not wanted:
        return None
    return next((r["group_name"] for r in rules
                 if r.get("group_name") and normalize(r["group_name"]) == wanted), raw.strip())


def is_default_group(raw: str) -> bool:
    return normalize(raw) == normalize(DEFAULT_GROUP)


def parse_rule_amount(raw: str) -> Optional[float]:
    """"" → None (sem valor). Aceita "110", "110,00", "110.00" e "1.110,00".
    Levanta ValueError se não for um valor positivo."""
    s = (raw or "").replace("R$", "").strip()
    if not s:
        return None
    if "," in s:
        s = s.replace(".", "").replace(",", ".")
    elif not re.search(r"\.\d{1,2}$", s):
        s = s.replace(".", "")
    if not re.fullmatch(r"\d+(\.\d{1,2})?", s) or float(s) <= 0:
        raise ValueError("valor inválido")
    return float(s)
