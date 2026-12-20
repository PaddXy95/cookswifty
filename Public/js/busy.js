// Import forms (data-busy): show at once that the request is running. A form with data-upload sends the file itself
// and shows the upload in percent; afterwards the browser follows the server's answer (the import's progress page).
(function () {
  document.querySelectorAll("form[data-busy]").forEach(function (form) {
    var button = form.querySelector("button[type=submit]");
    var status = form.querySelector(".busy-status");
    if (!button) return;
    var label = button.textContent;

    function busy(text) {
      button.disabled = true;
      button.classList.add("busy");
      button.textContent = text;
      form.setAttribute("aria-busy", "true");
      if (status) status.hidden = false;
    }

    function reset() {
      button.disabled = false;
      button.classList.remove("busy");
      button.textContent = label;
      form.removeAttribute("aria-busy");
      if (status) status.hidden = true;
    }

    form.addEventListener("submit", function (event) {
      var uploading = form.getAttribute("data-upload");
      if (!uploading || !window.FormData || !window.XMLHttpRequest) {
        // Wait a tick so the browser has taken the form data before the button is disabled.
        setTimeout(function () { busy(form.getAttribute("data-busy")); }, 0);
        return;
      }
      event.preventDefault();
      var request = new XMLHttpRequest();
      request.open("POST", form.action);
      request.upload.addEventListener("progress", function (progress) {
        if (progress.lengthComputable) busy(uploading + " " + Math.round(progress.loaded / progress.total * 100) + " %");
      });
      request.upload.addEventListener("load", function () { busy(form.getAttribute("data-busy")); });
      request.addEventListener("load", function () {
        if (request.status >= 200 && request.status < 300 && request.responseURL && request.responseURL !== form.action) {
          window.location.assign(request.responseURL);
        } else {
          document.open();
          document.write(request.responseText);
          document.close();
        }
      });
      request.addEventListener("error", function () { reset(); form.submit(); });
      busy(uploading);
      request.send(new FormData(form));
    });

    // Back/forward cache: a restored page must not stay busy.
    window.addEventListener("pageshow", reset);
  });
})();
