// Import forms (data-busy): show at once that the request is running, since the answer comes only when it is done.
(function () {
  document.querySelectorAll("form[data-busy]").forEach(function (form) {
    var button = form.querySelector("button[type=submit]");
    var status = form.querySelector(".busy-status");
    if (!button) return;
    var label = button.textContent;
    form.addEventListener("submit", function () {
      // Wait a tick so the browser has taken the form data before the button is disabled.
      setTimeout(function () {
        button.disabled = true;
        button.classList.add("busy");
        button.textContent = form.getAttribute("data-busy");
        form.setAttribute("aria-busy", "true");
        if (status) status.hidden = false;
      }, 0);
    });
    // Back/forward cache: a restored page must not stay busy.
    window.addEventListener("pageshow", function () {
      button.disabled = false;
      button.classList.remove("busy");
      button.textContent = label;
      form.removeAttribute("aria-busy");
      if (status) status.hidden = true;
    });
  });
})();
