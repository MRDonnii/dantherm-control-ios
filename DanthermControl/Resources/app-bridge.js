(() => {
  if (window.__danthermApp) return;
  window.__danthermApp = Object.freeze({
    platform: "ios",
    native: true,
    openSettings() {
      try { window.webkit.messageHandlers.danthermApp.postMessage({ type: "openSettings" }); } catch (_) {}
    },
  });

  function reportTheme() {
    try {
      const root = document.documentElement;
      const attr = (root.getAttribute("data-theme") || "").toLowerCase();
      let theme = attr === "light" || attr === "dark" ? attr : "";
      if (!theme) {
        theme = window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches ? "light" : "dark";
      }
      window.webkit.messageHandlers.danthermApp.postMessage({ type: "theme", value: theme });
    } catch (_) {}
  }

  function reportPageReady() {
    try {
      window.webkit.messageHandlers.danthermApp.postMessage({ type: "pageReady" });
    } catch (_) {}
  }

  const mo = new MutationObserver(() => reportTheme());
  mo.observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme", "class"] });
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", () => { reportTheme(); reportPageReady(); }, { once: true });
  } else {
    reportTheme();
    reportPageReady();
  }
  window.addEventListener("pageshow", () => { reportTheme(); reportPageReady(); });
  window.addEventListener("hashchange", reportPageReady);
})();
