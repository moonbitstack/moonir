/* Home page behaviour: live proof pull from the compiled moonir engine,
   proofreader notes on the SSA listing, and the Wasm section highlighter. */
(function () {
  "use strict";

  var listing = document.getElementById("hero-listing");
  var led = document.getElementById("hero-led");
  var argsOut = document.getElementById("hero-args");
  var tabs = document.querySelectorAll("#hero-presets [data-preset]");
  var o3 = document.getElementById("hero-o3");
  var o3State = o3 ? o3.parentNode.querySelector(".state") : null;
  var stamp = document.getElementById("hero-stamp");
  var verdict = document.getElementById("hero-verdict");
  var presets = [];
  var activeId = "add_mul";
  var engine = null;

  function sampleArgs(id) {
    return id === "mem2reg" ? "21" : "3, 4";
  }

  function setLed(state, text) {
    if (!led) return;
    led.dataset.state = state;
    led.textContent = text;
  }

  function setStamp(text, tone) {
    if (!stamp) return;
    stamp.textContent = text;
    stamp.className = "stamp " + tone;
    stamp.classList.remove("is-pop");
    void stamp.offsetWidth;
    stamp.classList.add("is-pop");
  }

  function activePreset() {
    for (var i = 0; i < presets.length; i++) {
      if (presets[i].id === activeId) return presets[i];
    }
    return presets[0];
  }

  function paintTabs() {
    for (var i = 0; i < tabs.length; i++) {
      tabs[i].setAttribute("aria-pressed", tabs[i].getAttribute("data-preset") === activeId ? "true" : "false");
    }
    if (argsOut) argsOut.textContent = sampleArgs(activeId);
  }

  function showMessage(text, paint) {
    if (!listing) return;
    if (paint && window.moonirInk) {
      window.moonirInk.fillBlock(listing, text);
    } else {
      listing.textContent = text;
    }
    listing.classList.remove("is-printing");
    void listing.offsetWidth;
    listing.classList.add("is-printing");
  }

  function render(result) {
    var preset = activePreset();
    if (!result.ok) {
      setLed("err", "Deck refused");
      setStamp("REFUSED", "is-danger");
      if (verdict) verdict.textContent = result.error || "deck could not be parsed";
      showMessage(result.error || "The deck could not be parsed.", false);
      return;
    }
    var lines = [];
    lines.push("// " + preset.id + "  args [" + result.args.join(", ") + "]");
    lines.push("// switches: " + (result.switches.length ? result.switches.join(" ") : "(none)"));
    lines.push("// instructions: " + result.before.insts + " -> " + result.after.insts);
    for (var b = 0; b < result.after.blocks.length; b++) {
      var block = result.after.blocks[b];
      lines.push("bb" + block.id + " " + block.name + "  idom bb" + block.idom);
      for (var i = 0; i < block.lines.length; i++) {
        lines.push(block.lines[i]);
      }
    }
    var evalOk = result.eval.ok && result.eval.same;
    lines.push(
      "eval [" + result.args.join(",") + "]: " +
      (result.eval.before === null ? "trap" : result.eval.before) + " -> " +
      (result.eval.after === null ? "trap" : result.eval.after) +
      (evalOk ? "  [SAME]" : "  [MISMATCH]")
    );
    lines.push(
      "llvm: " + (result.llvm_valid ? "valid" : "invalid") +
      " (" + result.llvm.split("\n").length + " lines)"
    );
    if (result.wasm_ok) {
      lines.push(
        "wasm: " + result.wasm.bytes + " bytes, round-trip " +
        (result.wasm.roundtrip_ok ? "= " + result.wasm.roundtrip_value : "FAILED")
      );
    } else {
      lines.push("wasm: refused (" + (result.wasm.error || "unsupported shape") + ")");
    }
    lines.push(
      "regalloc: " + result.regalloc.assigned.length + " values, " +
      result.regalloc.spilled.length + " spilled, verified=" + result.regalloc.verified
    );
    showMessage(lines.join("\n"), true);
    if (verdict) {
      verdict.textContent =
        result.function + " · [" + result.args.join(", ") + "] · " +
        result.switches.length + "/7 passes";
    }
    var coreOk = evalOk && result.llvm_valid && result.regalloc.verified;
    if (coreOk && result.wasm_ok) {
      setStamp("VERIFIED", "is-ok");
      setLed("ok", "Proof pull clean");
    } else if (coreOk) {
      setStamp("IR MATCH", "is-warn");
      setLed("ok", "IR matches · Wasm refused");
    } else {
      setStamp("CHECK", "is-danger");
      setLed("err", "Check listing");
    }
  }

  function run() {
    var preset = activePreset();
    if (!engine || !preset) return;
    var flags = o3 && o3.checked ? "all" : "";
    try {
      render(JSON.parse(engine.moonir_run(preset.source, flags, sampleArgs(activeId))));
    } catch (err) {
      setLed("err", "Engine error");
      setStamp("ERROR", "is-danger");
      showMessage("The engine raised: " + (err && err.message ? err.message : String(err)), false);
    }
  }

  function wire() {
    for (var i = 0; i < tabs.length; i++) {
      tabs[i].addEventListener("click", function (event) {
        activeId = event.currentTarget.getAttribute("data-preset");
        paintTabs();
        run();
      });
    }
    if (o3) {
      o3.addEventListener("change", function () {
        if (o3State) o3State.textContent = o3.checked ? "ON" : "OFF";
        run();
      });
      if (o3State) o3State.textContent = o3.checked ? "ON" : "OFF";
    }
  }

  /* ---- proofreader notes on the anatomy specimen --------------------- */

  var NOTES = {
    slot: {
      title: "Value id",
      code: "%2",
      text: "Function::emit appends the instruction to the function arena and returns its slot. %2 is the SSA value this line defines; wording and formatting never enter the IR.",
      kind: "arena slot 2",
      ref: "one definition"
    },
    opcode: {
      title: "Opcode",
      code: "add",
      text: "The opcode is an Inst variant, here Inst::Add(a, b, I32). Passes match on these variants directly, and the verifier checks their operands before a pipeline runs.",
      kind: "Inst::Add",
      ref: "result Type::I32"
    },
    operand: {
      title: "Operand",
      code: "%a",
      text: "Parameters own the first arena slots in declaration order, so f.param(0) is %a. Every operand must name a value that dominates its use.",
      kind: "f.param(0)",
      ref: "block argument"
    },
    type: {
      title: "Result type",
      code: "i32",
      text: "Each instruction carries its result type. verify_function rejects mismatched operand types with Refused::TypeMismatch before optimisation or emission.",
      kind: "Type::I32",
      ref: "Refused::TypeMismatch guarded"
    },
    term: {
      title: "Terminator",
      code: "ret",
      text: "Every basic block ends in exactly one terminator. Ret(Some(%4)) closes the block, and the Wasm, LLVM and ISA backends each lower that shape in their own vocabulary.",
      kind: "Inst::Ret(Some(%4))",
      ref: "block boundary"
    }
  };

  function initAnatomy() {
    var paper = document.querySelector(".anatomy-paper");
    if (!paper) return;
    var tokens = paper.querySelectorAll(".tok[data-term]");
    var title = document.getElementById("anatomy-title");
    var text = document.getElementById("anatomy-text");
    var kind = document.getElementById("anatomy-kind");
    var ref = document.getElementById("anatomy-ref");

    function select(token) {
      var key = token.getAttribute("data-term");
      var note = NOTES[key];
      if (!note) return;
      for (var i = 0; i < tokens.length; i++) {
        var on = tokens[i] === token;
        tokens[i].classList.toggle("is-active", on);
        tokens[i].setAttribute("aria-pressed", on ? "true" : "false");
      }
      if (title) {
        while (title.firstChild) title.removeChild(title.firstChild);
        title.appendChild(document.createTextNode(note.title + " "));
        var code = document.createElement("code");
        code.textContent = note.code;
        title.appendChild(code);
      }
      if (text) text.textContent = note.text;
      if (kind) kind.textContent = note.kind;
      if (ref) ref.textContent = note.ref;
    }

    for (var t = 0; t < tokens.length; t++) {
      tokens[t].addEventListener("click", function (event) {
        select(event.currentTarget);
      });
      tokens[t].addEventListener("mouseenter", function (event) {
        select(event.currentTarget);
      });
    }
    if (tokens.length) select(tokens[0]);
  }

  /* ---- Wasm byte dump section highlighter --------------------------- */

  function initDumpLegend() {
    var dump = document.getElementById("wasm-dump");
    var legend = document.getElementById("dump-legend");
    if (!dump || !legend) return;
    var keys = legend.querySelectorAll(".dump-key[data-sec]");
    var help = document.getElementById("dump-help");
    var baseHelp = help ? help.textContent : "";
    var active = "";

    function clear() {
      active = "";
      dump.classList.remove("has-focus");
      for (var b = 0; b < keys.length; b++) keys[b].setAttribute("aria-pressed", "false");
      var bytes = dump.querySelectorAll(".bx");
      for (var i = 0; i < bytes.length; i++) bytes[i].classList.remove("is-lit");
      if (help) help.textContent = baseHelp;
    }

    function pick(sec, label) {
      active = sec;
      dump.classList.add("has-focus");
      var count = 0;
      var bytes = dump.querySelectorAll(".bx");
      for (var i = 0; i < bytes.length; i++) {
        var on = bytes[i].getAttribute("data-sec") === sec;
        bytes[i].classList.toggle("is-lit", on);
        if (on) count += 1;
      }
      for (var k = 0; k < keys.length; k++) {
        keys[k].setAttribute("aria-pressed", keys[k].getAttribute("data-sec") === sec ? "true" : "false");
      }
      if (help) help.textContent = "Isolating " + label + " section · " + count + " bytes highlighted. Click again to show the whole module.";
    }

    for (var i = 0; i < keys.length; i++) {
      keys[i].addEventListener("click", function (event) {
        var button = event.currentTarget;
        var sec = button.getAttribute("data-sec");
        var label = button.getAttribute("data-label") || sec;
        if (active === sec) {
          clear();
        } else {
          pick(sec, label);
        }
      });
    }
  }

  function boot() {
    initAnatomy();
    initDumpLegend();
    if (!listing || !window.fetch) return;
    var url = new URL("../engine/moonir.js", import.meta.url).href;
    import(url).then(
      function (mod) {
        engine = mod;
        try {
          presets = JSON.parse(mod.moonir_presets());
        } catch (err) {
          setLed("err", "Bad preset table");
          setStamp("FAULT", "is-danger");
          if (verdict) verdict.textContent = "moonir_presets returned unreadable JSON";
          showMessage("moonir_presets returned unreadable JSON.", false);
          return;
        }
        paintTabs();
        wire();
        run();
      },
      function () {
        setLed("err", "Engine missing");
        setStamp("NO ENGINE", "is-danger");
        if (verdict) verdict.textContent = "docs/engine/moonir.js not built";
        showMessage(
          "docs/engine/moonir.js is not built locally.\n" +
          "Run:\n" +
          "  moon build --target js --release src/examples/browser\n" +
          "  mkdir -p docs/engine\n" +
          "  cp _build/js/release/build/examples/browser/browser.js docs/engine/moonir.js\n" +
          "The Docs workflow does this automatically.",
          false
        );
        wire();
      }
    );
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot);
  } else {
    boot();
  }
})();
