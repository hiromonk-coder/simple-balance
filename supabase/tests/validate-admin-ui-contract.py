#!/usr/bin/env python3
"""Static contract checks for administrator edit/delete UI safeguards."""
from pathlib import Path
import re

source = Path("simple-balance-family-test.html").read_text(encoding="utf-8")

def function_body(name: str) -> str:
    match = re.search(r"(?:async\s+)?function\s+" + re.escape(name) + r"\s*\([^)]*\)\s*\{", source)
    if not match:
        raise SystemExit(f"FAIL: missing function {name}")
    start = match.end()
    depth = 1
    quote = None
    escaped = False
    i = start
    while i < len(source) and depth:
        ch = source[i]
        if quote:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == quote:
                quote = None
        else:
            if ch in ("'", '"', "`"):
                quote = ch
            elif ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
        i += 1
    if depth:
        raise SystemExit(f"FAIL: unterminated function {name}")
    return source[start:i-1]

labels = function_body("adminEventLabel")
for key, label in {
    "salary": "給与",
    "income": "臨時収入",
    "expense": "支出",
    "loan": "借入",
    "repayment": "借入返済",
}.items():
    if not re.search(r"\b" + key + r"\s*:\s*['\"]" + label + r"['\"]", labels):
        raise SystemExit(f"FAIL: missing or incorrect label for {key}")
if "||'取引'" not in labels:
    raise SystemExit("FAIL: unknown transaction types must have a neutral fallback")

edit = function_body("adminEditTransaction")
delete = function_body("adminDeleteTransaction")
for name, body in (("edit", edit), ("delete", delete)):
    if "adminSubmitTransactionChange" not in body:
        raise SystemExit(f"FAIL: {name} does not use the guarded administrator RPC")
    if "adminEventLabel(" not in body:
        raise SystemExit(f"FAIL: {name} confirmation does not use the shared type label")
    if "member.display_name||member.email" not in body:
        raise SystemExit(f"FAIL: {name} confirmation does not identify the target member")
    if "currency" not in body:
        raise SystemExit(f"FAIL: {name} confirmation does not identify the currency")

if not re.search(r"if\s*\(!confirm\(", edit):
    raise SystemExit("FAIL: edit is missing explicit confirmation")
if not re.search(r"if\s*\(!confirm\(", delete):
    raise SystemExit("FAIL: delete is missing explicit confirmation")
if "削除後は監査記録に残ります" not in delete:
    raise SystemExit("FAIL: delete confirmation must disclose audit logging")
if "ledger.events.length!==before-1" not in delete:
    raise SystemExit("FAIL: delete must require exactly one event to be removed")
if "Number.isSafeInteger(amount)||amount<=0" not in edit:
    raise SystemExit("FAIL: edit must reject non-positive or non-integer amounts")
if "typeValue" not in edit or "!/^[1-5]$/.test(typeValue)" not in edit:
    raise SystemExit("FAIL: edit must restrict the transaction type to five supported choices")
if "const type=event.type==='expense'?'支出':'収入'" in delete:
    raise SystemExit("FAIL: legacy binary type label logic remains in delete confirmation")

print("PASS: administrator correction/deletion confirmation contract")
