(function () {
  // Three example investigations. Every step is shown at once when motion is reduced.
  var S = [
    [["q", "Why is checkout slow?"],
     ["t", "list_services(minutes=60)"], ["t", "search_traces(service=\"checkout\", min_ms=1000)"], ["t", "get_trace(4bf92f35…)"], ["t", "search_logs(service=\"payment\", level=\"error\")"],
     ["a", "<b>checkout p95 went from 210 ms to 1.4 s at 14:19.</b><span class='cite'>list_services</span><ol><li>In the slowest traces, <b>79% of the time is in payment → postgres</b>, a <b>SELECT … FOR UPDATE</b> that waits on a lock.<span class='cite'>get_trace</span></li><li>payment logs show <b>lock timeouts starting 90 s after payment-service v2.8.0 rolled out</b>.<span class='cite'>search_logs</span></li></ol>Likely cause: the new release holds row locks longer. Roll back v2.8.0 or shorten the transaction."]],
    [["q", "What changed in the last hour?"],
     ["t", "list_insights()"], ["t", "list_services(minutes=60)"], ["t", "list_alerts()"],
     ["a", "<b>Three things changed:</b><ol><li><b>email-worker errors jumped to 11%</b> at 13:52 (SMTP timeouts).<span class='cite'>list_insights</span></li><li><b>recommendations traffic doubled</b> after 13:40, latency is unchanged.<span class='cite'>list_services</span></li><li>The alert <b>Checkout p95 &gt; 1s</b> started firing at 14:21.<span class='cite'>list_alerts</span></li></ol>Everything else is within its normal range."]],
    [["q", "Is anything about to run out of memory?"],
     ["t", "metric_names(filter=\"memory\")"], ["t", "metric_query(k8s.container.memory_limit_utilization, group_by=k8s.pod.name)"],
     ["a", "<b>Yes, one pod.</b> <b>postgres-0 is at 97% of its 2 Gi limit</b> and has grown about 4% an hour since 10:00.<span class='cite'>metric_query</span> At this rate it reaches the limit in under an hour and will be OOM-killed. Everything else is below 60%. Raise the limit or find what is holding memory (the payment lock wait above keeps connections open)."]]
  ];
  var box = document.getElementById("msgs"), btns = document.querySelectorAll(".prompts button");
  var still = matchMedia("(prefers-reduced-motion: reduce)").matches, run = 0;
  function el(kind, html) {
    var d = document.createElement("div");
    d.className = (kind === "q" ? "q" : kind === "t" ? "tool" : "a") + " fade";
    if (kind === "t") d.textContent = html; else d.innerHTML = html;
    return d;
  }
  function play(i) {
    var my = ++run; box.innerHTML = "";
    btns.forEach(function (b) { b.setAttribute("aria-pressed", String(+b.dataset.s === i)); });
    var steps = S[i];
    if (still) { steps.forEach(function (s) { box.appendChild(el(s[0], s[1])); }); return; }
    var k = 0;
    (function next() {
      if (my !== run || k >= steps.length) return;
      var s = steps[k++];
      if (s[0] === "a") {
        var ty = document.createElement("div"); ty.className = "typing"; ty.innerHTML = "<i></i><i></i><i></i>"; box.appendChild(ty);
        setTimeout(function () { if (my !== run) return; ty.remove(); box.appendChild(el("a", s[1])); }, 900);
      } else { box.appendChild(el(s[0], s[1])); setTimeout(next, s[0] === "q" ? 650 : 420); }
    })();
  }
  btns.forEach(function (b) { b.addEventListener("click", function () { play(+b.dataset.s); }); });
  // Render the first conversation complete straight away, so the page is whole at rest; replay on click.
  S[0].forEach(function (s) { box.appendChild(el(s[0], s[1])); });
})();
