// "Keep screen on" on recipe pages (Screen Wake Lock API). The switch stays hidden where the API is missing.
(function () {
  var toggle = document.getElementById("wake-lock");
  if (!toggle || !("wakeLock" in navigator) || !window.isSecureContext) return;
  var box = toggle.querySelector("input");
  var key = "cookswifty.wakeLock";
  var lock = null;

  function request() {
    navigator.wakeLock.request("screen").then(function (sentinel) {
      lock = sentinel;
    }).catch(function () {
      box.checked = false;
    });
  }

  function release() {
    if (lock) { lock.release(); lock = null; }
  }

  toggle.hidden = false;
  box.checked = localStorage.getItem(key) === "on";
  if (box.checked) request();

  box.addEventListener("change", function () {
    if (box.checked) { localStorage.setItem(key, "on"); request(); }
    else { localStorage.removeItem(key); release(); }
  });

  document.addEventListener("visibilitychange", function () {
    if (document.visibilityState === "visible" && box.checked) request();
  });
})();
