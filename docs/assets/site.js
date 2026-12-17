/* Shared behaviour for the moonir listing deck: paper-edge scrollbar state,
   selection and drag guards, and the copy buttons on listing frames. */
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
  var buttons = document.querySelectorAll("[data-copy]");
  for (var i = 0; i < buttons.length; i++) {
    buttons[i].addEventListener("click", function (event) {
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
})();
