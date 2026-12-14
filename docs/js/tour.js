(function () {
  var box = document.getElementById("steps"), tabs = box.querySelectorAll("[role=tab]"), cur = 0, timer = null;
  var still = matchMedia("(prefers-reduced-motion: reduce)").matches;
  function show(i, user) {
    cur = i;
    tabs.forEach(function (t, j) {
      t.setAttribute("aria-selected", j === i ? "true" : "false"); t.tabIndex = j === i ? 0 : -1;
      document.getElementById(t.getAttribute("aria-controls")).hidden = j !== i;
    });
    if (user) stop(); else restartBar();
  }
  function restartBar() { var i = tabs[cur].querySelector(".bar i"); i.style.animation = "none"; void i.offsetWidth; i.style.animation = ""; }
  function stop() { clearInterval(timer); timer = null; box.classList.remove("auto"); }
  tabs.forEach(function (t, i) {
    t.addEventListener("click", function () { show(i, true); });
    t.addEventListener("keydown", function (e) {
      var k = e.key, n = tabs.length;
      if (k === "ArrowDown" || k === "ArrowRight") { e.preventDefault(); show((i + 1) % n, true); tabs[(i + 1) % n].focus(); }
      if (k === "ArrowUp" || k === "ArrowLeft") { e.preventDefault(); show((i + n - 1) % n, true); tabs[(i + n - 1) % n].focus(); }
    });
  });
  if (still) box.classList.remove("auto");
  else timer = setInterval(function () { show((cur + 1) % tabs.length, false); }, 7000);
})();
