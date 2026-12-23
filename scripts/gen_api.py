"""Writes `docs/api.html` from every package's interface file and doc comments.

    python scripts/gen_api.py            regenerate the page
    python scripts/gen_api.py --check    exit 1 when docs/api.html is stale

The public surface comes from the compiler-certified `pkg.generated.mbti` files;
signatures use those files verbatim, and prose is read from the `///` comments
in the package sources. Every public declaration in every package is rendered
once and the rendered page is verified against the same interface files.
"""

from __future__ import annotations

import html
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "src"
PAGE = ROOT / "docs" / "api.html"
TEMPLATE = ROOT / "scripts" / "api.template.html"

PACKAGES = [
    {
        "slug": "moonir",
        "title": "moonir",
        "dir": "src",
        "path": "moonbitstack/moonir",
        "blurb": "Facade package. Re-exports the shared IR, pass, VM and emitter surface under one import and adds the top-level aliases.",
        "facade": True,
    },
    {
        "slug": "ir",
        "title": "ir",
        "dir": "src/ir",
        "path": "moonbitstack/moonir/ir",
        "blurb": "Arena-backed typed SSA control-flow graph: functions, basic blocks, block parameters, externs, globals, the verifier and the reference interpreter.",
    },
    {
        "slug": "sema",
        "title": "sema",
        "dir": "src/sema",
        "path": "moonbitstack/moonir/sema",
        "blurb": "Semantic analysis base: scope graphs, Hindley-Milner unification with rollback, Kildall dataflow lattices, a Datalog engine and incremental queries.",
    },
    {
        "slug": "pass",
        "title": "pass",
        "dir": "src/pass",
        "path": "moonbitstack/moonir/pass",
        "blurb": "Open optimisation-pass trait, dominator computation, seven concrete passes and the O0 to O3 pipelines built from them.",
    },
    {
        "slug": "vm",
        "title": "vm",
        "dir": "src/vm",
        "path": "moonbitstack/moonir/vm",
        "blurb": "Deterministic register virtual machine with fuel and memory budgets, host calls, safepoints and a single-step debugger session.",
    },
    {
        "slug": "wasm",
        "title": "wasm",
        "dir": "src/wasm",
        "path": "moonbitstack/moonir/wasm",
        "blurb": "Bidirectional WebAssembly binary layer: emits standard modules from SSA and lifts binaries back to SSA.",
    },
    {
        "slug": "ll",
        "title": "ll",
        "dir": "src/ll",
        "path": "moonbitstack/moonir/ll",
        "blurb": "Zero-dependency textual LLVM IR emitter and structural validator.",
    },
    {
        "slug": "isa",
        "title": "isa",
        "dir": "src/isa",
        "path": "moonbitstack/moonir/isa",
        "blurb": "Machine-code carrier shared by JIT and object writers: four ISA backends behind one trait, register allocation with an independent checker, and a tiered JIT.",
    },
    {
        "slug": "obj",
        "title": "obj",
        "dir": "src/obj",
        "path": "moonbitstack/moonir/obj",
        "blurb": "Native object writers for ELF64, Mach-O 64 and PE-COFF64, plus DWARF v5 line-table emission.",
    },
    {
        "slug": "drivers-llvm",
        "title": "drivers/llvm",
        "dir": "src/drivers/llvm",
        "path": "moonbitstack/moonir/drivers/llvm",
        "blurb": "Lifetime-scoped context, module and typed IR builder over the shared SSA core, in the shape of inkwell.",
    },
    {
        "slug": "laws",
        "title": "laws",
        "dir": "src/laws",
        "path": "moonbitstack/moonir/laws",
        "blurb": "Machine-checked invariants over SSA blocks, register bounds, live ranges, headers, stack limits and fuel.",
    },
]

FN_LINE = re.compile(r"^pub fn(?:\[[^\]]*\])?\s+([A-Za-z_]\w*)(?:::(\w+))?\b")
BLOCK_LINE = re.compile(r"^(?:pub(?:\((?:all|open)\))?\s+)?(struct|enum|suberror|trait|type)\s+(\w+)\b")
TYPE_LINE = re.compile(r"^(?:pub\s+)?type\s+(\w+)\b")
USING_LINE = re.compile(r"^pub using @(\w+)\s*\{(.*)\}\s*$")


def read(path: pathlib.Path) -> str:
    return path.read_text(encoding="utf-8")


def inline(text: str) -> str:
    body = html.escape(" ".join(text.split()), quote=False)
    body = re.sub(r"`([^`]+)`", r"<code>\1</code>", body)
    return body


def prose(text: str) -> str:
    if not text or not text.strip():
        return ""
    out: list[str] = []
    for paragraph in re.split(r"\n\s*\n", text.strip()):
        lines = [line.strip() for line in paragraph.splitlines() if line.strip()]
        if lines:
            out.append(f"<p>{inline(' '.join(lines))}</p>")
    return "\n".join(out)


def anchor(key: str) -> str:
    return key.replace("::", "-")


def source_docs(pkg_dir: pathlib.Path) -> dict[str, str]:
    """Doc comments attached to public declarations in one package."""
    docs: dict[str, str] = {}
    for path in sorted(pkg_dir.glob("*.mbt")):
        if path.name.endswith(("_test.mbt", "_wbtest.mbt")):
            continue
        pending: list[str] = []
        for line in read(path).splitlines():
            stripped = line.strip()
            if stripped == "///|":
                pending = []
                continue
            if stripped.startswith("///"):
                pending.append(stripped[3:].strip())
                continue
            if stripped.startswith("#") or not stripped:
                continue
            match = re.match(
                r"^(?:pub(?:\((?:all|open)\))?\s+)?(?:fn(?:\[[^\]]*\])?\s+|struct\s+|enum\s+|suberror\s+|trait\s+|type\s+)?([A-Za-z_]\w*(?:::[A-Za-z_]\w*)?)\b",
                stripped,
            )
            if match and pending:
                docs[match.group(1)] = " ".join(pending)
            pending = []
    return docs


def parse_mbti(pkg: dict) -> list[dict]:
    """Public declarations in one package, in mbti order with re-exports pulled out."""
    mbti = ROOT / pkg["dir"] / "pkg.generated.mbti"
    text = read(mbti)
    docs = source_docs(ROOT / pkg["dir"])
    items: list[dict] = []
    reexports: list[dict] = []
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        line = lines[i]
        if line.startswith("pub using @"):
            joined = line
            while not joined.rstrip().endswith("}") and i + 1 < len(lines):
                i += 1
                joined += " " + lines[i].strip()
            match = USING_LINE.match(joined.strip())
            if match:
                alias = match.group(1)
                for token in match.group(2).split(","):
                    token = token.strip()
                    if not token:
                        continue
                    word = re.split(r"\s+", token)[-1]
                    reexports.append({"name": word, "alias": alias, "raw": token})
            i += 1
            continue

        match = FN_LINE.match(line)
        if match:
            owner, method = match.group(1), match.group(2)
            full = f"{owner}::{method}" if method else owner
            items.append(
                {
                    "kind": "method" if method else "fn",
                    "name": full,
                    "display": full,
                    "sig": line.strip(),
                    "members": [],
                    "private": False,
                    "doc": docs.get(full, ""),
                }
            )
            i += 1
            continue

        match = BLOCK_LINE.match(line)
        if match:
            kind, name = match.group(1), match.group(2)
            members: list[str] = []
            private = False
            sig = line.strip()
            if line.rstrip().endswith("{"):
                i += 1
                while i < len(lines) and not lines[i].startswith("}"):
                    member = lines[i].strip()
                    if member:
                        if member.startswith("// private fields"):
                            private = True
                        elif not member.startswith("//"):
                            members.append(member)
                    i += 1
            items.append(
                {
                    "kind": kind,
                    "name": name,
                    "display": name,
                    "sig": sig,
                    "members": members,
                    "private": private,
                    "doc": docs.get(name, ""),
                }
            )
            i += 1
            continue

        match = TYPE_LINE.match(line)
        if match:
            name = match.group(1)
            items.append(
                {
                    "kind": "type",
                    "name": name,
                    "display": name,
                    "sig": line.strip(),
                    "members": [],
                    "private": False,
                    "doc": docs.get(name, ""),
                }
            )
            i += 1
            continue

        i += 1
    return {"meta": pkg, "items": items, "reexports": reexports}


def render_members(item: dict) -> str:
    if item["private"] and not item["members"]:
        return '<p class="api-note">Opaque handle; its fields are private. Construct it through the methods listed in this section.</p>'
    if not item["members"]:
        return ""
    rows = "".join(
        f'<li><code>{html.escape(member, quote=False)}</code></li>'
        for member in item["members"]
    )
    note = '<p class="api-note">Opaque handle; its fields are private.</p>' if item["private"] else ""
    return note + f'<ul class="api-members">{rows}</ul>'


def render_entry(item: dict) -> str:
    key = item["name"]
    entry_id = anchor(key)
    kind = item["kind"]
    text = html.escape(key, quote=False)
    lines = [f'<article class="api-entry api-{kind}" id="{entry_id}" data-pkg-entry="{entry_id}">']
    lines.append(
        '<header class="api-entry-head">'
        f'<span class="api-kind">{kind}</span>'
        f'<h3 class="api-name">{text}</h3>'
        f'<a class="api-permalink" href="#{entry_id}" aria-label="Permalink to {text}">#{entry_id}</a>'
        "</header>"
    )
    lines.append(f'<pre class="api-sig"><code>{html.escape(item["sig"], quote=False)}</code></pre>')
    body = prose(item["doc"])
    if body:
        lines.append(body)
    members = render_members(item)
    if members:
        lines.append(members)
    lines.append("</article>")
    return "\n".join(lines)


def render() -> str:
    parsed = [parse_mbti(pkg) for pkg in PACKAGES]
    canonical: dict[str, str] = {}
    for package in parsed[1:]:
        for item in package["items"]:
            if item["name"] in canonical:
                sys.exit(
                    f"gen_api: duplicate public name {item['name']} in {package['meta']['slug']} and {canonical[item['name']]}"
                )
            canonical[item["name"]] = package["meta"]["slug"]

    # The root package is a facade: its expanded `pub fn` lines and `pub using`
    # aliases are links to the owning package's entry, never duplicate entries.
    facade = parsed[0]
    facade_refs: list[dict] = []
    for item in facade["items"]:
        owner = canonical.get(item["name"])
        if owner:
            facade_refs.append({"name": item["name"], "alias": owner})
        else:
            facade_refs.append({"name": item["name"], "alias": "moonir", "orphan": item})
    facade_refs.extend(facade["reexports"])
    parsed[0] = {"meta": facade["meta"], "items": [], "reexports": facade_refs}

    seen: dict[str, str] = {}
    total = 0
    nav_parts: list[str] = []
    body_parts: list[str] = []

    for index, package in enumerate(parsed, start=1):
        meta = package["meta"]
        items = package["items"]
        reexports = package["reexports"]
        slug = meta["slug"]
        if index > 1:
            for item in items:
                seen[item["name"]] = slug

        nav_parts.append(
            f'<div class="api-band-link">'
            f'<a class="api-band-title" href="#pkg-{slug}">{html.escape(meta["title"])}</a>'
        )
        if items:
            nav_parts.append("<ul>")
            for item in items:
                nav_parts.append(
                    f'<li><a href="#{anchor(item["name"])}">{html.escape(item["display"])}</a></li>'
                )
            nav_parts.append("</ul>")
        nav_parts.append("</div>")

        body_parts.append(f'<section class="api-band" id="pkg-{slug}" data-pkg="{slug}">')
        body_parts.append(
            '<header class="api-band-head">'
            f'<span class="band-index">{index:02d}</span>'
            f'<div><h2>{html.escape(meta["title"])}</h2></div>'
            f'<p class="band-path">{html.escape(meta["path"])}</p>'
            f'<p>{inline(meta["blurb"])}</p>'
            "</header>"
        )
        if reexports:
            body_parts.append('<p class="subhead">Re-exported types and traits</p>')
            body_parts.append('<div class="api-reexports">')
            for entry in reexports:
                name = html.escape(entry["name"], quote=False)
                body_parts.append(
                    f'<a class="api-reexport" href="#{anchor(entry["name"])}">{name}'
                    f' <small>from @{html.escape(entry["alias"])}</small></a>'
                )
            body_parts.append("</div>")
            total += len(reexports)
        for item in items:
            body_parts.append(render_entry(item))
            total += 1
        body_parts.append("</section>")

    page = read(TEMPLATE)
    page = page.replace("<!-- api-nav -->", "\n".join(nav_parts))
    page = page.replace("<!-- api-body -->", "\n".join(body_parts))
    page = page.replace("<!-- api-count -->", str(total))
    check_complete(page, seen, parsed)
    return page


def check_complete(page: str, seen: dict[str, str], parsed: list[dict]) -> None:
    missing = [key for key in seen if f'id="{anchor(key)}"' not in page]
    if missing:
        sys.exit("gen_api: the page has no entry for " + ", ".join(sorted(missing)))
    for package in parsed:
        for item in package["items"]:
            for member in item["members"]:
                token = html.escape(member, quote=False)
                if token not in page:
                    sys.exit(
                        f"gen_api: member {member!r} of {item['name']} not rendered"
                    )
        for entry in package["reexports"]:
            if f">{html.escape(entry['name'], quote=False)}" not in page:
                sys.exit(f"gen_api: re-export {entry['name']} not rendered")
    if page.count('class="api-entry ') != len(seen):
        sys.exit("gen_api: rendered entry count does not match interface count")


def main() -> None:
    page = render()
    if "--check" in sys.argv[1:]:
        if not PAGE.exists() or read(PAGE) != page:
            sys.exit("docs/api.html is out of date; run python3 scripts/gen_api.py")
        print("docs/api.html is up to date")
        return
    PAGE.parent.mkdir(parents=True, exist_ok=True)
    PAGE.write_text(page, encoding="utf-8", newline="\n")
    print(f"docs/api.html written, {len(page.splitlines())} lines")


if __name__ == "__main__":
    main()
