// Loading bar for slow page changes: htmx requests show it through hx-indicator; ordinary links and forms (full page
// loads) show it here. The CSS fades it in only after a short delay, so fast requests never flash it.
(function () {
  var bar = document.getElementById("page-loader");
  if (!bar) return;
  function show() { bar.classList.add("loading"); }
  function hide() { bar.classList.remove("loading"); }

  document.addEventListener("click", function (event) {
    if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    var link = event.target.closest && event.target.closest("a[href]");
    if (!link || link.target === "_blank" || link.hasAttribute("download") || link.hasAttribute("data-lightbox")) return;
    if (link.origin !== location.origin || link.getAttribute("href").charAt(0) === "#") return;
    if (link.hasAttribute("hx-get") || link.hasAttribute("hx-post")) return;
    show();
  });

  document.addEventListener("submit", function (event) {
    var form = event.target;
    if (event.defaultPrevented || form.hasAttribute("hx-post") || form.hasAttribute("hx-get")) return;
    show();
  });

  // Images: the shimmer behind a picture stops once it has loaded (also for pictures swapped in by htmx later).
  function loaded(img) {
    var box = img.closest(".card-media, .recipe-hero");
    if (box) box.classList.add("loaded");
  }
  document.addEventListener("load", function (event) {
    if (event.target.tagName === "IMG") loaded(event.target);
  }, true);
  document.querySelectorAll(".card-image, .recipe-image").forEach(function (img) {
    if (img.complete && img.naturalWidth > 0) loaded(img);
  });

  // "?saved=1" only shows the confirmation once; reloading the page must not show it again.
  if (/[?&]saved=1/.test(location.search) && window.history.replaceState) {
    var params = new URLSearchParams(location.search);
    params.delete("saved");
    var query = params.toString();
    history.replaceState(history.state, "", location.pathname + (query ? "?" + query : "") + location.hash);
  }

  // Back/forward cache: a restored page must not keep the bar.
  window.addEventListener("pageshow", hide);
})();
