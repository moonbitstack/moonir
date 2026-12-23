"""Static checks for the moonir documentation site, README and workflows.

    python scripts/check_site.py

Covers what markup, stylesheets, scripts and the generated reference can answer
on their own: English-only content, shared navigation, four-state theme
controls, custom scrollbar containment, selection and drag guards, the generated
API reference, logo shape, README links, workflow wiring and snippet markers.
Runtime rendering is verified in a browser separately.
"""

from __future__ import annotations

import html
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
ASSETS = DOCS / "assets"
PAGES = ["index.html", "guide.html", "api.html", "workbench.html"]
FAILURES: list[str] = []


def fail(message: str) -> None:
    FAILURES.append(message)


def read(path: pathlib.Path) -> str:
    return path.read_text(encoding="utf-8")


def require(condition: bool, message: str) -> None:
    if not condition:
        fail(message)


CJK_EMOJI = re.compile(
    "[\u3000-\u303f\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff"
    "\uff00-\uffef\U0001f000-\U0001faff\u2600-\u27bf]"
)


def check_english(path: pathlib.Path) -> None:
    text = read(path)
    hit = CJK_EMOJI.search(text)
    if hit:
        line = text[: hit.start()].count("\n") + 1
        fail(
            f"{path.relative_to(ROOT).as_posix()}:{line}: non-English or emoji character {hit.group(0)!r}"
        )


def css_rules(css: str):
    for match in re.finditer(r"([^{}]+)\{([^{}]*)\}", css):
        selector = " ".join(match.group(1).split())
        yield selector, match.group(2)


def strip_block(css: str, marker: str) -> str:
    start = css.find(marker)
    while start != -1:
        brace = css.find("{", start)
        if brace == -1:
            return css
        depth = 0
        end = brace
        while end < len(css):
            if css[end] == "{":
                depth += 1
            elif css[end] == "}":
                depth -= 1
                if depth == 0:
                    end += 1
                    break
            end += 1
        css = css[:start] + css[end:]
        start = css.find(marker)
    return css


def check_css() -> None:
    css = read(ASSETS / "site.css")

    require(
        "user-select: none" in css and "-webkit-user-select: none" in css,
        "site.css: missing user-select: none base rule",
    )
    for part in ("pre", "code", "input", "textarea"):
        require(part in css, f"site.css: missing text selection override for {part}")
    require("user-select: text" in css, "site.css: missing user-select: text for code and inputs")
    require("-webkit-user-drag: none" in css, "site.css: missing -webkit-user-drag: none")
    require(
        "font-variant-ligatures: no-contextual" in css,
        "site.css: missing font-variant-ligatures: no-contextual",
    )
    require(
        "@supports selector(::-webkit-scrollbar)" in css,
        "site.css: missing @supports selector(::-webkit-scrollbar) block",
    )
    require(
        "@supports not selector(::-webkit-scrollbar)" in css,
        "site.css: missing @supports not selector(::-webkit-scrollbar) block",
    )
    require("::-webkit-scrollbar-thumb" in css, "site.css: missing custom scrollbar thumb rules")
    require("at-top" in css, "site.css: missing at-top scrollbar hiding rule")
    require("prefers-reduced-motion: reduce" in css, "site.css: missing reduced-motion block")
    require("minmax(0, 1fr)" in css, "site.css: missing minmax(0, 1fr) grid tracks")
    require("overflow-wrap: anywhere" in css, "site.css: missing overflow-wrap: anywhere")
    require(
        re.search(r"@media\s*\(\s*width\s*<=", css) is not None,
        "site.css: missing range-syntax mobile media query",
    )
    require("scroll-behavior: smooth" in css, "site.css: missing smooth scrolling")
    require('data-theme="dark"' in css or "[data-theme=\"dark\"]" in css, "site.css: missing dark theme")
    require("prefers-color-scheme: dark" in css, "site.css: missing dark fallback")
    require("color-mix(" in css, "site.css: missing color-mix usage")
    for token in (
        ".anatomy",
        ".pass-tape",
        ".sheet-index",
        ".dump-key",
        ".byte-dump",
        ".ticket-stack",
        ".foot-colophon",
        ".anatomy-paper",
        ".margin-note",
    ):
        require(token in css, f"site.css: missing {token} styling")
    require("is-printing" in css, "site.css: missing proof listing reprint animation")
    require("prefers-reduced-motion: reduce" in css, "site.css: missing reduced-motion rule for new motion")

    # The tractor-hole strips are punched into the sheet and scroll with it;
    # the sticky header carries its own pinned pair at the same 1320px gate.
    edge = re.search(
        r"body::before,\s*body::after,\s*\.deck-head::before,\s*\.deck-head::after\s*\{([^}]*)\}",
        css,
    )
    require(edge is not None, "site.css: missing shared paper-edge strip rule")
    require(
        "position: absolute" in edge.group(1),
        "site.css: paper-edge strips must be absolute so they scroll with the sheet",
    )
    require(
        "position: fixed" not in edge.group(1),
        "site.css: paper-edge strips must not be fixed to the viewport",
    )
    require(
        re.search(r"body\s*\{[^}]*position:\s*relative", css) is not None,
        "site.css: body must be positioned so the edge strips span the sheet",
    )
    require(
        re.search(r"\.deck-head\s*\{[^}]*position:\s*sticky", css) is not None,
        "site.css: header must be sticky so its pinned holes hold still",
    )
    require(
        re.search(r"body::before,\s*body::after\s*\{\s*z-index:\s*15;", css) is not None,
        "site.css: sheet edge strips must sit below the sticky header",
    )
    require(
        re.search(
            r"@media\s*\(width\s*>=\s*1320px\)\s*\{[^}]*\.deck-head::before", css
        )
        is not None,
        "site.css: header paper-edge strips must share the 1320px breakpoint",
    )

    outside = strip_block(css, "@supports not selector(::-webkit-scrollbar)")
    for token in ("scrollbar-width", "scrollbar-color"):
        require(
            token not in outside,
            f"site.css: {token} appears outside @supports not selector(::-webkit-scrollbar)",
        )

    for selector, body in css_rules(css):
        if selector.startswith("@") or selector.endswith("%"):
            continue
        if "border-left" in body:
            fail(f"site.css: border-left used in rule {selector[:60]!r}")
        if "border-top" in body and "border-radius" in body:
            fail(f"site.css: border-top with border-radius in rule {selector[:60]!r}")

    for path in list(DOCS.glob("*.html")) + list(ASSETS.glob("*.js")):
        text = read(path)
        for token in ("scrollbar-width", "scrollbar-color"):
            require(
                token not in text,
                f"{path.relative_to(ROOT).as_posix()}: {token} must stay in the CSS @supports block",
            )


def check_assets() -> None:
    logo = read(ASSETS / "logo.svg")
    require(logo.lstrip().startswith("<svg"), "logo.svg: must start with <svg")
    require('xmlns="http://www.w3.org/2000/svg"' in logo, "logo.svg: missing xmlns")
    require("viewBox=" in logo, "logo.svg: missing viewBox")
    require("<path" in logo, "logo.svg: missing vector path")
    require('id="moonir-logo-title"' in logo, "logo.svg: missing accessible title")
    require('<clipPath id="logoclip">' in logo and 'clip-path="url(#logoclip)"' in logo, "logo.svg: ruled lines must be clipped to the torn slip")
    require('fill="#F6EFDD"' in logo, "logo.svg: expected cream listing slip")
    require('fill="#221B14" opacity=".18"' in logo, "logo.svg: expected the slip's offset shadow")
    require('stroke="#221B14"' in logo, "logo.svg: expected ink-brushed lettering")
    require('fill="#B43C24"' in logo and 'stroke="#B43C24"' in logo, "logo.svg: expected the red-pencil dot and underline")
    require('stroke-width="11.6"' in logo and 'stroke-linecap="round"' in logo, "logo.svg: expected confident round-capped ir strokes")
    require('M48.8 55.0C47.6 67.5 45.2 83.0 43.2 95.6' in logo, "logo.svg: expected the flowing i stem")
    require('M73.6 69.0C72.8 54.0 84.6 45.6 103.6 51.4' in logo, "logo.svg: expected the sweeping r shoulder")
    require("<filter" not in logo, "logo.svg: hand-drawn strokes must be paths, not filters")
    require("<rect" not in logo, "logo.svg: must not use a box container")
    require("<image" not in logo, "logo.svg: must be vector shapes only")

    for asset in ("logo.svg", "site.css", "theme.js", "site.js", "home.js", "workbench.js", "api.js"):
        require((ASSETS / asset).exists(), f"docs/assets/{asset}: missing")

    theme = read(ASSETS / "theme.js")
    for token in (
        "sessionStorage",
        "scheduled",
        "system",
        "prefers-color-scheme",
        "Intl.DateTimeFormat",
        "timeZone",
        "data-theme-set",
        "data-tz",
    ):
        require(token in theme, f"theme.js: missing {token}")

    site = read(ASSETS / "site.js")
    for token in (
        "at-top",
        "dragstart",
        "preventDefault",
        "ctrlKey",
        "metaKey",
        "selectNodeContents",
        "data-copy",
        "moonirInk",
        "data-ink",
        "trackSections",
        ".sheet-index a",
        ".rail-list a",
        "is-current",
    ):
        require(token in site, f"site.js: missing {token}")

    home = read(ASSETS / "home.js")
    for token in (
        "../engine/moonir.js",
        "moonir_run",
        "moonir_presets",
        "moonir_run(",
        "hero-stamp",
        "anatomy-title",
        "dump-legend",
        "is-printing",
    ):
        require(token in home, f"home.js: missing {token}")
    require("moonir_run(" in home, "home.js: must call the compiled engine")
    require("VERIFIED" in home and "IR MATCH" in home, "home.js: missing verdict stamps")

    workbench = read(ASSETS / "workbench.js")
    for token in (
        "../engine/moonir.js",
        "moonir_run(",
        "moonir_presets(",
        "renderCfg",
        "hexDump",
        "moonir_run(source",
    ):
        require(token in workbench, f"workbench.js: missing {token}")

    api_js = read(ASSETS / "api.js")
    require("api-filter" in api_js, "api.js: missing filter wiring")
    require("api-band-title" in api_js and "is-current" in api_js, "api.js: missing package scroll spy")


def check_pages() -> None:
    nav_sets: dict[str, set[str]] = {}

    for name in PAGES:
        path = DOCS / name
        require(path.exists(), f"docs/{name}: missing page")
        if not path.exists():
            continue
        text = read(path)
        require(text.lstrip().lower().startswith("<!doctype html>"), f"docs/{name}: missing doctype")
        require('<html lang="en"' in text, f"docs/{name}: missing <html lang=\"en\">")
        require('charset="utf-8"' in text, f"docs/{name}: missing charset")
        require('name="viewport"' in text, f"docs/{name}: missing viewport meta")
        require("<title>" in text, f"docs/{name}: missing title")
        require('name="description"' in text, f"docs/{name}: missing description")
        require('rel="icon"' in text, f"docs/{name}: missing favicon link")
        require(
            "data:image/svg+xml" in text and "xmlns='http://www.w3.org/2000/svg'" in text,
            f"docs/{name}: favicon data URI must carry xmlns in single quotes",
        )
        require('href="assets/site.css"' in text, f"docs/{name}: missing shared stylesheet")
        require('src="assets/theme.js"' in text, f"docs/{name}: missing theme script")
        require('src="assets/site.js"' in text, f"docs/{name}: missing shared site script")

        header = text.split("</header>", 1)[0]
        require('src="assets/logo.svg"' in header, f"docs/{name}: header logo missing")
        nav = re.search(r'<nav class="deck-nav"[^>]*>(.*?)</nav>', header, re.S)
        require(nav is not None, f"docs/{name}: missing primary nav")
        if nav:
            hrefs = set(re.findall(r'href="([^"]+)"', nav.group(1)))
            for needed in (
                "./index.html",
                "./guide.html",
                "./api.html",
                "./workbench.html",
                "https://github.com/moonbitstack/moonir",
            ):
                require(needed in hrefs, f"docs/{name}: nav missing {needed}")
            nav_sets[name] = hrefs
        footer = text.split("<footer", 1)[-1]
        require("https://github.com/moonbitstack/moonir" in footer, f"docs/{name}: footer missing GitHub link")
        require(
            "https://mooncakes.io/docs/moonbitstack/moonir" in footer,
            f"docs/{name}: footer missing Mooncakes link",
        )
        require("mailto:" not in text, f"docs/{name}: unexpected mailto link")
        require("foot-colophon" in footer, f"docs/{name}: footer missing colophon")

        for state in ("system", "light", "dark", "scheduled"):
            require(
                f'data-theme-set="{state}"' in text,
                f"docs/{name}: missing theme state {state}",
            )
        require("data-tz" in text and 'id="tz-zones"' in text, f"docs/{name}: missing IANA timezone input")

        for src in re.findall(r'<script[^>]+src="([^"]+)"', text):
            require(not src.startswith("http"), f"docs/{name}: external script {src} not allowed")
        for href in re.findall(r'<link[^>]+href="([^"]+)"', text):
            if href.startswith("http"):
                allowed = ("https://fonts.googleapis.com", "https://fonts.gstatic.com")
                require(
                    any(href == host or href.startswith(host + "/") for host in allowed),
                    f"docs/{name}: external stylesheet {href} not allowed",
                )

        check_english(path)

    if len(nav_sets) == len(PAGES):
        first = next(iter(nav_sets.values()))
        for name, hrefs in nav_sets.items():
            require(hrefs == first, f"docs/{name}: primary nav differs from other pages")

    index = read(DOCS / "index.html")
    for token in (
        "assets/home.js",
        "job-ticket",
        "ticket-stack",
        "hero-presets",
        "hero-stamp",
        "hero-verdict",
        "rack-mem2reg",
        "rack-egraph",
        "rack-licm",
        "rack-regalloc",
        "pass-tape",
        "anatomy",
        "data-term=\"slot\"",
        "data-term=\"opcode\"",
        "data-term=\"operand\"",
        "data-term=\"type\"",
        "data-term=\"term\"",
        "margin-note",
        "ledger",
        "ledger-feed",
        "wasm-dump",
        "dump-legend",
        "data-sec=\"type\"",
        "data-sec=\"code\"",
        "sheet-index",
        "foot-colophon",
        'data-ink',
    ):
        require(token in index, f"index.html: missing {token}")
    require(index.count('class="tok ') == 6, "index.html: expected six live anatomy tokens")
    require(index.count('class="dump-line"') == 3, "index.html: expected three byte-dump rows")
    require(index.count('class="bx ') == 48, "index.html: expected 48 span-wrapped Wasm bytes")
    require(index.count("sheet-index") >= 1 and index.count('href="#anatomy"') >= 1, "index.html: missing sheet index links")
    require(
        re.search(r'<pre[^>]*data-lang="mbt"', index) is not None,
        "index.html: missing compile-checked code block",
    )
    for name in ("moonir", "sema", "pass", "vm", "wasm", "ll", "isa", "obj", "drivers/llvm", "laws"):
        require(f'href="./api.html#pkg-{name.replace("/", "-")}"' in index, f"index.html: missing ledger link for {name}")

    guide = read(DOCS / "guide.html")
    snippets = re.findall(r'<pre[^>]*data-lang="mbt"', guide)
    outputs = re.findall(r'<pre[^>]*data-lang="text"', guide)
    require(len(snippets) >= 7, f"guide.html: expected at least 7 code blocks, found {len(snippets)}")
    require(len(outputs) >= 7, f"guide.html: expected at least 7 output blocks, found {len(outputs)}")
    require(guide.count('class="chapter-head"') >= 7, "guide.html: expected at least 7 chapters")
    require("chapter-rail" in guide, "guide.html: missing chapter rail")

    workbench = read(DOCS / "workbench.html")
    for token in (
        "assets/workbench.js",
        'id="deck-source"',
        'id="arg-input"',
        'id="cfg-before"',
        'id="cfg-after"',
        'id="llvm-out"',
        'id="wasm-hex"',
        'id="regalloc-body"',
        'id="eval-meter"',
        'id="preset-tabs"',
        'id="deck-error"',
        'id="run-btn"',
        "data-flag=\"mem2reg\"",
        "data-flag=\"licm\"",
        "data-flag=\"dce\"",
    ):
        require(token in workbench, f"workbench.html: missing {token}")
    require(workbench.count("data-flag=") >= 7, "workbench.html: expected seven pass switches")

    api = read(DOCS / "api.html")
    require('id="api-filter"' in api, "api.html: missing reference filter")
    require("assets/api.js" in api, "api.html: missing api script")
    require('class="api-band"' in api, "api.html: missing reference bands")
    for pkg in ("moonir", "ir", "sema", "pass", "vm", "wasm", "ll", "isa", "obj", "drivers-llvm", "laws"):
        require(f'id="pkg-{pkg}"' in api, f"api.html: missing package section {pkg}")


def mbti_files() -> list[pathlib.Path]:
    return sorted(
        p for p in (ROOT / "src").rglob("pkg.generated.mbti") if "examples" not in p.parts
    )


def public_items(mbti: pathlib.Path) -> list[str]:
    items: list[str] = []
    for line in read(mbti).splitlines():
        match = re.match(r"(?:pub(?:\((?:all|open)\))?\s+)?(?:struct|enum|suberror|trait)\s+(\w+)", line)
        if match:
            items.append(match.group(1))
            continue
        match = re.match(r"(?:pub\s+)?type\s+(\w+)", line)
        if match:
            items.append(match.group(1))
            continue
        match = re.match(r"pub fn(?:\[[^\]]*\])?\s+(\w+(?:::\w+)?)", line)
        if match:
            items.append(match.group(1))
    return items


def check_api() -> None:
    api = read(DOCS / "api.html")
    entries = len(re.findall(r'<article class="api-entry ', api))
    canonical: list[str] = []
    for mbti in mbti_files():
        if mbti.parent == ROOT / "src":
            continue
        for item in public_items(mbti):
            canonical.append(item)
            require(
                f'id="{item.replace("::", "-")}"' in api,
                f"api.html: missing entry for {item} from {mbti.parent.name}",
            )
    require(
        entries == len(canonical),
        f"api.html: {entries} entries for {len(canonical)} canonical public items",
    )

    # Every field, variant and trait method declared inside a type block in
    # every interface file has to appear inside the rendered page.
    block_re = re.compile(
        r"^(?:pub(?:\((?:all|open)\))?\s+)?(?:struct|enum|suberror|trait|type)\s+\w+.*\{$"
    )
    for mbti in mbti_files():
        in_block = False
        for line in read(mbti).splitlines():
            if not in_block:
                if block_re.match(line):
                    in_block = not line.rstrip().endswith("}")
                continue
            if line.startswith("}"):
                in_block = False
                continue
            stripped = line.strip()
            if not stripped or stripped.startswith("//"):
                continue
            token = html.escape(stripped, quote=False)
            require(
                token in api,
                f"api.html: member {stripped!r} from {mbti.parent.name} not shown",
            )

    # Root re-exports (both expanded functions and `pub using` types) appear as chips.
    root = read(ROOT / "src" / "pkg.generated.mbti")
    for item in public_items(ROOT / "src" / "pkg.generated.mbti"):
        require(f">{item}<" in api or f">{item} " in api, f"api.html: root facade missing {item}")
    for line in root.splitlines():
        match = re.match(r"^pub using @\w+\s*\{(.*)\}\s*$", line)
        if match:
            for token in match.group(1).split(","):
                name = re.split(r"\s+", token.strip())[-1]
                require(f">{name}<" in api or f">{name} " in api, f"api.html: root re-export missing {name}")

    require("public entries" in api, "api.html: missing public entry count")
    if "<!-- api-" in api:
        fail("api.html: unexpanded generator placeholder")


def check_readme() -> None:
    readme = read(ROOT / "README.md")
    for url in (
        "https://moonbitstack.github.io/moonir/",
        "https://moonbitstack.github.io/moonir/guide.html",
        "https://moonbitstack.github.io/moonir/api.html",
        "https://moonbitstack.github.io/moonir/workbench.html",
        "https://mooncakes.io/docs/moonbitstack/moonir",
    ):
        require(url in readme, f"README.md: missing link {url}")
    require("docs/assets/logo.svg" in readme, "README.md: missing logo")
    require("```mbt" in readme or "```moonbit" in readme, "README.md: missing compile-checked MoonBit block")
    check_english(ROOT / "README.md")

    skill = ROOT / "docs" / "skills" / "moonir" / "SKILL.md"
    require(skill.exists(), "docs/skills/moonir/SKILL.md: missing")
    if skill.exists():
        text = read(skill)
        require("name: moonir" in text and "description:" in text, "SKILL.md: missing frontmatter fields")
        require("```mbt" in text, "SKILL.md: missing MoonBit snippet")
        check_english(skill)


def check_repo_wiring() -> None:
    gitignore = read(ROOT / ".gitignore")
    require("docs/engine/" in gitignore, ".gitignore: missing docs/engine/")
    moonignore = read(ROOT / ".moonignore")
    require("src/examples/" in moonignore, ".moonignore: missing src/examples/")

    for script in ("gen_api.py", "check_snippets.py", "check_site.py"):
        require((ROOT / "scripts" / script).exists(), f"scripts/{script}: missing")

    workflow = ROOT / ".github" / "workflows" / "docs.yml"
    require(workflow.exists(), ".github/workflows/docs.yml: missing")
    if workflow.exists():
        text = read(workflow)
        for token in (
            "name: Docs",
            "ubuntu-26.04",
            "actions/configure-pages@v6",
            "actions/upload-pages-artifact@v5",
            "actions/deploy-pages@v5",
            "enablement: true",
            "src/examples/browser",
            "docs/engine/moonir.js",
            "scripts/gen_api.py",
            "scripts/check_snippets.py",
            "scripts/check_site.py",
            "--exit-code",
        ):
            require(token in text, f"docs.yml: missing {token}")
        require("gh-pages" not in text, "docs.yml: must not push to gh-pages")
        require(".nojekyll" not in text, "docs.yml: must not create .nojekyll")
        require("ubuntu-latest" not in text, "docs.yml: must pin ubuntu-26.04")

    ci = ROOT / ".github" / "workflows" / "ci.yml"
    if ci.exists():
        text = read(ci)
        for token in ("scripts/check_site.py", "scripts/gen_api.py", "native, wasm, wasm-gc, js"):
            require(token in text, f"ci.yml: missing {token}")

    for path in list(ROOT.glob("scripts/*.py")) + list(ROOT.glob("scripts/*.html")) + list(
        (ROOT / ".github" / "workflows").glob("*.yml")
    ):
        check_english(path)

    if (ROOT / ".git").exists():
        tracked = subprocess.run(
            ["git", "ls-files", "docs/engine"],
            cwd=ROOT,
            capture_output=True,
            text=True,
        )
        require(
            tracked.stdout.strip() == "",
            "docs/engine: compiled engine files are tracked",
        )


def main() -> int:
    check_assets()
    check_css()
    check_pages()
    check_api()
    check_readme()
    check_repo_wiring()
    if FAILURES:
        for message in FAILURES:
            print("FAIL: " + message)
        print(f"{len(FAILURES)} site check(s) failed")
        return 1
    print("site checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
