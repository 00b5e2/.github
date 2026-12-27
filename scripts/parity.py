#!/usr/bin/env python3
"""Compares what each surface of 00b5e2 can do with the operations of the api, and fails
when one lacks something.

  parity.py                    main of every repository; what may be released
  parity.py --here <folder>    that checkout as it is, with the others: the branch with the
                               same name where there is one, and main where there is not
  parity.py --write            also writes docs/parity.md

Each repository has a surface.json that its own tests write from its code, so nobody keeps
a column by hand. What a surface lacks is allowed only

  - with a written reason, in "not" of its surface.json: the reason lives next to its code;
  - or in scripts/parity-missing.json: what was missing when this began, each with an open
    issue made by then. The list only gets shorter.

A new function goes in a branch with the same name in every repository, so each one is
checked with the others before any is merged. Needs python3, git and gh.
"""
import base64
import datetime
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ORG = "00b5e2"
# name, repository, where its part is in surface.json. None: it does not exist yet. Put the
# repository when it does, and it is compared like the others.
SURFACES = [("Console", "dash", None), ("CLI", "cli", None), ("MCP", "api", "mcp"), ("iPhone", None, None), ("Mac", None, None)]
API = "api"
MIN_REASON = 12


def gh(*args):
    r = subprocess.run(["gh", "api", *args], capture_output=True, text=True)
    if r.returncode:
        if "HTTP 404" in r.stderr:
            return None
        sys.exit(f"parity: GitHub does not answer: {r.stderr.strip()}")
    return json.loads(r.stdout)


def remote(repo, branch):
    """surface.json of a repository, and the branch it came from."""
    for ref in dict.fromkeys([branch, "main"]):
        if ref and (ref == "main" or gh(f"repos/{ORG}/{repo}/branches/{ref}")):
            f = gh(f"repos/{ORG}/{repo}/contents/surface.json?ref={ref}")
            if f:
                return json.loads(base64.b64decode(f["content"])), ref
    sys.exit(f"parity: {ORG}/{repo} has no surface.json")


def issue(name):
    m = re.fullmatch(r"([\w./-]+)#(\d+)", name)
    return gh(f"repos/{m[1]}/issues/{m[2]}") if m else None


def by_operation(part, operations):
    """{operation: value}, from keys that are operations or calls ("GET /v1/x/{}/y")."""
    ids = {o["id"] for o in operations}
    out, unknown = {}, []
    for key, value in part.items():
        if key in ids:
            found = key
        else:
            fits = [o for o in operations if fit(o["call"], key)]
            # /invites/accept is itself before it is an /invites/{id}.
            fits.sort(key=lambda o: o["call"].count("{"))
            found = fits[0]["id"] if fits else None
        if found is None:
            unknown.append(key)
        elif isinstance(value, list):
            out[found] = out.get(found, []) + value
        else:
            out[found] = value
    return out, unknown


def fit(call, key):
    a, b = call.split("/"), key.split("/")
    return len(a) == len(b) and all(x == y or x.startswith("{") for x, y in zip(a, b))


def compare(operations, surfaces, missing, look_up):
    """The rows of the table and what is wrong. surfaces: {name: {"does", "not"} or None}."""
    wrong, cells, calls = [], {}, {o["id"]: o["call"] for o in operations}
    day = missing.get("until", "")
    known = missing.get("missing", {})
    for name, s in surfaces.items():
        if s is None:
            continue
        does, odd = by_operation(s.get("does", {}), operations)
        why, odd2 = by_operation(s.get("not", {}), operations)
        wrong += [f"{name}: the api has no {k}" for k in odd + odd2]
        for o in calls:
            gap = known.get(o, {}).get(name)
            if o in does:
                cells[o, name] = ", ".join(f"`{x}`" for x in sorted(does[o]))
                if o in why:
                    wrong.append(f"{name}: it does {o} and also says why not")
                if gap:
                    wrong.append(f"{name}: it does {o} now. Take it out of parity-missing.json, and close {gap}")
            elif o in why:
                cells[o, name] = f"no: {why[o]}"
                if len(str(why[o]).strip()) < MIN_REASON:
                    wrong.append(f"{name}: {o} needs a reason that can be read, not {why[o]!r}")
            elif gap:
                cells[o, name] = f"**missing**, {gap}"
                i = look_up(gap)
                if not i:
                    wrong.append(f"{name}: {o} is missing, and {gap} does not exist")
                elif i["state"] != "open":
                    wrong.append(f"{name}: {o} is still missing, and {gap} is closed")
                elif i["created_at"][:10] > day:
                    wrong.append(f"{name}: {o} is missing. {gap} is newer than the list ({day}), that only gets shorter")
            else:
                cells[o, name] = "**missing**"
                wrong.append(f"{name}: {calls[o]} ({o}) is missing. Build it, or write why not in \"not\" of its surface.json")
    for o, where in known.items():
        for name in where:
            if o not in calls or surfaces.get(name) is None:
                wrong.append(f"parity-missing.json: there is no {o} in {name}")
    return cells, wrong


def table(operations, surfaces, cells):
    names = list(surfaces)
    out = ["# What each surface can do", "", "Made by `scripts/parity.py --write`. Do not edit it.", "",
           "The rule: all of them can do the same. A **no** says why. What is **missing** has an issue, and nothing new can be missing: `ci-local.sh` fails, and no image is pushed.", "",
           "The operations of admin.00b5e2.com are not here.", ""]
    later = [n for n in names if surfaces[n] is None]
    if later:
        out += [f"Not built yet: {', '.join(later)}.", ""]
    names = [n for n in names if surfaces[n] is not None]
    count = {n: sum(cells[o["id"], n].startswith("**missing") for o in operations) for n in names}
    out += [f"{len(operations)} functions. Missing today: " + ", ".join(f"{n} {c}" for n, c in count.items()) + ".", "",
            "| Function | API | " + " | ".join(names) + " |", "| --- " * (len(names) + 2) + "|"]
    for o in operations:
        cell = lambda s: s.replace("|", "\\|").replace("\n", " ")
        out.append(f"| {cell(o['does'])} | `{o['call']}` | " + " | ".join(cell(cells[o["id"], n]) for n in names) + " |")
    return "\n".join(out) + "\n"


def main():
    args, here, write = sys.argv[1:], None, False
    while args:
        a = args.pop(0)
        if a == "--here" and args:
            here = args.pop(0)
        elif a == "--write":
            write = True
        else:
            print(__doc__)
            sys.exit(0 if a in ("-h", "--help") else 2)
    mine = branch = None
    if here:
        git = lambda *x: subprocess.run(["git", "-C", here, *x], capture_output=True, text=True).stdout.strip()
        mine = re.sub(r"(\.git)?$", "", git("remote", "get-url", "origin")).rsplit("/", 1)[-1]
        branch = os.environ.get("PARITY_BRANCH") or git("rev-parse", "--abbrev-ref", "HEAD")
        branch = None if branch in ("HEAD", "main") else branch
    files, used = {}, []
    for repo in dict.fromkeys([API] + [r for _, r, _ in SURFACES if r]):
        if repo == mine:
            path = os.path.join(here, "surface.json")
            if not os.path.exists(path):
                sys.exit(f"parity: {repo} has no surface.json")
            files[repo], ref = json.load(open(path, encoding="utf-8")), "this copy"
        else:
            files[repo], ref = remote(repo, branch)
        used.append(f"{repo} ({ref})")
    operations = files[API]["operations"]
    surfaces = {n: None if r is None else files[r][part] if part else files[r] for n, r, part in SURFACES}
    missing = json.load(open(os.path.join(HERE, "parity-missing.json"), encoding="utf-8"))
    cells, wrong = compare(operations, surfaces, missing, issue)
    if write:
        with open(os.path.join(HERE, "..", "docs", "parity.md"), "w", encoding="utf-8") as f:
            f.write(table(operations, surfaces, cells))
    print("compared " + ", ".join(used))
    for w in wrong:
        print("FAIL  " + w)
    left = sum(len(v) for v in missing.get("missing", {}).values())
    print(f"{len(operations)} functions, {len(wrong)} problems, {left} known to be missing on {missing.get('until')}")
    sys.exit(1 if wrong else 0)


if __name__ == "__main__":
    main()
