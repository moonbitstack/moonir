/* Shared behaviour for the moonir listing deck: paper-edge scrollbar state,
   selection and drag guards, ink syntax colouring for captured listings,
   sheet-index and chapter-rail scroll spy, and copy buttons. */
(function () {
  "use strict";

  var root = document.documentElement;

  /* Page scrollbar hides its thumb while the sheet is at the very top. */
  var markTop = function () {
    root.classList.toggle("at-top", window.scrollY <= 0);
  };
  window.addEventListener("scroll", markTop, { passive: true });
  window.addEventListener("resize", markTop, { passive: true });
  markTop();

  /* Non-interactive regions cannot be dragged as ghost images. */
  window.addEventListener(
    "dragstart",
    function (event) {
      var target = event.target;
      if (target && target.closest && target.closest("img, svg, canvas, a")) {
        event.preventDefault();
      }
    },
    true
  );

  /* Ctrl/Cmd+A selects a single listing when the caret sits in one, and does
     nothing anywhere else on the sheet. Inputs keep native select-all. */
  window.addEventListener("keydown", function (event) {
    var key = (event.key || "").toLowerCase();
    if (key !== "a" || !(event.ctrlKey || event.metaKey) || event.altKey) {
      return;
    }
    var target = event.target;
    var tag = target && target.tagName ? target.tagName.toLowerCase() : "";
    if (tag === "input" || tag === "textarea" || (target && target.isContentEditable)) {
      return;
    }
    event.preventDefault();
    var selection = window.getSelection ? window.getSelection() : null;
    if (!selection) return;
    var anchor = selection.anchorNode;
    var element = anchor && anchor.nodeType === 1 ? anchor : anchor && anchor.parentElement;
    var listing = element && element.closest ? element.closest("pre") : null;
    if (!listing) return;
    var range = document.createRange();
    range.selectNodeContents(listing);
    selection.removeAllRanges();
    selection.addRange(range);
  });

  /* Copy buttons live on listing frames; the source text is the sibling pre. */
  var copyButtons = document.querySelectorAll("[data-copy]");
  for (var i = 0; i < copyButtons.length; i++) {
    copyButtons[i].addEventListener("click", function (event) {
      var button = event.currentTarget;
      var frame = button.closest(".code-frame, .out-frame, .feed-block");
      var pre = frame ? frame.querySelector("pre") : null;
      if (!pre || !navigator.clipboard) return;
      navigator.clipboard.writeText(pre.innerText).then(
        function () {
          var old = button.textContent;
          button.textContent = "COPIED";
          button.classList.add("is-done");
          window.setTimeout(function () {
            button.textContent = old;
            button.classList.remove("is-done");
          }, 1400);
        },
        function () {
          button.textContent = "COPY FAILED";
          window.setTimeout(function () {
            button.textContent = "COPY";
          }, 1400);
        }
      );
    });
  }

  /* ---- ink syntax colouring for captured listings -------------------- */

  var OPS = {
    add: 1, sub: 1, mul: 1, div: 1, and: 1, or: 1, xor: 1, shl: 1, shr: 1,
    lshr: 1, ashr: 1, select: 1, alloca: 1, load: 1, store: 1, call: 1,
    tailcall: 1, ret: 1, br: 1, cbr: 1, blockparam: 1, phi: 1, icmp: 1,
    sgt: 1, slt: 1, eq: 1, ne: 1, define: 1, declare: 1, global: 1,
    constant: 1, getelementptr: 1, label: 1, nop: 1, zext: 1, trunc: 1,
    sext: 1, "const.i32": 1, "const.i64": 1, "const.f64": 1, "cmp.lt": 1,
    "cmp.eq": 1, "cmp.le": 1, "cmp.gt": 1, "cmp.ne": 1, "global.addr": 1
  };

  function tokenClass(piece, kind) {
    if (kind === "value") return "ink-val";
    if (kind === "num") return "ink-num";
    if (kind === "word") {
      if (OPS[piece]) return "ink-op";
      if (/^(i1|i8|i16|i32|i64|f32|f64|ptr|v128|void)$/.test(piece)) return "ink-ty";
      return "";
    }
    return "";
  }

  function paintLine(parent, line) {
    var trimmed = line.replace(/^\s+/, "");
    if (trimmed.indexOf(";") === 0 || trimmed.indexOf("//") === 0 || trimmed.indexOf("#") === 0) {
      var comment = document.createElement("span");
      comment.className = "ink-com";
      comment.textContent = line;
      parent.appendChild(comment);
      return;
    }
    var pattern = /(%[A-Za-z0-9_.$]+)|(@[A-Za-z0-9_.$]+)|(0x[0-9a-fA-F]+|\b\d+\b)|([A-Za-z_][A-Za-z0-9_.]*)|(\s+)|(.)/g;
    var match;
    while ((match = pattern.exec(line)) !== null) {
      var piece = match[0];
      var cls = "";
      if (match[1] || match[2]) cls = tokenClass(piece, "value");
      else if (match[3]) cls = tokenClass(piece, "num");
      else if (match[4]) cls = tokenClass(piece, "word");
      if (cls) {
        var span = document.createElement("span");
        span.className = cls;
        span.textContent = piece;
        parent.appendChild(span);
      } else {
        parent.appendChild(document.createTextNode(piece));
      }
    }
  }

  function fillBlock(pre, text) {
    while (pre.firstChild) pre.removeChild(pre.firstChild);
    var lines = String(text).split("\n");
    for (var l = 0; l < lines.length; l++) {
      if (l > 0) pre.appendChild(document.createTextNode("\n"));
      if (lines[l].length) paintLine(pre, lines[l]);
    }
  }

  window.moonirInk = { fillBlock: fillBlock };

  function paintMarkedBlocks() {
    var blocks = document.querySelectorAll("pre[data-ink]");
    for (var b = 0; b < blocks.length; b++) {
      if (blocks[b].getAttribute("data-ink") === "ready") continue;
      var source = blocks[b].textContent.replace(/\n+$/, "");
      fillBlock(blocks[b], source);
      blocks[b].setAttribute("data-ink", "ready");
    }
  }

  /* ---- scroll spy for sheet index and guide rail --------------------- */

  function trackSections(linkSelector, kind) {
    var links = Array.prototype.slice.call(document.querySelectorAll(linkSelector));
    if (!links.length) return;
    var pairs = [];
    for (var idx = 0; idx < links.length; idx++) {
      var href = links[idx].getAttribute("href") || "";
      if (href.charAt(0) !== "#") continue;
      var target = document.getElementById(href.slice(1));
      if (target) pairs.push({ link: links[idx], target: target });
    }
    if (!pairs.length) return;
    var ticking = false;
    function update() {
      ticking = false;
      var threshold = window.innerHeight * (kind === "rail" ? 0.32 : 0.28);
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
    function onScroll() {
      if (ticking) return;
      ticking = true;
      window.requestAnimationFrame(update);
    }
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", onScroll, { passive: true });
    update();
  }

  function initExtras() {
    paintMarkedBlocks();
    trackSections(".sheet-index a", "index");
    trackSections(".rail-list a", "rail");
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", initExtras);
  } else {
    initExtras();
  }
})();
