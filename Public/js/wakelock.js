// "Keep screen on" on recipe pages (Screen Wake Lock API). The switch stays hidden where the API is missing.
(function () {
  var toggle = document.getElementById("wake-lock");
  if (!toggle || !("wakeLock" in navigator) || !window.isSecureContext) return;
  var box = toggle.querySelector("input");
  var key = "cookswifty.wakeLock";
  var lock = null;

  // A refused request unchecks the switch; when the user just turned it on, the choice is not kept either.
  function request(fromUser) {
    navigator.wakeLock.request("screen").then(function (sentinel) {
      lock = sentinel;
    }).catch(function () {
      box.checked = false;
      if (fromUser) localStorage.removeItem(key);
    });
  }

  function release() {
    if (lock) { lock.release(); lock = null; }
  }

  toggle.hidden = false;
  box.checked = localStorage.getItem(key) === "on";
  if (box.checked) request(false);

  box.addEventListener("change", function () {
    if (box.checked) { localStorage.setItem(key, "on"); request(true); }
    else { localStorage.removeItem(key); release(); }
  });

  document.addEventListener("visibilitychange", function () {
    if (document.visibilityState === "visible" && box.checked) request(false);
  });
})();
