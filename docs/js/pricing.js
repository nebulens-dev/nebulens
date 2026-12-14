(function () {
  var inp = document.getElementById("nodes-in"), fmt = function (n) { return "$" + n.toLocaleString("en-US"); };
  var monthly = false, A = document.getElementById("bill-annual"), M = document.getElementById("bill-monthly");
  function setBilling(m) {
    monthly = m;
    A.classList.toggle("on", !m); A.setAttribute("aria-pressed", String(!m));
    M.classList.toggle("on", m); M.setAttribute("aria-pressed", String(m));
    upd();
  }
  A.addEventListener("click", function () { setBilling(false); });
  M.addEventListener("click", function () { setBilling(true); });
  function upd() {
    var base = monthly ? 129 : 99, per = monthly ? 15 : 12;
    var n = +inp.value, extra = Math.max(0, n - 5), month = base + extra * per;
    document.getElementById("nodes-out").textContent = n;
    document.getElementById("base").textContent = fmt(base) + " / mo";
    document.getElementById("extra").textContent = extra + " × $" + per;
    document.getElementById("total").textContent = fmt(month) + " / mo";
    document.getElementById("year-label").textContent = monthly ? "Over 12 months (billed monthly)" : "Per year (billed annually)";
    document.getElementById("year").textContent = fmt(month * 12);
    // Datadog list prices, annual billing: Infrastructure Pro $15 + APM $31 per host per month (datadoghq.com/pricing/list)
    document.getElementById("compare").textContent = "For comparison, Datadog Infrastructure Pro + APM at list price is " + fmt(n * 46) +
      " / mo for " + n + " hosts, before logs and other add-ons (datadoghq.com/pricing/list, annual billing). Datadog is a trademark of Datadog, Inc.; NebuLens is not affiliated with it.";
  }
  // Online checkout: set this to the checkout service's address once it is live. Empty keeps "Request a Pro licence".
  var CHECKOUT_URL = "";
  var buy = document.getElementById("buy-pro");
  function buyLink() {
    if (!CHECKOUT_URL) return;
    buy.textContent = "Buy Pro";
    buy.href = CHECKOUT_URL + "/buy?nodes=" + inp.value + "&interval=" + (monthly ? "month" : "year");
  }
  buy.addEventListener("click", buyLink);
  buyLink();
  inp.addEventListener("input", upd); upd();
})();
