/* Workbench: talks only to the compiled moonir JavaScript engine. All IR,
   CFG, LLVM, Wasm, evaluation and register-allocation values are rendered
   from the JSON returned by moonir_run / moonir_presets. */
(function () {
  "use strict";

  var engine = null;
  var presets = [];
  var activeId = "";
  var timer = 0;
  var runSeq = 0;

  var el = function (id) {
    return document.getElementById(id);
  };

  var sourceBox = el("deck-source");
  var argInput = el("arg-input");
  var runButton = el("run-btn");
  var presetTabs = el("preset-tabs");
  var led = el("wb-led");
  var switchesOut = el("wb-switches");
  var errorBox = el("deck-error");
  var flagInputs = document.querySelectorAll("[data-flag]");

  var KEYWORDS = {
    add: 1, sub: 1, mul: 1, div: 1, and: 1, or: 1, xor: 1, shl: 1, shr: 1,
    select: 1, alloca: 1, load: 1, store: 1, call: 1, tailcall: 1, param: 1,
    blockparam: 1, const: 1, "const.i32": 1, "const.i64": 1, "cmp.lt": 1,
    "cmp.eq": 1, "cmp.le": 1, "cmp.gt": 1, "cmp.ne": 1, ret: 1, br: 1, cbr: 1
  };
  var TYPES = { i32: 1, i64: 1, f32: 1, f64: 1, ptr: 1, v128: 1, void: 1 };

  function presetArgs(id) {
    if (id === "mem2reg") return "21";
    return "3, 4";
  }

  function selectedFlags() {
    var flags = [];
    for (var i = 0; i < flagInputs.length; i++) {
      if (flagInputs[i].checked) flags.push(flagInputs[i].getAttribute("data-flag"));
    }
    return flags.join(",");
  }

  function syncSwitches() {
    for (var i = 0; i < flagInputs.length; i++) {
      var input = flagInputs[i];
      var wrap = input.closest(".switch");
      var state = wrap ? wrap.querySelector(".state") : null;
      if (state) {
        state.textContent = input.checked ? "ON" : "OFF";
      }
    }
    var flags = selectedFlags();
    switchesOut.textContent = "passes: " + (flags ? flags.replace(/,/g, " ") : "none");
  }

  function setLed(state, text) {
    led.dataset.state = state;
    led.textContent = text;
  }

  function setBadge(id, text) {
    var node = el(id);
    if (node) node.textContent = text;
  }

  function clearError() {
    errorBox.classList.remove("is-visible");
    errorBox.textContent = "";
  }

  function showError(text) {
    errorBox.textContent = text;
    errorBox.classList.add("is-visible");
  }

  function appendTokens(parent, text) {
    var pattern = /(%[A-Za-z0-9_]+)|(0x[0-9a-fA-F]+|\b\d+\b)|([A-Za-z_][A-Za-z0-9_.]*)|(\s+)|([^A-Za-z0-9_\s%]+)/g;
    var match;
    while ((match = pattern.exec(text)) !== null) {
      var piece = match[0];
      if (match[1]) {
        var valueSpan = document.createElement("span");
        valueSpan.className = "lv";
        valueSpan.textContent = piece;
        parent.appendChild(valueSpan);
      } else if (match[2]) {
        var numSpan = document.createElement("span");
        numSpan.className = "lnum";
        numSpan.textContent = piece;
        parent.appendChild(numSpan);
      } else if (match[3] && KEYWORDS[piece]) {
        var opSpan = document.createElement("span");
        opSpan.className = "lop";
        opSpan.textContent = piece;
        parent.appendChild(opSpan);
      } else if (match[3] && TYPES[piece]) {
        var tySpan = document.createElement("span");
        tySpan.className = "lty";
        tySpan.textContent = piece;
        parent.appendChild(tySpan);
      } else {
        parent.appendChild(document.createTextNode(piece));
      }
    }
  }

  function renderCfg(containerId, cfg) {
    var container = el(containerId);
    container.textContent = "";
    if (!cfg) {
      container.appendChild(document.createTextNode("No listing."));
      return;
    }
    for (var b = 0; b < cfg.blocks.length; b++) {
      var block = cfg.blocks[b];
      var wrap = document.createElement("div");
      wrap.className = "bb";
      var head = document.createElement("div");
      head.className = "bb-head";
      var left = document.createElement("span");
      left.textContent = "bb" + block.id + "  " + block.name;
      var right = document.createElement("span");
      right.className = "bb-idom";
      right.textContent = "idom bb" + block.idom;
      head.appendChild(left);
      head.appendChild(right);
      wrap.appendChild(head);
      for (var l = 0; l < block.lines.length; l++) {
        var line = document.createElement("div");
        var text = block.lines[l];
        var trimmed = text.trim();
        line.className = "bb-line" + (/^(ret|br|cbr|tailcall)\b/.test(trimmed) ? " is-term" : "");
        appendTokens(line, text);
        wrap.appendChild(line);
      }
      container.appendChild(wrap);
    }
  }

  function hexDump(hex) {
    var bytes = [];
    for (var i = 0; i + 1 < hex.length; i += 2) {
      bytes.push(hex.slice(i, i + 2));
    }
    var lines = [];
    for (var offset = 0; offset < bytes.length; offset += 16) {
      var chunk = bytes.slice(offset, offset + 16);
      var left = [];
      var right = [];
      for (var j = 0; j < chunk.length; j++) {
        if (j < 8) left.push(chunk[j]);
        else right.push(chunk[j]);
      }
      var row = ("0000" + offset.toString(16)).slice(-4) + "  " + left.join(" ").padEnd(23, " ") + "  " + right.join(" ");
      lines.push(row.replace(/\s+$/, ""));
    }
    return lines.join("\n");
  }

  function meterCell(parent, value, label, tone) {
    var cell = document.createElement("div");
    cell.className = "meter-cell" + (tone ? " is-" + tone : "");
    var strong = document.createElement("b");
    strong.textContent = String(value);
    var span = document.createElement("span");
    span.textContent = label;
    cell.appendChild(strong);
    cell.appendChild(span);
    parent.appendChild(cell);
  }

  function renderResult(result) {
    if (!result.ok) {
      showError("Deck refused: " + (result.error || "unknown error"));
      setLed("err", "Deck refused");
      setBadge("before-badge", "refused");
      setBadge("after-badge", "refused");
      setBadge("llvm-badge", "refused");
      setBadge("wasm-badge", "refused");
      setBadge("regalloc-badge", "refused");
      setBadge("eval-badge", "refused");
      el("cfg-before").textContent = "The input deck did not build: " + (result.error || "");
      el("cfg-after").textContent = "Fix the deck and it will re-run.";
      el("before-insts").textContent = "insts —";
      el("after-insts").textContent = "insts —";
      el("before-blocks").textContent = "blocks —";
      el("after-blocks").textContent = "blocks —";
      el("llvm-out").textContent = "";
      el("wasm-hex").textContent = "";
      el("wasm-summary").textContent = "";
      el("regalloc-body").textContent = "";
      el("asm-out").textContent = "";
      el("eval-meter").textContent = "";
      el("eval-body").textContent = "";
      return;
    }
    clearError();

    renderCfg("cfg-before", result.before);
    renderCfg("cfg-after", result.after);
    setBadge("before-badge", "verified");
    setBadge("after-badge", "verified");
    el("before-insts").textContent = "insts " + result.before.insts;
    el("after-insts").textContent = "insts " + result.after.insts;
    el("before-blocks").textContent = "blocks " + result.before.blocks.length;
    el("after-blocks").textContent = "blocks " + result.after.blocks.length;

    el("llvm-out").textContent = result.llvm;
    setBadge("llvm-badge", result.llvm_valid ? "validated" : "invalid");

    var wasmHex = el("wasm-hex");
    if (result.wasm_ok) {
      wasmHex.textContent = hexDump(result.wasm.hex);
      setBadge("wasm-badge", result.wasm.roundtrip_ok ? "round-trip ok" : "round-trip failed");
      el("wasm-summary").textContent =
        result.wasm.bytes + " bytes · decoded and evaluated again: " +
        (result.wasm.roundtrip_ok ? result.wasm.roundtrip_value : "failed") +
        " · same as before = " + result.wasm.roundtrip_ok;
    } else {
      wasmHex.textContent = "—";
      setBadge("wasm-badge", "refused");
      el("wasm-summary").textContent =
        "emit_wasm refused this deck: " + (result.wasm.error || "unsupported shape") +
        ". Single-block and if/else functions emit; loops with block arguments are rejected by the writer.";
    }

    var regBody = el("regalloc-body");
    regBody.textContent = "";
    var regMeter = document.createElement("div");
    regMeter.className = "meter";
    meterCell(regMeter, result.regalloc.regs, "registers");
    meterCell(regMeter, result.regalloc.assigned.length, "assigned");
    meterCell(regMeter, result.regalloc.spilled.length, "spilled", result.regalloc.spilled.length ? "accent" : "");
    meterCell(regMeter, result.regalloc.verified ? "yes" : "no", "checker", result.regalloc.verified ? "ok" : "accent");
    regBody.appendChild(regMeter);
    var assignLabel = document.createElement("div");
    assignLabel.className = "subhead";
    assignLabel.textContent = "Assigned physical registers";
    regBody.appendChild(assignLabel);
    var chips = document.createElement("div");
    chips.className = "reg-assign";
    for (var a = 0; a < result.regalloc.assigned.length; a++) {
      var pair = result.regalloc.assigned[a];
      var chip = document.createElement("span");
      chip.className = "reg-chip";
      chip.textContent = "v" + pair[0] + " → r" + pair[1];
      chips.appendChild(chip);
    }
    for (var s = 0; s < result.regalloc.spilled.length; s++) {
      var spill = document.createElement("span");
      spill.className = "reg-chip is-spill";
      spill.textContent = "v" + result.regalloc.spilled[s] + " spill";
      chips.appendChild(spill);
    }
    regBody.appendChild(chips);
    setBadge("regalloc-badge", result.regalloc.verified ? "checker ok" : "checker failed");
    el("asm-out").textContent = result.regalloc.asm;

    var evalMeter = el("eval-meter");
    evalMeter.textContent = "";
    meterCell(evalMeter, result.eval.before === null ? "trap" : result.eval.before, "before · [" + result.args.join(", ") + "]");
    meterCell(evalMeter, result.eval.after === null ? "trap" : result.eval.after, "after", "accent");
    meterCell(evalMeter, result.eval.same ? "same" : "diff", "equivalence", result.eval.same ? "ok" : "accent");
    meterCell(evalMeter, result.switches.length + "/7", "passes on");
    el("eval-body").textContent =
      "Applied passes: " + (result.switches.length ? result.switches.join(", ") : "none") +
      " · function " + result.function + "(" + result.args.length + " args)" +
      (result.eval.error ? " · interpreter message: " + result.eval.error : "");
    setBadge("eval-badge", result.eval.ok && result.eval.same ? "equal" : "check");

    if (result.eval.ok && result.eval.same && result.llvm_valid && result.regalloc.verified) {
      setLed("ok", "Run complete · " + result.switches.length + " passes");
    } else {
      setLed("err", "Check listing");
    }
  }

  function run() {
    if (!engine) return;
    var source = sourceBox.value;
    var flags = selectedFlags();
    var args = argInput.value;
    runSeq += 1;
    var seq = runSeq;
    try {
      var result = JSON.parse(engine.moonir_run(source, flags, args));
      if (seq !== runSeq) return;
      renderResult(result);
    } catch (err) {
      if (seq !== runSeq) return;
      showError("Engine error: " + (err && err.message ? err.message : String(err)));
      setLed("err", "Engine error");
    }
  }

  function schedule(ms) {
    window.clearTimeout(timer);
    timer = window.setTimeout(run, ms);
  }

  function selectPreset(id, fill) {
    activeId = id;
    var found = null;
    for (var i = 0; i < presets.length; i++) {
      if (presets[i].id === id) found = presets[i];
    }
    if (!found) return;
    if (fill) {
      sourceBox.value = found.source;
      argInput.value = presetArgs(id);
    }
    var tabs = presetTabs.querySelectorAll("[data-preset]");
    for (var j = 0; j < tabs.length; j++) {
      tabs[j].setAttribute("aria-pressed", tabs[j].getAttribute("data-preset") === id ? "true" : "false");
    }
    run();
  }

  function buildTabs() {
    presetTabs.textContent = "";
    for (var i = 0; i < presets.length; i++) {
      (function (preset) {
        var button = document.createElement("button");
        button.type = "button";
        button.className = "preset-tab";
        button.setAttribute("data-preset", preset.id);
        button.setAttribute("aria-pressed", "false");
        button.textContent = preset.id;
        button.title = preset.title;
        button.addEventListener("click", function () {
          selectPreset(preset.id, true);
        });
        presetTabs.appendChild(button);
      })(presets[i]);
    }
  }

  function wireControls() {
    sourceBox.addEventListener("input", function () {
      schedule(170);
    });
    argInput.addEventListener("input", function () {
      schedule(240);
    });
    for (var i = 0; i < flagInputs.length; i++) {
      flagInputs[i].addEventListener("change", function () {
        syncSwitches();
        run();
      });
    }
    if (runButton) {
      runButton.addEventListener("click", function () {
        run();
      });
    }
    syncSwitches();
  }

  function boot() {
    var url = new URL("../engine/moonir.js", import.meta.url).href;
    import(url).then(
      function (mod) {
        engine = mod;
        try {
          presets = JSON.parse(mod.moonir_presets());
        } catch (err) {
          showError("moonir_presets returned unreadable JSON.");
          setLed("err", "Bad preset table");
          return;
        }
        buildTabs();
        wireControls();
        if (presets.length) {
          selectPreset(presets[0].id, true);
        }
        setLed("ok", "Engine loaded · JS build");
      },
      function () {
        setLed("err", "Engine missing");
        showError(
          "docs/engine/moonir.js is not built locally. Run:\n" +
          "  moon build --target js --release src/examples/browser\n" +
          "  mkdir -p docs/engine\n" +
          "  cp _build/js/release/build/examples/browser/browser.js docs/engine/moonir.js\n" +
          "The Docs workflow builds this file before deploying the site."
        );
        presetTabs.textContent = "Engine not built";
        if (runButton) runButton.disabled = true;
      }
    );
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot);
  } else {
    boot();
  }
})();
