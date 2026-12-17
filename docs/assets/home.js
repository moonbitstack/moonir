/* Live proof pull on the home page: calls the compiled moonir engine
   (docs/engine/moonir.js) and prints a real pass/eval/emit summary. */
(function () {
  "use strict";

  var listing = document.getElementById("hero-listing");
  var led = document.getElementById("hero-led");
  var argsOut = document.getElementById("hero-args");
  var tabs = document.querySelectorAll("#hero-presets [data-preset]");
  var o3 = document.getElementById("hero-o3");
  var o3State = o3 ? o3.parentNode.querySelector(".state") : null;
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

  function showMessage(text) {
    if (listing) listing.textContent = text;
  }

  function render(result) {
    var preset = activePreset();
    if (!result.ok) {
      setLed("err", "Deck refused");
      showMessage(result.error || "The deck could not be parsed.");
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
    showMessage(lines.join("\n"));
    if (evalOk && result.llvm_valid && result.regalloc.verified) {
      setLed("ok", "Proof pull clean");
    } else {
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
      showMessage("The engine raised: " + (err && err.message ? err.message : String(err)));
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

  function boot() {
    if (!listing || !window.fetch) return;
    var url = new URL("../engine/moonir.js", import.meta.url).href;
    import(url).then(
      function (mod) {
        engine = mod;
        try {
          presets = JSON.parse(mod.moonir_presets());
        } catch (err) {
          setLed("err", "Bad preset table");
          showMessage("moonir_presets returned unreadable JSON.");
          return;
        }
        paintTabs();
        wire();
        run();
      },
      function () {
        setLed("err", "Engine missing");
        showMessage(
          "docs/engine/moonir.js is not built locally.\n" +
          "Run:\n" +
          "  moon build --target js --release src/examples/browser\n" +
          "  mkdir -p docs/engine\n" +
          "  cp _build/js/release/build/examples/browser/browser.js docs/engine/moonir.js\n" +
          "The Docs workflow does this automatically."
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
