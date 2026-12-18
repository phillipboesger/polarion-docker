/* Scroll reveals and offscreen pausing for the motion in index.html.
   The page is complete without this file. */
(function () {
  if (window.matchMedia("(prefers-reduced-motion: reduce)").matches || !("IntersectionObserver" in window)) return;

  var pause = new IntersectionObserver(function (entries) {
    entries.forEach(function (e) {
      e.target.classList.toggle("is-offscreen", !e.isIntersecting);
    });
  });
  document.querySelectorAll(".stage, .steps").forEach(function (el) { pause.observe(el); });

  // Only what starts below the fold is hidden, and only now that script runs
  var reveal = new IntersectionObserver(function (entries) {
    entries.forEach(function (e) {
      if (!e.isIntersecting) return;
      reveal.unobserve(e.target);
      e.target.classList.add("in");
      // The steps keep "in", it drives their connector line
      if (!e.target.classList.contains("steps")) {
        setTimeout(function () { e.target.classList.remove("wait", "in"); }, 1100);
      }
    });
  }, { rootMargin: "0px 0px -8% 0px" });
  var targets = "main .heading, .install > *, main .cards:not(.steps) > *, .steps, .block > h2, .block > .section-sub, .viz-inner > *, .stats > div, .demo > h2, .demo-wrap, .closing-grid > *";
  document.querySelectorAll(targets).forEach(function (el) {
    if (el.getBoundingClientRect().top < window.innerHeight) return;
    var row = Array.prototype.indexOf.call(el.parentNode.children, el);
    el.style.setProperty("--delay", (row % 4) * 0.09 + "s");
    el.classList.add("wait");
    reveal.observe(el);
  });
})();
