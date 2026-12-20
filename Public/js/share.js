// Share buttons (data-share-url): the system share sheet where there is one (phones), else copy the link.
(function () {
  document.addEventListener("click", function (event) {
    var button = event.target.closest && event.target.closest("[data-share-url]");
    if (!button) return;
    var url = button.getAttribute("data-share-url");
    var title = button.getAttribute("data-share-title") || document.title;
    if (navigator.share) {
      navigator.share({ title: title, url: url }).catch(function () {});
      return;
    }
    if (!navigator.clipboard) return;
    navigator.clipboard.writeText(url).then(function () {
      var label = button.textContent;
      button.textContent = button.getAttribute("data-copied") || "✓";
      setTimeout(function () { button.textContent = label; }, 2000);
    });
  });
  // The link field selects itself, so it can be copied by hand too.
  document.addEventListener("focusin", function (event) {
    if (event.target.classList && event.target.classList.contains("share-link")) event.target.select();
  });
})();
