/* API card catalog filter: narrows rendered entries client-side. */
(function () {
  "use strict";

  var input = document.getElementById("api-filter");
  var shown = document.getElementById("api-shown");
  var empty = document.getElementById("api-empty");
  if (!input) return;

  var entries = Array.prototype.slice.call(document.querySelectorAll(".api-entry"));
  var chips = Array.prototype.slice.call(document.querySelectorAll(".api-reexport"));
  var bands = Array.prototype.slice.call(document.querySelectorAll(".api-band"));

  function textOf(node) {
    return (node.textContent || "").toLowerCase();
  }

  function apply() {
    var query = input.value.trim().toLowerCase();
    var visible = 0;

    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i];
      var hit = !query || (entry.id + " " + textOf(entry)).indexOf(query) >= 0;
      entry.classList.toggle("is-hidden", !hit);
      if (hit) visible += 1;
    }
    for (var c = 0; c < chips.length; c++) {
      var chip = chips[c];
      var chipHit = !query || textOf(chip).indexOf(query) >= 0;
      chip.style.display = chipHit ? "" : "none";
      if (chipHit) visible += 1;
    }
    for (var b = 0; b < bands.length; b++) {
      var band = bands[b];
      var bandEntries = band.querySelectorAll(".api-entry");
      var bandChips = band.querySelectorAll(".api-reexport");
      var any = false;
      for (var e = 0; e < bandEntries.length; e++) {
        if (!bandEntries[e].classList.contains("is-hidden")) any = true;
      }
      for (var k = 0; k < bandChips.length; k++) {
        if (bandChips[k].style.display !== "none") any = true;
      }
      band.style.display = any ? "" : "none";
    }
    if (shown) shown.textContent = String(visible);
    if (empty) empty.classList.toggle("is-visible", visible === 0);
  }

  input.addEventListener("input", apply);
  apply();
})();
