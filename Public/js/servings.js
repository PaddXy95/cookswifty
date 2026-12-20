// Servings stepper on the recipe page: − and + change the servings and scale every marked ingredient amount.
(function () {
  var box = document.getElementById("servings");
  if (!box) return;
  var base = parseFloat(box.dataset.base);
  if (!(base > 0)) return;
  var value = box.querySelector(".tile-value");
  var original = value.textContent;
  var lang = document.documentElement.lang || "de";
  var current = base;
  var fractions = [[0.25, "¼"], [0.5, "½"], [0.75, "¾"], [1 / 3, "⅓"], [2 / 3, "⅔"]];

  function format(n) {
    if (n >= 10) return String(Math.round(n));
    var whole = Math.floor(n), rest = n - whole;
    if (rest < 0.04) return String(whole);
    if (rest > 0.96) return String(whole + 1);
    for (var i = 0; i < fractions.length; i++) {
      if (Math.abs(rest - fractions[i][0]) < 0.04) return (whole ? whole + " " : "") + fractions[i][1];
    }
    return (Math.round(n * 10) / 10).toLocaleString(lang);
  }

  function render() {
    var factor = current / base;
    value.textContent = current === base ? original : original.replace(/\d+(?:[.,]\d+)?/, format(current));
    document.querySelectorAll("li[data-qty]").forEach(function (li) {
      var qty = li.querySelector(".qty");
      if (!qty.dataset.original) qty.dataset.original = qty.textContent;
      if (current === base) { qty.textContent = qty.dataset.original; return; }
      var text = format(parseFloat(li.dataset.qty) * factor);
      if (li.dataset.qty2) text += "–" + format(parseFloat(li.dataset.qty2) * factor);
      qty.textContent = text;
    });
    box.querySelector('[data-step="-1"]').disabled = current <= 1;
  }

  box.querySelectorAll("button.step").forEach(function (button) {
    button.hidden = false;
    button.addEventListener("click", function () {
      current = Math.max(1, current + parseInt(button.dataset.step, 10));
      render();
    });
  });
  render();
})();
