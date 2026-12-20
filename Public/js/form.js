// Recipe form: shows the chosen photo in the photo box before saving.
(function () {
  var input = document.getElementById("image-input");
  if (!input) return;
  input.addEventListener("change", function () {
    var box = input.closest(".photo");
    var file = input.files && input.files[0];
    if (!box || !file) return;
    var img = box.querySelector("img") || document.createElement("img");
    img.alt = "";
    img.src = URL.createObjectURL(file);
    if (!img.parentNode) box.insertBefore(img, box.firstChild);
  });
})();
