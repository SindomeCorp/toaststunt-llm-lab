#!/usr/bin/env python3
"""Upgrade a stock Lab feature in place, preserving the account and feature number."""
import argparse
import hashlib
import json
import os
import re
import shutil
import time

from install import BOOTSTRAP, HERE, Console, definitions, fixture_properties, one_line, program, stub

STATE = HERE.parent / "state"
# Exact stock bodies from the initial, batch and comparison releases.
PREVIOUS = {
    "dispatch": {
        "0b9bd79d85d655976d9f29e3fd41aadeddf9128c289ffe0777d4f94d9683f297",
        "5e42e7245f689f604e7b189acb638bc7522cb7d95ca81ef7c0e3a31adc04c2ec",
        "82c8f9a4a23572fbbd74ded98a512df07f98faa5c957eb0dc84fe4761decd35f",
    },
    "inspection_properties": {
        "1ddf55d875163c3fecad3d1be540514337b583faf7a24f4eaa277d84cb6006a8",
        "271450eb11ccb59fc33f439b68e9275bcd345b36a1acbd5229d77b58ebff5220",
    },
}


def checkpoint(c):
    db = STATE / "toastcore.db.new"
    inode = db.stat().st_ino if db.exists() else None
    c.evaluate(f'dump_database(); notify(player, "{BOOTSTRAP}true");')
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if db.exists() and db.stat().st_ino != inode and db.stat().st_size:
            return db
        time.sleep(0.2)
    raise RuntimeError("Checkpoint did not finish")


def snapshot(c, obj, name):
    return c.evaluate(
        f'f = {obj}; v = "{name}"; info = verb_info(f, v); '
        f'notify(player, "{BOOTSTRAP}" + generate_json({{info, verb_args(f,v), verb_code(f,v)}}));'
    )


def upgrade(c, account, apply):
    if not re.fullmatch(r"#[0-9]+", account):
        raise ValueError("Invalid installed programmer")
    info = c.evaluate(one_line(f'''who = {account};
if (!player.wizard || !who.programmer || who.owner != who || who.name != "LabProgrammer")
  raise(E_PERM, "Expected stock Lab programmer.");
endif
found = {{}};
for f in (who.features)
  if (valid(f) && f.owner == who && f.name == "MOO MCP Feature" && f.mcp_programmer == who)
    found = {{@found, {{f, verbs(f), properties(f), is_clear_property(who, "size_quota"), who.wizard}}}};
  endif
endfor
notify(player, "{BOOTSTRAP}" + generate_json(found));'''))
    if len(info) != 1:
        raise RuntimeError("Expected one attached stock feature")
    obj, verbs, props, clear, wizard = info[0]
    if not re.fullmatch(r"#[0-9]+", obj):
        raise RuntimeError("Invalid feature")
    if any(p.startswith("fixture_") for p in props) or any(v.startswith("fixture_") for v in verbs):
        raise RuntimeError("Fixture installation found. Check hello and the feature before continuing.")
    plan = []
    for name, args, body in definitions():
        before = None
        if name in verbs:
            if name not in PREVIOUS:
                continue
            before = snapshot(c, obj, name)
            digest = hashlib.sha256("\n".join(before[2]).encode()).hexdigest()
            if before[:2] != [[account, "rxd", name], args] or digest not in PREVIOUS[name]:
                raise RuntimeError(f"Unrecognized {name}. Preserve local changes and upgrade manually.")
        elif name in ("dispatch", "@mcp"):
            raise RuntimeError("Missing stock dispatcher")
        plan.append((name, args, body, before))
    plan.sort(key=lambda row: row[0] == "dispatch")
    print(f"Feature {obj}, programmer {account}, wizard: {bool(wizard)}, initialize inherited quota: {bool(clear and not wizard)}")
    print("Add fixture properties and program", ", ".join(row[0] for row in plan))
    if not apply:
        return
    backup = STATE / f"before-fixtures-{time.time_ns()}.db"
    shutil.copyfile(checkpoint(c), backup)
    print("Saved pre-upgrade checkpoint", backup, flush=True)
    c.evaluate(one_line(f'''f = {obj}; who = {account};
if (!who.wizard && is_clear_property(who, "size_quota")) who.size_quota = who.size_quota; endif
{fixture_properties(False)}
notify(player, "{BOOTSTRAP}true");'''))
    for name, args, body, before in plan:
        if before is None:
            c.evaluate(stub(obj, account, name, args))
        elif snapshot(c, obj, name) != before:
            raise RuntimeError(f"{name} changed during upgrade")
        program(c, obj, account, name, args, body)
    c.evaluate(f'{obj}.fixture_enabled = 1; notify(player, "{BOOTSTRAP}true");')
    checkpoint(c)
    print("Installed. Run python3 verify-mcp.py with the updated bridge.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="Checkpoint, install and enable Lab fixtures")
    args = parser.parse_args()
    os.umask(0o077)
    if (STATE / "server-only").exists():
        parser.error("Use the manual procedure for a custom world.")
    credentials = json.loads((STATE / "credentials.json").read_text())
    with Console("127.0.0.1", int((STATE / "port").read_text()), "Wizard", credentials["wizard_password"]) as wizard:
        upgrade(wizard, (STATE / "mcp-installed").read_text().strip(), args.apply)
