document.querySelectorAll("[data-tabs]").forEach(function (box) {
  var tabs = box.querySelectorAll("[role=tab]");
  tabs.forEach(function (t, i) {
    t.addEventListener("click", function () { select(i); });
    t.addEventListener("keydown", function (e) {
      if (e.key === "ArrowRight" || e.key === "ArrowLeft") { e.preventDefault(); select((i + (e.key === "ArrowRight" ? 1 : tabs.length - 1)) % tabs.length); }
    });
  });
  function select(i) {
    tabs.forEach(function (t, j) {
      t.setAttribute("aria-selected", j === i ? "true" : "false"); t.tabIndex = j === i ? 0 : -1;
      document.getElementById(t.getAttribute("aria-controls")).hidden = j !== i;
    });
    tabs[i].focus();
  }
});
document.querySelectorAll(".copy").forEach(function (b) {
  b.addEventListener("click", function () {
    var pre = b.parentElement.querySelector("pre"), text = pre.textContent;
    var ok = function () { b.textContent = "copied"; setTimeout(function () { b.textContent = "copy"; }, 1500); };
    var sel = function () { var r = document.createRange(); r.selectNodeContents(pre); var s = getSelection(); s.removeAllRanges(); s.addRange(r); b.textContent = "ctrl+c"; };
    try { navigator.clipboard.writeText(text).then(ok, sel); } catch (e) { sel(); }
  });
});
