// Recipe image: opens full screen in a dialog; a tap anywhere, the × or Escape closes it. Without this script the link
// simply opens the image file.
(function () {
  var link = document.querySelector("a[data-lightbox]");
  var dialog = document.getElementById("lightbox");
  if (!link || !dialog || typeof dialog.showModal !== "function") return;
  link.addEventListener("click", function (event) {
    event.preventDefault();
    dialog.showModal();
  });
  dialog.addEventListener("click", function () { dialog.close(); });
})();
