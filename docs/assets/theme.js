/* Theme state for the moonir listing deck.
   Four states: system (default), light, dark, scheduled (07:00-19:00 in the
   chosen IANA zone). The choice lives in sessionStorage so each visit starts
   from the system setting again. */
(function () {
  "use strict";

  var KEY = "moonir-theme";
  var TZ_KEY = "moonir-tz";
  var root = document.documentElement;
  var media = window.matchMedia ? window.matchMedia("(prefers-color-scheme: dark)") : null;

  function stored(key, fallback) {
    try {
      var value = sessionStorage.getItem(key);
      return value || fallback;
    } catch (err) {
      return fallback;
    }
  }

  function store(key, value) {
    try {
      sessionStorage.setItem(key, value);
    } catch (err) {
      /* storage may be disabled; the choice then lasts for this page only */
    }
  }

  function browserZone() {
    try {
      return Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
    } catch (err) {
      return "UTC";
    }
  }

  function zone() {
    return stored(TZ_KEY, browserZone());
  }

  function hourIn(timezone) {
    try {
      var text = new Intl.DateTimeFormat("en-GB", {
        timeZone: timezone,
        hour: "2-digit",
        hourCycle: "h23",
      }).format(new Date());
      var hour = Number(text);
      return isNaN(hour) ? new Date().getHours() : hour;
    } catch (err) {
      return new Date().getHours();
    }
  }

  function resolve(mode) {
    if (mode === "light") return "light";
    if (mode === "dark") return "dark";
    if (mode === "scheduled") {
      var hour = hourIn(zone());
      return hour >= 7 && hour < 19 ? "light" : "dark";
    }
    return media && media.matches ? "dark" : "light";
  }

  function currentMode() {
    var mode = stored(KEY, "system");
    return ["system", "light", "dark", "scheduled"].indexOf(mode) >= 0 ? mode : "system";
  }

  function paint() {
    var mode = currentMode();
    root.dataset.theme = resolve(mode);
    root.dataset.themeMode = mode;
    var buttons = document.querySelectorAll("[data-theme-set]");
    for (var i = 0; i < buttons.length; i++) {
      var active = buttons[i].getAttribute("data-theme-set") === mode;
      buttons[i].setAttribute("aria-pressed", active ? "true" : "false");
    }
    var input = document.querySelector("[data-tz]");
    if (input && document.activeElement !== input) {
      input.value = zone();
    }
  }

  function setMode(mode) {
    store(KEY, mode);
    paint();
  }

  function setZone(value) {
    var trimmed = (value || "").trim();
    if (!trimmed) {
      try {
        sessionStorage.removeItem(TZ_KEY);
      } catch (err) {
        root.dataset.tz = browserZone();
      }
    } else {
      store(TZ_KEY, trimmed);
    }
    var input = document.querySelector("[data-tz]");
    if (input) {
      input.dataset.valid = validZone(trimmed) ? "true" : "false";
    }
    paint();
  }

  function validZone(name) {
    if (!name) return true;
    try {
      new Intl.DateTimeFormat("en-GB", { timeZone: name }).format(new Date());
      return true;
    } catch (err) {
      return false;
    }
  }

  paint();

  function wire() {
    var buttons = document.querySelectorAll("[data-theme-set]");
    for (var i = 0; i < buttons.length; i++) {
      buttons[i].addEventListener("click", function (event) {
        setMode(event.currentTarget.getAttribute("data-theme-set"));
      });
    }
    var input = document.querySelector("[data-tz]");
    if (input) {
      input.value = stored(TZ_KEY, "");
      input.placeholder = browserZone();
      input.addEventListener("change", function () {
        setZone(input.value);
        if (!validZone(input.value.trim())) {
          input.setAttribute("aria-invalid", "true");
        } else {
          input.removeAttribute("aria-invalid");
        }
      });
    }
    if (media) {
      if (media.addEventListener) {
        media.addEventListener("change", function () {
          if (currentMode() === "system") paint();
        });
      } else if (media.addListener) {
        media.addListener(function () {
          if (currentMode() === "system") paint();
        });
      }
    }
    /* A scheduled visit crosses the day boundary while the page stays open. */
    setInterval(function () {
      if (currentMode() === "scheduled") paint();
    }, 60000);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", wire);
  } else {
    wire();
  }

  window.moonirTheme = { setMode: setMode, repaint: paint, mode: currentMode };
})();
