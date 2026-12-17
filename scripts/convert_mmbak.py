#!/usr/bin/env python3
"""
Convert a Realbyte Money Manager (.mmbak SQLite 3) backup into a bro-finance
schema v2 JSON backup ready for Settings -> Backup & Restore -> Restore Backup.

Uses Python 3 standard library only (no external packages).
"""

from __future__ import annotations

import argparse
import calendar
import json
import math
import re
import sqlite3
import sys
import unicodedata
import uuid
from collections import defaultdict
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta, timezone, tzinfo
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

# Fixed deterministic UUIDv5 namespace for bro-finance Money Manager imports.
IMPORT_NAMESPACE = uuid.UUID("7f3b5c1a-4b2e-4f88-9c31-6d4e2a901b52")

# SQLite 3 file magic header
SQLITE_MAGIC = b"SQLite format 3\x00"

# Apple Core Data TIMESTAMP epoch: 2001-01-01T00:00:00Z
CORE_DATA_EPOCH = datetime(2001, 1, 1, tzinfo=timezone.utc)

SUPPORTED_CURRENCIES = {
    "MYR", "USD", "SGD", "AUD", "CAD", "EUR", "GBP",
    "HKD", "THB", "INR", "CNY", "NZD", "PHP", "JPY", "IDR",
}

SUPPORTS_TRANSFER_AS_EXPENSE = {"loan", "savings", "investment"}
DEFAULT_TRANSFER_EXPENSE_CATEGORY: dict[str, str] = {
    "loan": "Bills",
    "savings": "Other",
    "investment": "Other",
}

MONEY_LIMIT = 1_000_000_000_000
MAX_UNIX_SECONDS = 253_402_300_799  # 9999-12-31T23:59:59Z

DEFAULT_ICONS_BY_NAME: dict[str, str] = {
    # Standard bro-finance defaults
    "food": "fork.knife",
    "transportation": "car.fill",
    "apparel": "tshirt.fill",
    "health": "heart.fill",
    "home": "house.fill",
    "bills": "doc.text.fill",
    "bill": "doc.text.fill",
    "entertainment": "ticket.fill",
    "software": "laptopcomputer",
    "gift": "gift.fill",
    "other": "square.grid.2x2.fill",
    "salary": "banknote.fill",
    "bonus": "star.circle.fill",
    "allowance": "dollarsign.circle.fill",
    "dividend": "chart.line.uptrend.xyaxis",
    "refund": "arrow.uturn.backward.circle.fill",
    # Common Money Manager custom categories
    "food delivery": "bag.fill",
    "gadget": "headphones",
    "insurance": "shield.fill",
    "iphone": "iphone",
    "contribution": "heart.circle.fill",
    "tng": "creditcard.fill",
    "rent": "key.fill",
    "payback": "arrow.uturn.backward.circle.fill",
    "bill payback": "arrow.uturn.backward.circle.fill",
    "rebate": "sparkles",
    "borrow": "hand.raised.fill",
    "petty cash": "banknote.fill",
    "japan": "airplane",
    "kl": "building.2.fill",
    "sg": "airplane",
    "household": "house.fill",
    "culture": "book.fill",
    "education": "graduationcap.fill",
    "beauty": "sparkles",
    "social life": "person.2.fill",
}

ASSET_GROUP_TO_KIND: dict[str, str] = {
    "11": "cash",        # Cash
    "1": "bank",         # Accounts
    "3": "bank",         # Debit Card
    "2": "creditCard",   # Card
    "4": "savings",      # Savings
    "5": "loan",         # Loan
    "6": "wallet",       # Top-Up/Prepaid
    "7": "bank",         # Others
    "8": "investment",   # Investments
    "9": "loan",         # Overdrafts
    "10": "bank",        # Insurance
}

ASSET_GROUP_NAME_FALLBACK: dict[str, str] = {
    "cash": "cash",
    "accounts": "bank",
    "debit card": "bank",
    "card": "creditCard",
    "credit card": "creditCard",
    "savings": "savings",
    "loan": "loan",
    "top-up/prepaid": "wallet",
    "investments": "investment",
    "overdrafts": "loan",
}

REPEAT_TYPE_TO_CADENCE: dict[int, str] = {
    1: "monthly",
    2: "weekly",
    3: "yearly",
    4: "biweekly",
    5: "quarterly",
}

INSTALLMENT_RATIO_RE = re.compile(r"\((\d+)\s*/\s*(\d+)\)")
LEADING_TAG_NOISE_RE = re.compile(r"^[#\s]+")


def make_uuid(kind: str, raw_key: str) -> str:
    return str(uuid.uuid5(IMPORT_NAMESPACE, f"{kind}:{raw_key}")).upper()


def nfc_key(text: str) -> str:
    return unicodedata.normalize("NFC", text).strip().casefold()


def has_sqlite_magic_bytes(path: Path) -> bool:
    with path.open("rb") as f:
        return f.read(len(SQLITE_MAGIC)) == SQLITE_MAGIC


def table_exists(cur: sqlite3.Cursor, name: str) -> bool:
    row = cur.execute(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name=? LIMIT 1",
        (name,),
    ).fetchone()
    return row is not None


def column_exists(cur: sqlite3.Cursor, table: str, column: str) -> bool:
    escaped = table.replace('"', '""')
    rows = cur.execute(f'PRAGMA table_info("{escaped}")').fetchall()
    target = column.casefold()
    return any((r[1] or "").casefold() == target for r in rows)


def to_cents(value: float | int | str | None) -> int:
    if value is None:
        return 0
    if isinstance(value, float) and not math.isfinite(value):
        raise ValueError(f"Non-finite monetary value: {value}")
    try:
        dec = Decimal(str(value))
    except InvalidOperation as exc:
        raise ValueError(f"Unparseable monetary value: {value!r}") from exc
    if not dec.is_finite():
        raise ValueError(f"Non-finite monetary value: {value!r}")
    return int((dec * Decimal(100)).quantize(Decimal("1"), rounding=ROUND_HALF_UP))


def format_bro_timestamp(dt: datetime) -> str:
    utc = dt.astimezone(timezone.utc)
    nanos = utc.microsecond * 1000
    return utc.strftime("%Y-%m-%dT%H:%M:%S") + f".{nanos:09d}Z"


def core_data_to_dt(zdate: float | int | None, fallback_date_str: str | None, tz: tzinfo) -> datetime:
    if zdate is not None:
        val = float(zdate)
        if not math.isfinite(val):
            raise ValueError(f"Non-finite Core Data timestamp: {zdate!r}")
        return CORE_DATA_EPOCH + timedelta(seconds=val)
    if fallback_date_str:
        parsed = date.fromisoformat(fallback_date_str[:10])
        return datetime(parsed.year, parsed.month, parsed.day, 12, 0, 0, tzinfo=tz).astimezone(timezone.utc)
    return datetime.now(timezone.utc)


def clean_category_segment(raw: str | None) -> str:
    text = unicodedata.normalize("NFC", raw or "").strip().replace("/", "-")
    text = re.sub(r"\s+", " ", text).strip()
    if not text or text.casefold() == "uncategorized":
        return "Other"
    return text


def normalize_tags(raw_tags: list[str]) -> list[str]:
    """Matches Swift Purchase.normalizeTags (NFC, strip leading '#' & all Unicode whitespace, <= 32 chars, CI dedupe)."""
    seen: set[str] = set()
    result: list[str] = []
    for raw in raw_tags:
        normalized = unicodedata.normalize("NFC", raw or "")
        stripped = LEADING_TAG_NOISE_RE.sub("", normalized)
        tag = stripped[:32].strip()
        key = tag.casefold()
        if tag and key not in seen:
            seen.add(key)
            result.append(tag)
    return result


def pick_category_icon(name: str, kind: str) -> str:
    lowered = nfc_key(name)
    if lowered in DEFAULT_ICONS_BY_NAME:
        return DEFAULT_ICONS_BY_NAME[lowered]
    return "banknote.fill" if kind == "income" else "tag.fill"


def is_active_flag(val: Any) -> bool:
    return val is None or int(val) == 0


def parse_currency_iso(zcurrency_uid: str | None, currency_map: dict[str, str], base_currency: str) -> str:
    if zcurrency_uid and zcurrency_uid in currency_map:
        return currency_map[zcurrency_uid]
    if zcurrency_uid:
        raw_candidate = zcurrency_uid.split("_")[-1] if "_" in zcurrency_uid else zcurrency_uid
        candidate = raw_candidate.strip().upper()
        if len(candidate) == 3 and candidate.isascii() and candidate.isalpha():
            return candidate
    return base_currency


def map_account_kind(group_uid: str | None, group_name: str | None) -> str:
    if group_uid and str(group_uid) in ASSET_GROUP_TO_KIND:
        return ASSET_GROUP_TO_KIND[str(group_uid)]
    if group_name:
        key = nfc_key(group_name)
        if key in ASSET_GROUP_NAME_FALLBACK:
            return ASSET_GROUP_NAME_FALLBACK[key]
    return "bank"


def add_months(d: date, months: int, anchor_day: int) -> date:
    month_index = (d.month - 1) + months
    year = d.year + month_index // 12
    month = (month_index % 12) + 1
    last_day = calendar.monthrange(year, month)[1]
    return date(year, month, min(anchor_day, last_day))


def parse_unix_ms(raw: Any) -> datetime | None:
    if raw is None:
        return None
    try:
        ms = float(raw)
    except (TypeError, ValueError):
        return None
    if not math.isfinite(ms) or ms <= 0:
        return None
    seconds = ms / 1000.0
    if seconds > MAX_UNIX_SECONDS:
        return None
    return datetime.fromtimestamp(seconds, tz=timezone.utc)


def resolve_account_cents(
    row: sqlite3.Row,
    acct_cur: str,
    tx_cur: str,
    base_currency: str,
    warnings: list[str],
) -> int:
    if row["ZAMOUNTACCOUNT"] is not None:
        acct_cents = to_cents(row["ZAMOUNTACCOUNT"])
        if acct_cents != 0:
            return acct_cents
    # Guard against silent data loss if ZAMOUNTACCOUNT is NULL/0 while ZAMOUNTSUB / ZAMOUNT is non-zero.
    if row["ZAMOUNTSUB"] is not None:
        sub_cents = to_cents(row["ZAMOUNTSUB"])
        if sub_cents != 0:
            if tx_cur == acct_cur:
                warnings.append(f"Row {row['ZUID']} had NULL/0 ZAMOUNTACCOUNT; fell back to ZAMOUNTSUB (same currency {acct_cur}).")
                return sub_cents
            raise ValueError(f"Row {row['ZUID']} has NULL/0 ZAMOUNTACCOUNT with cross-currency ZAMOUNTSUB ({tx_cur} != {acct_cur}).")
    if row["ZAMOUNT"] is not None:
        base_cents = to_cents(row["ZAMOUNT"])
        if base_cents != 0:
            if acct_cur == base_currency:
                warnings.append(f"Row {row['ZUID']} had NULL/0 ZAMOUNTACCOUNT; fell back to ZAMOUNT (base currency {base_currency}).")
                return base_cents
            raise ValueError(f"Row {row['ZUID']} has NULL/0 ZAMOUNTACCOUNT with non-base account currency ({acct_cur} != {base_currency}).")
    return 0


@dataclass
class ConversionStats:
    active_accounts: int = 0
    deleted_accounts: int = 0
    categories_expense: int = 0
    categories_income: int = 0
    expenses: int = 0
    incomes: int = 0
    transfers: int = 0
    cross_currency_transfers: int = 0
    balance_adjustments_folded: int = 0
    zero_amount_skipped: int = 0
    negative_flipped: int = 0
    installment_schedules: int = 0
    future_installment_rows_folded: int = 0
    recurring_schedules: int = 0
    tagged_purchases: int = 0
    warnings: list[str] = field(default_factory=list)


def convert_mmbak(
    mmbak_path: Path,
    as_of_date: date,
    installments_mode: str = "schedule",
    deleted_accounts_mode: str = "deleted",
    local_tz: tzinfo | None = None,
) -> tuple[dict[str, Any], ConversionStats, dict[str, int]]:
    """
    Returns (backup_payload, stats, expected_mm_balances_by_account_uuid).
    """
    if local_tz is None:
        local_tz = datetime.now().astimezone().tzinfo or timezone.utc
    stats = ConversionStats()

    if not has_sqlite_magic_bytes(mmbak_path):
        raise ValueError(f"Not a valid SQLite 3 (.mmbak) file: {mmbak_path}")

    conn = sqlite3.connect(f"{mmbak_path.resolve().as_uri()}?mode=ro", uri=True)
    conn.row_factory = sqlite3.Row
    cur = conn.cursor()

    try:
        for required_table in ("ZASSET", "ZINOUTCOME", "ZCATEGORY", "ZCURRENCY"):
            if not table_exists(cur, required_table):
                raise ValueError(f"Not a valid Money Manager (.mmbak) backup: missing table {required_table}")

        # 1. Currencies & base currency
        currency_rows = cur.execute(
            "SELECT ZUID, ZISO, ZRATE, ZISMAINCURRENCY, ZISDEL FROM ZCURRENCY"
        ).fetchall()
        currency_map: dict[str, str] = {}
        base_currency = "MYR"
        exchange_rates: dict[str, float] = {}
        base_matched_rates: set[str] = set()
        for row in currency_rows:
            iso = (row["ZISO"] or "").strip().upper()
            if not iso or row["ZUID"] is None:
                continue
            currency_map[str(row["ZUID"])] = iso
            if is_active_flag(row["ZISDEL"]) and row["ZISMAINCURRENCY"] == 1:
                base_currency = iso
        if base_currency not in SUPPORTED_CURRENCIES:
            raise ValueError(f"Unsupported base currency: {base_currency}")

        for row in currency_rows:
            if not is_active_flag(row["ZISDEL"]):
                continue
            uid = str(row["ZUID"] or "")
            iso = (row["ZISO"] or "").strip().upper()
            rate = row["ZRATE"]
            if iso and iso != base_currency and iso in SUPPORTED_CURRENCIES and rate is not None:
                rate_f = float(rate)
                if math.isfinite(rate_f) and rate_f > 0:
                    if uid.upper().startswith(f"{base_currency}_"):
                        exchange_rates[iso] = rate_f
                        base_matched_rates.add(iso)
                    elif iso not in base_matched_rates:
                        exchange_rates[iso] = rate_f

        # 2. Asset groups
        group_names: dict[str, str] = {}
        if table_exists(cur, "ZASSETGROUP"):
            group_rows = cur.execute("SELECT ZUID, ZASSETGROUPNAME FROM ZASSETGROUP").fetchall()
            group_names = {str(r["ZUID"]): (r["ZASSETGROUPNAME"] or "").strip() for r in group_rows}

        # 3. Active transactions & repeats (to determine referenced deleted accounts)
        all_tx_rows = cur.execute(
            "SELECT * FROM ZINOUTCOME WHERE ZISDEL IS NULL OR ZISDEL = 0 ORDER BY ZDATE ASC, Z_PK ASC"
        ).fetchall()
        repeat_rows = (
            cur.execute(
                "SELECT * FROM ZREPEATTRANSACTION WHERE ZISDEL IS NULL OR ZISDEL = 0 ORDER BY Z_PK ASC"
            ).fetchall()
            if table_exists(cur, "ZREPEATTRANSACTION")
            else []
        )

        referenced_asset_uids: set[str] = set()
        for r in all_tx_rows:
            if r["ZASSETUID"]:
                referenced_asset_uids.add(str(r["ZASSETUID"]))
            if r["ZTOASSETUID"]:
                referenced_asset_uids.add(str(r["ZTOASSETUID"]))
        for r in repeat_rows:
            if r["ZASSETUID"]:
                referenced_asset_uids.add(str(r["ZASSETUID"]))
            if "ZTOASSETUID" in r.keys() and r["ZTOASSETUID"]:
                referenced_asset_uids.add(str(r["ZTOASSETUID"]))

        # 4. Accounts
        has_transfer_expense_col = column_exists(cur, "ZASSET", "ZTRANSFEREXPENSE")
        has_is_reflect_col = column_exists(cur, "ZASSET", "ZISREFLECT")
        asset_sql = (
            "SELECT ZUID, ZNICNAME, ZGROUPUID, ZCURRENCYUID, ZISDEL, ZORDER, "
            f"{'ZTRANSFEREXPENSE' if has_transfer_expense_col else '0 AS ZTRANSFEREXPENSE'}, "
            f"{'ZISREFLECT' if has_is_reflect_col else '0 AS ZISREFLECT'} "
            "FROM ZASSET ORDER BY COALESCE(ZISDEL, 0) ASC, ZORDER ASC, Z_PK ASC"
        )
        asset_rows = cur.execute(asset_sql).fetchall()

        asset_uid_to_uuid: dict[str, str] = {}
        account_currency_by_uid: dict[str, str] = {}
        account_active_by_uid: dict[str, bool] = {}
        account_records: dict[str, dict[str, Any]] = {}
        account_order: list[str] = []
        used_non_deleted_names: set[str] = set()

        for row in asset_rows:
            if row["ZUID"] is None or not str(row["ZUID"]):
                continue
            uid = str(row["ZUID"])
            if uid in asset_uid_to_uuid:
                raise ValueError(f"Duplicate account identifier ({uid}) in Money Manager backup.")
            active = is_active_flag(row["ZISDEL"])
            if not active and uid not in referenced_asset_uids:
                continue

            raw_name = unicodedata.normalize("NFC", row["ZNICNAME"] or "").strip() or f"Account {uid[:6]}"
            is_deleted = (not active) and (deleted_accounts_mode == "deleted")
            is_archived = (not active) and (deleted_accounts_mode == "archived")

            name = raw_name
            if not is_deleted:
                # Ledger.validate requires unique case-insensitive NFC names across non-deleted accounts.
                candidate = name
                suffix = 2
                while nfc_key(candidate) in used_non_deleted_names:
                    candidate = f"{name} (Old {suffix})" if not active else f"{name} {suffix}"
                    suffix += 1
                name = candidate
                used_non_deleted_names.add(nfc_key(name))

            cur_code = parse_currency_iso(row["ZCURRENCYUID"], currency_map, base_currency)
            if cur_code not in SUPPORTED_CURRENCIES:
                raise ValueError(f"Unsupported currency '{cur_code}' on account '{name}'")

            acct_uuid = make_uuid("account", uid)
            grp_uid = str(row["ZGROUPUID"]) if row["ZGROUPUID"] is not None else None
            kind = map_account_kind(grp_uid, group_names.get(grp_uid or ""))
            transfer_as_expense = (kind in SUPPORTS_TRANSFER_AS_EXPENSE) and (int(row["ZTRANSFEREXPENSE"] or 0) == 1)
            include_in_totals = int(row["ZISREFLECT"] or 0) == 0

            record: dict[str, Any] = {
                "id": acct_uuid,
                "name": name,
                "kind": kind,
                "openingBalance": 0,
                "currencyCode": cur_code,
                "isDeleted": is_deleted,
                "isArchived": is_archived,
                "displayAtShortcut": active,
                "includeInTotals": include_in_totals,
                "countTransfersAsExpense": transfer_as_expense,
            }
            if transfer_as_expense:
                record["transferExpenseCategory"] = DEFAULT_TRANSFER_EXPENSE_CATEGORY[kind]

            asset_uid_to_uuid[uid] = acct_uuid
            account_currency_by_uid[uid] = cur_code
            account_active_by_uid[uid] = active
            account_order.append(uid)
            account_records[uid] = record
            if active:
                stats.active_accounts += 1
            else:
                stats.deleted_accounts += 1

        if account_order and stats.active_accounts == 0:
            raise ValueError("Backup has no active accounts (Ledger.validate requires at least one active account).")

        missing_assets = referenced_asset_uids - set(asset_uid_to_uuid.keys())
        if missing_assets:
            raise ValueError(f"Transactions reference unknown asset UIDs: {sorted(missing_assets)}")

        # 5. Categories
        cat_rows = cur.execute(
            "SELECT ZUID, ZPUID, ZNAME, ZDOTYPE, ZISDEL, ZORDER FROM ZCATEGORY ORDER BY ZDOTYPE ASC, ZORDER ASC, Z_PK ASC"
        ).fetchall()
        cat_by_uid = {str(r["ZUID"]): dict(r) for r in cat_rows}

        def resolve_category_path(cat_uid: str | None) -> str:
            if not cat_uid or str(cat_uid) not in cat_by_uid:
                return "Uncategorized"
            c = cat_by_uid[str(cat_uid)]
            leaf = clean_category_segment(c["ZNAME"])
            puid = c["ZPUID"]
            if puid and str(puid) not in ("0", "") and str(puid) in cat_by_uid:
                parent_name = clean_category_segment(cat_by_uid[str(puid)]["ZNAME"])
                if nfc_key(parent_name) == nfc_key(leaf):
                    return parent_name
                return f"{parent_name}/{leaf}"
            return leaf

        # Build active picker CategoryGroupDefinition entries (active parents + their active children)
        active_parents_by_uid: dict[str, dict[str, Any]] = {}
        kept_group_by_key: dict[tuple[str, str], dict[str, Any]] = {}
        category_groups: list[dict[str, Any]] = []

        for r in cat_rows:
            if not is_active_flag(r["ZISDEL"]):
                continue
            puid = r["ZPUID"]
            if puid and str(puid) not in ("0", ""):
                continue
            raw_dotype = str(r["ZDOTYPE"]).strip() if r["ZDOTYPE"] is not None else ""
            if raw_dotype not in ("0", "1"):
                continue
            kind = "income" if raw_dotype == "0" else "expense"
            name = clean_category_segment(r["ZNAME"])
            dedupe_key = (kind, nfc_key(name))
            if dedupe_key in kept_group_by_key:
                # Alias duplicate parent UID to the kept group so its active subcategories are not dropped.
                active_parents_by_uid[str(r["ZUID"])] = kept_group_by_key[dedupe_key]
                continue
            group = {
                "id": make_uuid("category", str(r["ZUID"])),
                "kind": kind,
                "name": name,
                "icon": pick_category_icon(name, kind),
                "subcategories": [],
            }
            kept_group_by_key[dedupe_key] = group
            active_parents_by_uid[str(r["ZUID"])] = group
            category_groups.append(group)

        for r in cat_rows:
            if not is_active_flag(r["ZISDEL"]):
                continue
            puid = str(r["ZPUID"]) if r["ZPUID"] is not None else ""
            if puid not in active_parents_by_uid:
                continue
            parent_group = active_parents_by_uid[puid]
            sub = clean_category_segment(r["ZNAME"])
            existing_keys = {nfc_key(s) for s in parent_group["subcategories"]}
            if nfc_key(sub) not in existing_keys:
                parent_group["subcategories"].append(sub)

        if not any(g["kind"] == "expense" for g in category_groups):
            category_groups.append({
                "id": make_uuid("category", "fallback-expense"),
                "kind": "expense",
                "name": "Other",
                "icon": "square.grid.2x2.fill",
                "subcategories": [],
            })
        if not any(g["kind"] == "income" for g in category_groups):
            category_groups.append({
                "id": make_uuid("category", "fallback-income"),
                "kind": "income",
                "name": "Other",
                "icon": "square.grid.2x2.fill",
                "subcategories": [],
            })

        stats.categories_expense = sum(1 for g in category_groups if g["kind"] == "expense")
        stats.categories_income = sum(1 for g in category_groups if g["kind"] == "income")

        # 6. Tags (ZTAG + ZTXTAG)
        tx_tags: dict[str, list[str]] = defaultdict(list)
        if table_exists(cur, "ZTAG") and table_exists(cur, "ZTXTAG"):
            tag_rows = cur.execute("SELECT ZUID, ZNAME, ZISDEL FROM ZTAG").fetchall()
            tag_name_by_uid = {
                str(r["ZUID"]): (r["ZNAME"] or "").strip()
                for r in tag_rows
                if is_active_flag(r["ZISDEL"]) and not str(r["ZUID"]).startswith("system_")
            }
            for r in cur.execute("SELECT ZTXUID, ZTAGUID, ZISDEL FROM ZTXTAG ORDER BY ZORDERSEQ ASC, Z_PK ASC").fetchall():
                if not is_active_flag(r["ZISDEL"]):
                    continue
                tname = tag_name_by_uid.get(str(r["ZTAGUID"]))
                if tname:
                    tx_tags[str(r["ZTXUID"])].append(tname)

        # Precompute consistent UTC datetime & local calendar date once per transaction row
        tx_dt_by_uid: dict[str, datetime] = {}
        tx_local_date_by_uid: dict[str, date] = {}
        tx_cents_by_uid: dict[str, int] = {}
        for r in all_tx_rows:
            uid = str(r["ZUID"])
            dt = core_data_to_dt(r["ZDATE"], r["ZTXDATESTR"], local_tz)
            tx_dt_by_uid[uid] = dt
            tx_local_date_by_uid[uid] = dt.astimezone(local_tz).date()
            acct_cur = account_currency_by_uid[str(r["ZASSETUID"])]
            tx_cur = parse_currency_iso(r["ZCURRENCYUID"], currency_map, acct_cur)
            tx_cents_by_uid[uid] = resolve_account_cents(r, acct_cur, tx_cur, base_currency, stats.warnings)

        # 7. Option B: Detect active future installment series (ZCARDDIVIDEUID)
        converted_future_tx_uids: set[str] = set()
        schedules: list[dict[str, Any]] = []

        if installments_mode == "schedule":
            divide_groups: dict[str, list[sqlite3.Row]] = defaultdict(list)
            for r in all_tx_rows:
                duid = (r["ZCARDDIVIDEUID"] or "").strip()
                if duid and duid != "0" and str(r["ZDO_TYPE"]) in ("0", "1"):
                    divide_groups[duid].append(r)

            for duid, rows in divide_groups.items():
                rows_sorted = sorted(rows, key=lambda r: (tx_dt_by_uid[str(r["ZUID"])], r["Z_PK"]))
                past_rows = [r for r in rows_sorted if tx_local_date_by_uid[str(r["ZUID"])] <= as_of_date]
                future_rows = [r for r in rows_sorted if tx_local_date_by_uid[str(r["ZUID"])] > as_of_date]
                if not future_rows:
                    continue

                first = future_rows[0]
                asset_uid = str(first["ZASSETUID"])
                acct_cur = account_currency_by_uid[asset_uid]

                # Validate uniformity across future rows (account, type, category, amount, currency, content, memo)
                asset_uids = {str(r["ZASSETUID"]) for r in future_rows}
                do_types = {str(r["ZDO_TYPE"]) for r in future_rows}
                cat_uids = {str(r["ZCATEGORYUID"]) for r in future_rows}
                amounts = {tx_cents_by_uid[str(r["ZUID"])] for r in future_rows}
                tx_curs = {parse_currency_iso(r["ZCURRENCYUID"], currency_map, acct_cur) for r in future_rows}
                contents = {(r["ZCONTENT"] or "").strip() for r in future_rows}
                memos = {(r["ZMEMO"] or "").strip() for r in future_rows}

                if (
                    len(asset_uids) != 1
                    or len(do_types) != 1
                    or len(cat_uids) != 1
                    or len(amounts) != 1
                    or tx_curs != {acct_cur}
                    or len(contents) != 1
                    or len(memos) != 1
                    or not account_active_by_uid.get(asset_uid, False)
                ):
                    stats.warnings.append(
                        f"Installment series {duid} is non-uniform, cross-currency, or on inactive account; keeping future rows as posted transactions."
                    )
                    continue

                amt_cents = next(iter(amounts))
                if not (1 <= amt_cents <= MONEY_LIMIT):
                    continue

                past_dates_local = [tx_local_date_by_uid[str(r["ZUID"])] for r in past_rows]
                future_dates_local = [tx_local_date_by_uid[str(r["ZUID"])] for r in future_rows]
                if past_dates_local and max(past_dates_local) >= future_dates_local[0]:
                    stats.warnings.append(
                        f"Installment series {duid} has overlapping past/future dates; keeping future rows as posted transactions."
                    )
                    continue

                # Use max day across the series so month-end plans (e.g. 31st landing on Feb 28) keep anchor_day=31
                all_dates_local = past_dates_local + future_dates_local
                anchor_day = max(d.day for d in all_dates_local)
                cadence_ok = all(
                    add_months(future_dates_local[0], idx, anchor_day) == future_dates_local[idx]
                    for idx in range(len(future_dates_local))
                )
                if not cadence_ok:
                    stats.warnings.append(
                        f"Installment series {duid} does not follow exact monthly cadence; keeping future rows as posted transactions."
                    )
                    continue

                # Determine total & completed installments consistently with actual remaining/past rows
                parsed_total = None
                for r in rows_sorted:
                    m = INSTALLMENT_RATIO_RE.search(r["ZCARDDIVIDEMONTHSTR"] or "")
                    if m:
                        parsed_total = int(m.group(2))
                        break
                actual_row_count = len(past_rows) + len(future_rows)
                if parsed_total is not None and parsed_total == actual_row_count:
                    total_installments = parsed_total
                    completed_installments = len(past_rows)
                else:
                    total_installments = actual_row_count
                    completed_installments = len(past_rows)
                    if parsed_total is not None and parsed_total != actual_row_count:
                        stats.warnings.append(
                            f"Installment series {duid} label says {parsed_total} total but has {actual_row_count} active rows; using {completed_installments}/{total_installments}."
                        )
                if total_installments < 2 or not (0 <= completed_installments <= total_installments):
                    continue

                # Pick clean human title: ZCONTENT/ZMEMO -> tag -> category leaf
                cat_path = resolve_category_path(first["ZCATEGORYUID"])
                cat_leaf = cat_path.split("/")[-1]
                series_tags = normalize_tags(
                    [t for r in future_rows for t in tx_tags.get(str(r["ZUID"]), [])]
                )
                raw_content = (first["ZCONTENT"] or "").strip()
                raw_memo = (first["ZMEMO"] or "").strip()
                if raw_content and raw_memo:
                    sched_title = f"{raw_content} · {raw_memo}"
                elif raw_content:
                    sched_title = raw_content
                elif raw_memo:
                    sched_title = raw_memo
                elif series_tags:
                    sched_title = series_tags[0]
                else:
                    sched_title = cat_leaf

                if series_tags:
                    stats.warnings.append(
                        f"Installment schedule '{sched_title}' ({completed_installments}/{total_installments}) had tag(s) {series_tags}; RecurringSchedule has no tags field, so tag is reflected in title."
                    )

                next_due_dt = tx_dt_by_uid[str(first["ZUID"])]
                handled_keys = sorted({d.strftime("%Y-%m-%d") for d in past_dates_local})

                schedules.append({
                    "id": make_uuid("installment", duid),
                    "scheduleType": "installment",
                    "kind": "income" if str(first["ZDO_TYPE"]) == "0" else "expense",
                    "title": sched_title,
                    "category": cat_path,
                    "accountID": asset_uid_to_uuid[asset_uid],
                    "amount": amt_cents,
                    "cadence": "monthly",
                    "anchorDay": anchor_day,
                    "nextDueDate": format_bro_timestamp(next_due_dt),
                    "totalInstallments": total_installments,
                    "completedInstallments": completed_installments,
                    "autoPost": False,
                    "isActive": True,
                    "handledOccurrenceKeys": handled_keys,
                })
                for r in future_rows:
                    converted_future_tx_uids.add(str(r["ZUID"]))
                stats.installment_schedules += 1
                stats.future_installment_rows_folded += len(future_rows)

        # 8. Pair transfers (ZDO_TYPE='3' + ZDO_TYPE='4')
        t3_rows = [r for r in all_tx_rows if str(r["ZDO_TYPE"]) == "3"]
        t4_rows = [r for r in all_tx_rows if str(r["ZDO_TYPE"]) == "4"]
        t4_by_uid: dict[str, sqlite3.Row] = {}
        t4_by_trans_uid: dict[str, list[sqlite3.Row]] = defaultdict(list)
        for r in t4_rows:
            t4_by_uid[str(r["ZUID"])] = r
            tuid = str(r["ZTXUIDTRANS"] or "").strip()
            if tuid and tuid != "0":
                t4_by_trans_uid[tuid].append(r)

        matched_t4_uids: set[str] = set()
        transfer_pairs: list[tuple[sqlite3.Row, sqlite3.Row]] = []

        def is_reversed_pair(out_row: sqlite3.Row, in_row: sqlite3.Row) -> bool:
            return (
                str(in_row["ZASSETUID"]) == str(out_row["ZTOASSETUID"])
                and str(in_row["ZTOASSETUID"]) == str(out_row["ZASSETUID"])
            )

        for out_row in t3_rows:
            trans_uid = str(out_row["ZTXUIDTRANS"] or "").strip()
            in_row = None
            if trans_uid and trans_uid != "0":
                direct = t4_by_uid.get(trans_uid)
                if direct is not None and str(direct["ZUID"]) not in matched_t4_uids and is_reversed_pair(out_row, direct):
                    in_row = direct
                elif trans_uid in t4_by_trans_uid:
                    candidates = [
                        c for c in t4_by_trans_uid[trans_uid]
                        if str(c["ZUID"]) not in matched_t4_uids and is_reversed_pair(out_row, c)
                    ]
                    # Prefer exact ZDATE match if multiple candidates share ZTXUIDTRANS
                    exact_date = [c for c in candidates if c["ZDATE"] == out_row["ZDATE"]]
                    if exact_date:
                        in_row = exact_date[0]
                    elif candidates:
                        in_row = candidates[0]
            if in_row is None:
                # Fallback: match by (ZDATE, reversed asset UIDs, closest ZAMOUNT)
                fallback_candidates = [
                    c for c in t4_rows
                    if str(c["ZUID"]) not in matched_t4_uids
                    and c["ZDATE"] == out_row["ZDATE"]
                    and is_reversed_pair(out_row, c)
                ]
                if fallback_candidates:
                    fallback_candidates.sort(
                        key=lambda c: abs(to_cents(c["ZAMOUNT"]) - to_cents(out_row["ZAMOUNT"]))
                    )
                    in_row = fallback_candidates[0]
            if in_row is None:
                raise ValueError(f"Unmatched transfer-out row: {out_row['ZUID']} ({out_row['ZTXDATESTR']})")
            matched_t4_uids.add(str(in_row["ZUID"]))
            transfer_pairs.append((out_row, in_row))

        unmatched_t4 = [r for r in t4_rows if str(r["ZUID"]) not in matched_t4_uids]
        if unmatched_t4:
            raise ValueError(f"Found {len(unmatched_t4)} unmatched transfer-in rows")

        # 9. Compute expected raw Money Manager account balances (for strict parity check)
        expected_mm_balances_by_uuid: dict[str, int] = defaultdict(int)
        for r in all_tx_rows:
            uid = str(r["ZUID"])
            if uid in converted_future_tx_uids:
                continue
            auid = str(r["ZASSETUID"])
            auuid = asset_uid_to_uuid[auid]
            cents = tx_cents_by_uid[uid]
            dtype = str(r["ZDO_TYPE"])
            if dtype in ("0", "4", "7"):
                expected_mm_balances_by_uuid[auuid] += cents
            elif dtype in ("1", "3", "8"):
                expected_mm_balances_by_uuid[auuid] -= cents
            else:
                raise ValueError(f"Unexpected ZDO_TYPE={dtype} on row {uid}")

        # 10. Build purchases & fold ZDO_TYPE 7/8 into openingBalance
        purchases: list[dict[str, Any]] = []

        def build_title(content: str | None, memo: str | None, fallback: str, div_str: str | None = None) -> str:
            c = unicodedata.normalize("NFC", content or "").strip()
            m = unicodedata.normalize("NFC", memo or "").strip()
            d = (div_str or "").strip()
            if c and m:
                base = f"{c} · {m}"
            elif c:
                base = c
            elif m:
                base = m
            else:
                base = fallback
            if d and d not in base:
                base = f"{base} {d}"
            return base.strip() or fallback

        for r in all_tx_rows:
            uid = str(r["ZUID"])
            if uid in converted_future_tx_uids:
                continue
            dtype = str(r["ZDO_TYPE"])
            if dtype in ("3", "4"):
                continue  # Handled via transfer_pairs below

            auid = str(r["ZASSETUID"])
            cents = tx_cents_by_uid[uid]

            if dtype == "7":
                account_records[auid]["openingBalance"] += cents
                stats.balance_adjustments_folded += 1
                continue
            if dtype == "8":
                account_records[auid]["openingBalance"] -= cents
                stats.balance_adjustments_folded += 1
                continue

            if dtype not in ("0", "1"):
                raise ValueError(f"Unsupported ZDO_TYPE={dtype} on row {uid}")

            if cents == 0:
                stats.zero_amount_skipped += 1
                continue

            kind = "income" if dtype == "0" else "expense"
            cat_path = resolve_category_path(r["ZCATEGORYUID"])

            if cents < 0:
                cents = abs(cents)
                kind = "income" if kind == "expense" else "expense"
                cat_path = "Refund" if kind == "income" else "Other"
                stats.negative_flipped += 1

            if not (1 <= cents <= MONEY_LIMIT):
                raise ValueError(f"Transaction {uid} amount {cents} exceeds MONEY_LIMIT.")

            tags = normalize_tags(tx_tags.get(uid, []))
            if tags:
                stats.tagged_purchases += 1

            cat_leaf = cat_path.split("/")[-1]
            div_str = (r["ZCARDDIVIDEMONTHSTR"] or "").strip()
            title_fallback = tags[0] if (div_str and tags) else cat_leaf
            title = build_title(r["ZCONTENT"], r["ZMEMO"], title_fallback, div_str if div_str else None)

            dt = tx_dt_by_uid[uid]
            purchase: dict[str, Any] = {
                "id": make_uuid("purchase", uid),
                "kind": kind,
                "title": title,
                "category": cat_path,
                "tags": tags,
                "accountID": asset_uid_to_uuid[auid],
                "total": cents,
                "date": format_bro_timestamp(dt),
                "shares": [],
                "repayments": [],
                "receipts": [],
            }

            # Cross-currency expense/income (where transaction currency != account currency)
            acct_cur = account_currency_by_uid[auid]
            tx_cur = parse_currency_iso(r["ZCURRENCYUID"], currency_map, acct_cur)
            sub_cents = abs(to_cents(r["ZAMOUNTSUB"]))
            if tx_cur != acct_cur and tx_cur in SUPPORTED_CURRENCIES and (1 <= sub_cents <= MONEY_LIMIT):
                fx_rate = float(Decimal(cents) / Decimal(sub_cents))
                if math.isfinite(fx_rate) and fx_rate > 0:
                    purchase["originalCurrency"] = tx_cur
                    purchase["originalTotal"] = sub_cents
                    purchase["exchangeRate"] = fx_rate

            purchases.append(purchase)
            if kind == "expense":
                stats.expenses += 1
            else:
                stats.incomes += 1

        # Add paired transfers
        for out_row, in_row in transfer_pairs:
            src_uid = str(out_row["ZASSETUID"])
            dst_uid = str(in_row["ZASSETUID"])
            src_cents = tx_cents_by_uid[str(out_row["ZUID"])]
            dst_cents = tx_cents_by_uid[str(in_row["ZUID"])]

            if src_cents == 0 and dst_cents == 0:
                stats.zero_amount_skipped += 1
                continue
            if not (1 <= src_cents <= MONEY_LIMIT) or not (1 <= dst_cents <= MONEY_LIMIT):
                raise ValueError(
                    f"Out-of-range transfer pair {out_row['ZUID']}/{in_row['ZUID']}: {src_cents} -> {dst_cents}"
                )
            if src_uid == dst_uid:
                account_records[src_uid]["openingBalance"] += (dst_cents - src_cents)
                stats.warnings.append(f"Skipped self-transfer on {account_records[src_uid]['name']} ({out_row['ZTXDATESTR']}).")
                continue

            src_cur = account_currency_by_uid[src_uid]
            dst_cur = account_currency_by_uid[dst_uid]
            merged_tags = normalize_tags(
                tx_tags.get(str(out_row["ZUID"]), []) + tx_tags.get(str(in_row["ZUID"]), [])
            )
            if merged_tags:
                stats.tagged_purchases += 1

            content = (out_row["ZCONTENT"] or "").strip() or (in_row["ZCONTENT"] or "").strip()
            memo = (out_row["ZMEMO"] or "").strip() or (in_row["ZMEMO"] or "").strip()
            title = build_title(content, memo, "Transfer")
            dt = tx_dt_by_uid[str(out_row["ZUID"])]

            transfer_key = f"{out_row['ZUID']}:{in_row['ZUID']}"
            purchase = {
                "id": make_uuid("transfer", transfer_key),
                "kind": "transfer",
                "title": title,
                "category": "Transfer",
                "tags": merged_tags,
                "accountID": asset_uid_to_uuid[src_uid],
                "destinationAccountID": asset_uid_to_uuid[dst_uid],
                "total": src_cents,
                "date": format_bro_timestamp(dt),
                "shares": [],
                "repayments": [],
                "receipts": [],
            }
            if src_cur != dst_cur or src_cents != dst_cents:
                purchase["destinationTotal"] = dst_cents
                if src_cur != dst_cur:
                    stats.cross_currency_transfers += 1

            purchases.append(purchase)
            stats.transfers += 1

        purchases.sort(key=lambda p: (p["date"], p["id"]))

        # 11. Repeating transactions (ZREPEATTRANSACTION)
        for r in repeat_rows:
            ruid = str(r["ZUID"])
            auid = str(r["ZASSETUID"])
            if not account_active_by_uid.get(auid, False):
                stats.warnings.append(f"Skipped recurring rule {ruid} referencing deleted account.")
                continue
            raw_dtype = str(r["ZDOTYPE"]).strip() if r["ZDOTYPE"] is not None else ""
            if raw_dtype not in ("0", "1"):
                stats.warnings.append(f"Skipped recurring rule {ruid} with unsupported ZDOTYPE={r['ZDOTYPE']}.")
                continue
            repeat_type = int(r["ZREPEATTYPE"]) if r["ZREPEATTYPE"] is not None else None
            cadence = REPEAT_TYPE_TO_CADENCE.get(repeat_type) if repeat_type is not None else None
            if not cadence:
                stats.warnings.append(f"Skipped recurring rule {ruid} with unsupported ZREPEATTYPE={r['ZREPEATTYPE']}.")
                continue
            acct_cur = account_currency_by_uid[auid]
            repeat_cur = parse_currency_iso(r["ZCURRENCYUID"], currency_map, acct_cur)
            amt_cents = to_cents(r["ZAMOUNTSUB"])
            if repeat_cur != acct_cur:
                stats.warnings.append(
                    f"Skipped recurring rule {ruid}: rule currency ({repeat_cur}) differs from account currency ({acct_cur})."
                )
                continue
            if not (1 <= amt_cents <= MONEY_LIMIT):
                stats.warnings.append(f"Skipped recurring rule {ruid}: out-of-range amount {amt_cents}.")
                continue
            next_dt = parse_unix_ms(r["ZNEXTDATE"])
            if next_dt is None:
                stats.warnings.append(f"Skipped recurring rule {ruid}: invalid or missing ZNEXTDATE={r['ZNEXTDATE']!r}.")
                continue
            anchor_day = next_dt.astimezone(local_tz).day

            cat_path = resolve_category_path(r["ZCATEGORYUID"])
            cat_leaf = cat_path.split("/")[-1]
            title = (r["ZPAYEE"] or "").strip() or (r["ZMEMO"] or "").strip() or cat_leaf

            sched: dict[str, Any] = {
                "id": make_uuid("repeat", ruid),
                "scheduleType": "recurring",
                "kind": "income" if raw_dtype == "0" else "expense",
                "title": title,
                "category": cat_path,
                "accountID": asset_uid_to_uuid[auid],
                "amount": amt_cents,
                "cadence": cadence,
                "anchorDay": anchor_day,
                "nextDueDate": format_bro_timestamp(next_dt),
                "completedInstallments": 0,
                "autoPost": False,
                "isActive": True,
                "handledOccurrenceKeys": [],
            }
            end_dt = parse_unix_ms(r["ZENDDATE"])
            if end_dt is not None:
                sched["endDate"] = format_bro_timestamp(end_dt)

            schedules.append(sched)
            stats.recurring_schedules += 1

        # Verify openingBalance bounds across all accounts
        for uid in account_order:
            ob = account_records[uid]["openingBalance"]
            if not (-MONEY_LIMIT <= ob <= MONEY_LIMIT):
                raise ValueError(f"Account '{account_records[uid]['name']}' openingBalance {ob} exceeds MONEY_LIMIT.")

        accounts_list = [account_records[uid] for uid in account_order]
        ledger = {
            "currencyCode": base_currency,
            "accounts": accounts_list,
            "purchases": purchases,
            "schedules": schedules,
            "exchangeRates": exchange_rates,
            "categories": category_groups,
            "monthStartDay": 1,
            "budgets": [],
            "savingsGoals": [],
            "investmentValuations": [],
            "retiredIDs": [],
        }
        backup = {
            "schemaVersion": 2,
            "exportedAt": format_bro_timestamp(datetime.now(timezone.utc)),
            "appVersion": "0.4.0-mmbak-import",
            "ledger": ledger,
        }
        return backup, stats, dict(expected_mm_balances_by_uuid)
    finally:
        conn.close()


def verify_converted_backup(
    backup: dict[str, Any],
    expected_balances: dict[str, int],
) -> tuple[bool, list[str], list[tuple[str, str, bool, int, int]]]:
    """
    Independently computes cashFlowBalance for every account from the converted JSON
    and verifies domain invariants and 100% cent-exact parity with expected_balances from SQLite.
    """
    errors: list[str] = []
    ledger = backup["ledger"]
    accounts = ledger["accounts"]
    purchases = ledger["purchases"]

    if accounts and not any(not a["isDeleted"] and not a["isArchived"] for a in accounts):
        errors.append("No active accounts found in converted ledger.")

    for code, rate in ledger["exchangeRates"].items():
        if code not in SUPPORTED_CURRENCIES or not math.isfinite(rate) or rate <= 0:
            errors.append(f"Invalid exchange rate for {code}: {rate}")

    seen_ids: set[str] = set()
    for group in (accounts, purchases, ledger["schedules"], ledger["budgets"], ledger["categories"]):
        for item in group:
            iid = item["id"]
            if iid in seen_ids:
                errors.append(f"Duplicate UUID detected: {iid}")
            seen_ids.add(iid)

    computed: dict[str, int] = {}
    acct_map = {}
    for a in accounts:
        ob = int(a["openingBalance"])
        if not (-MONEY_LIMIT <= ob <= MONEY_LIMIT):
            errors.append(f"Out-of-range openingBalance {ob} on account {a['name']}")
        computed[a["id"]] = ob
        acct_map[a["id"]] = a

    for p in purchases:
        kind = p["kind"]
        aid = p["accountID"]
        total = int(p["total"])
        if not (1 <= total <= MONEY_LIMIT):
            errors.append(f"Out-of-range total {total} on purchase {p['id']}")
        if p.get("originalTotal") is not None and not (1 <= int(p["originalTotal"]) <= MONEY_LIMIT):
            errors.append(f"Out-of-range originalTotal on purchase {p['id']}")
        if p.get("tags", []) != normalize_tags(p.get("tags", [])):
            errors.append(f"Non-normalized tags on purchase {p['id']}: {p.get('tags')}")
        if kind == "expense":
            computed[aid] -= total
        elif kind == "income":
            computed[aid] += total
        elif kind == "transfer":
            did = p["destinationAccountID"]
            raw_dest = p.get("destinationTotal")
            if raw_dest is not None and not (1 <= int(raw_dest) <= MONEY_LIMIT):
                errors.append(f"Out-of-range destinationTotal {raw_dest} on transfer {p['id']}")
            dtotal = int(raw_dest) if raw_dest is not None else total
            computed[aid] -= total
            computed[did] += dtotal
            if acct_map[aid]["currencyCode"] != acct_map[did]["currencyCode"] and raw_dest is None:
                errors.append(f"Cross-currency transfer {p['id']} missing destinationTotal")

    rows: list[tuple[str, str, bool, int, int]] = []
    for a in accounts:
        aid = a["id"]
        exp = expected_balances.get(aid, 0)
        got = computed[aid]
        rows.append((a["name"], a["currencyCode"], a["isDeleted"], exp, got))
        if exp != got:
            errors.append(
                f"Balance mismatch for '{a['name']}' ({a['currencyCode']}): expected={exp} cents, got={got} cents"
            )

    return len(errors) == 0, errors, rows


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Convert a Money Manager (.mmbak) SQLite backup into bro-finance schema v2 JSON."
    )
    parser.add_argument("input", type=Path, help="Path to .mmbak file")
    parser.add_argument("-o", "--output", type=Path, required=True, help="Output .json path")
    parser.add_argument(
        "--as-of",
        default=None,
        help="Cutoff date YYYY-MM-DD for separating past vs future installments (default: today in --tz)",
    )
    parser.add_argument(
        "--installments",
        choices=("schedule", "posted"),
        default="schedule",
        help="Handle active future installments as 'schedule' (Option B, default) or 'posted' (Option A)",
    )
    parser.add_argument(
        "--deleted-accounts",
        choices=("deleted", "archived"),
        default="deleted",
        help="Mark deleted historical accounts as soft-deleted (default) or archived",
    )
    parser.add_argument(
        "--tz",
        default=None,
        help="IANA timezone name (e.g. Asia/Kuala_Lumpur) for schedule dates/anchor days (default: system local tz)",
    )
    args = parser.parse_args()

    local_tz: tzinfo = ZoneInfo(args.tz) if args.tz else (datetime.now().astimezone().tzinfo or timezone.utc)
    as_of_date = date.fromisoformat(args.as_of) if args.as_of else datetime.now(local_tz).date()

    backup, stats, expected_balances = convert_mmbak(
        mmbak_path=args.input,
        as_of_date=as_of_date,
        installments_mode=args.installments,
        deleted_accounts_mode=args.deleted_accounts,
        local_tz=local_tz,
    )

    ok, errors, balance_rows = verify_converted_backup(backup, expected_balances)
    if not ok:
        print("VERIFICATION FAILED:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(backup, indent=2, ensure_ascii=False, sort_keys=True, allow_nan=False) + "\n",
        encoding="utf-8",
    )

    print(f"Converted: {args.input} -> {args.output}")
    print(f"Cutoff date (--as-of): {as_of_date.isoformat()} | TZ: {local_tz} | Installments mode: {args.installments}")
    print(
        f"Accounts: {stats.active_accounts} active + {stats.deleted_accounts} historical ({args.deleted_accounts})"
    )
    print(
        f"Categories: {stats.categories_expense} expense groups, {stats.categories_income} income groups"
    )
    print(
        f"Transactions: {len(backup['ledger']['purchases'])} total "
        f"({stats.expenses} expenses, {stats.incomes} incomes, {stats.transfers} transfers "
        f"[{stats.cross_currency_transfers} cross-currency], {stats.tagged_purchases} tagged)"
    )
    print(
        f"Adjustments: {stats.balance_adjustments_folded} balance diffs folded into openingBalance, "
        f"{stats.zero_amount_skipped} zero-amount skipped, {stats.negative_flipped} negative flipped"
    )
    print(
        f"Schedules: {len(backup['ledger']['schedules'])} total "
        f"({stats.installment_schedules} installment [{stats.future_installment_rows_folded} future rows], "
        f"{stats.recurring_schedules} recurring)"
    )
    if stats.warnings:
        print("Warnings:")
        for w in stats.warnings:
            print(f"  ! {w}")

    print("\nActive account balance parity (Money Manager vs bro-finance JSON):")
    for name, cur_code, is_del, exp, got in balance_rows:
        if not is_del:
            print(f"  {name:14s} ({cur_code}): MM={exp / 100:12.2f} | JSON={got / 100:12.2f} | OK")
    deleted_checked = sum(1 for _, _, is_del, _, _ in balance_rows if is_del)
    print(f"  (+ {deleted_checked}/{deleted_checked} historical deleted accounts verified 100% cent-exact)")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
