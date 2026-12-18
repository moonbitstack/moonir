/* API card catalog: client-side filter and package-register scroll spy. */
(function () {
  "use strict";

  var input = document.getElementById("api-filter");
  var shown = document.getElementById("api-shown");
  var empty = document.getElementById("api-empty");

  var entries = Array.prototype.slice.call(document.querySelectorAll(".api-entry"));
  var chips = Array.prototype.slice.call(document.querySelectorAll(".api-reexport"));
  var bands = Array.prototype.slice.call(document.querySelectorAll(".api-band"));

  function textOf(node) {
    return (node.textContent || "").toLowerCase();
  }

  function apply() {
    var query = input ? input.value.trim().toLowerCase() : "";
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

  if (input) {
    input.addEventListener("input", apply);
    apply();
  }

  /* Package register tracks the band in view. */
  var bandLinks = Array.prototype.slice.call(document.querySelectorAll(".api-band-title"));
  var pairs = [];
  for (var n = 0; n < bandLinks.length; n++) {
    var href = bandLinks[n].getAttribute("href") || "";
    if (href.charAt(0) !== "#") continue;
    var target = document.getElementById(href.slice(1));
    if (target) pairs.push({ link: bandLinks[n], target: target });
  }
  if (pairs.length) {
    var ticking = false;
    function updateSpy() {
      ticking = false;
      var threshold = window.innerHeight * 0.3;
      var current = 0;
      for (var p = 0; p < pairs.length; p++) {
        if (pairs[p].target.getBoundingClientRect().top <= threshold) {
          current = p;
        }
      }
      if (window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 4) {
        current = pairs.length - 1;
      }
      for (var q = 0; q < pairs.length; q++) {
        pairs[q].link.classList.toggle("is-current", q === current);
      }
    }
    window.addEventListener(
      "scroll",
      function () {
        if (ticking) return;
        ticking = true;
        window.requestAnimationFrame(updateSpy);
      },
      { passive: true }
    );
    window.addEventListener("resize", updateSpy, { passive: true });
    updateSpy();
  }
})();
