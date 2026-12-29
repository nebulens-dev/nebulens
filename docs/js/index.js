(function () {
  // Example rows for the hero's services table (clearly labelled "example data" in the UI).
  var rows = [
    ["api-gateway", 100, "ok", "12.4", "0.4%", "67 ms", [6,7,6,8,7,9,8,9,10,9]],
    ["checkout", 96, "ok", "6.1", "0.9%", "142 ms", [5,6,6,5,7,6,7,8,7,8]],
    ["payment-service", 71, "warn", "3.8", "2.6%", "1.4 s", [3,3,4,3,4,6,9,12,11,13]],
    ["recommendations", 100, "ok", "5.2", "0.3%", "58 ms", [7,6,7,7,6,7,8,7,7,8]],
    ["email-worker", 42, "err", "0.9", "11.2%", "310 ms", [2,2,3,2,6,9,8,10,12,11]],
    ["postgres", 100, "ok", "21.7", "0.2%", "11 ms", [8,9,8,9,9,10,9,10,10,11]]
  ];
  var colors = { ok: "var(--ok)", warn: "var(--warn)", err: "var(--err)" };
  var labels = { ok: "healthy", warn: "degraded", err: "critical" };
  var tb = document.getElementById("svc");
  if (!tb) tb = document.createElement("tbody");   // the hero shows the install video, not the example table
  rows.forEach(function (r) {
    var max = Math.max.apply(null, r[6]), min = Math.min.apply(null, r[6]);
    var pts = r[6].map(function (v, i) { return (i * 72 / 9).toFixed(1) + "," + (19 - (v - min) / ((max - min) || 1) * 16).toFixed(1); });
    var tr = document.createElement("tr");
    tr.innerHTML = "<td>" + r[0] + "</td><td><span class='pill " + (r[2] === "ok" ? "" : r[2]) + "'>" + r[1] + " · " + labels[r[2]] + "</span></td>" +
      "<td class='opt'>" + r[3] + "</td><td style='color:" + (r[2] === "ok" ? "var(--muted)" : colors[r[2]]) + "'>" + r[4] + "</td>" +
      "<td class='opt'>" + r[5] + "</td><td><svg class='spark' viewBox='0 0 72 22' aria-hidden='true'><path stroke='" + colors[r[2]] + "' d='M" + pts.join(" L") + "'/></svg></td>";
    tb.appendChild(tr);
  });

  // Hero video: start muted, once, unless the visitor asked for reduced motion or a data saver.
  var hv = document.querySelector(".hero-video");
  if (hv && !matchMedia("(prefers-reduced-motion: reduce)").matches && !(navigator.connection && navigator.connection.saveData)) {
    hv.muted = true; hv.preload = "auto";
    var started = hv.play();
    if (started && started.catch) started.catch(function () {});   // blocked: the poster and controls stay
    if ("IntersectionObserver" in window) {
      new IntersectionObserver(function (es) { if (!es[0].isIntersecting && !hv.paused) hv.pause(); }, { threshold: 0.15 }).observe(hv);
    }
  }

  // Copy the install commands.
  document.querySelectorAll(".install .cmd").forEach(function (box) {
    var btn = box.querySelector(".copy"), code = box.querySelector("code");
    btn.addEventListener("click", function () {
      var done = function () { btn.textContent = "Copied"; setTimeout(function () { btn.textContent = "Copy"; }, 1600); };
      var select = function () { var r = document.createRange(); r.selectNodeContents(code); var s = getSelection(); s.removeAllRanges(); s.addRange(r); btn.textContent = "Press Ctrl+C"; };
      try { navigator.clipboard.writeText(code.textContent).then(done, select); } catch (e) { select(); }
    });
  });

  // A quiet star field behind the hero; it twinkles only when motion is allowed.
  var cv = document.getElementById("sky"), ctx = cv.getContext("2d"), stars = [], still = matchMedia("(prefers-reduced-motion: reduce)").matches;
  function size() {
    var r = cv.getBoundingClientRect(), d = Math.min(window.devicePixelRatio || 1, 2);
    cv.width = r.width * d; cv.height = r.height * d; ctx.setTransform(d, 0, 0, d, 0, 0);
    stars = [];
    var n = Math.round(r.width * r.height / 5200);
    for (var i = 0; i < n; i++) stars.push({ x: Math.random() * r.width, y: Math.random() * r.height, r: Math.random() * 1.1 + .2, a: Math.random() * .6 + .15, p: Math.random() * 6.28 });
    draw(0);
  }
  function draw(t) {
    var r = cv.getBoundingClientRect();
    ctx.clearRect(0, 0, r.width, r.height);
    for (var i = 0; i < stars.length; i++) {
      var s = stars[i], a = still ? s.a : s.a * (.65 + .35 * Math.sin(t / 1400 + s.p));
      ctx.globalAlpha = a; ctx.fillStyle = i % 7 ? "#dcd8ff" : "#9fc3ff";
      ctx.beginPath(); ctx.arc(s.x, s.y, s.r, 0, 6.283); ctx.fill();
    }
    ctx.globalAlpha = 1;
  }
  size();
  addEventListener("resize", size);
  if (!still) (function loop(t) { draw(t); requestAnimationFrame(loop); })(0);
})();
