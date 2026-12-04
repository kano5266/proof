/* Proof's website and proof-term's: the films, the cards, the marks, the keys (index.html's header) */
(() => {
  const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const still = matchMedia("(prefers-reduced-motion: reduce)");
  const esc = s => String(s).replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
  const look = () => document.body.classList.contains("night") ? "dark" : "light";
  /* a translated page (site-translations.py) says where the site's files are, and its words for the script's own */
  const ROOT = document.documentElement.dataset.root || "", STEPS = window.SITE_STEPS || {};
  const W = Object.assign({ Replay: "Replay", Day: "Day", Night: "Night" }, window.SITE_WORDS);
  /* Lucide's icons (lucide-static 0.460.0, ISC: Lucide-LICENSE.txt) */
  const REPLAY = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/></svg>', MOON = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"/></svg>', SUN = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2"/><path d="M12 20v2"/><path d="m4.93 4.93 1.41 1.41"/><path d="m17.66 17.66 1.41 1.41"/><path d="M2 12h2"/><path d="M20 12h2"/><path d="m6.34 17.66-1.41 1.41"/><path d="m19.07 4.93-1.41 1.41"/></svg>';

  /* the editor beside the sync film */
  const term = $("#term"), SRC = window.PROOF_SOURCE || [];
  if (term) {
    const tint = t => esc(t).replace(/(%.*)$/, '<span class="k">$1</span>').replace(/(\\[A-Za-z@]+)/g, '<span class="c">$1</span>')
      .replace(/(\$[^$]*\$)/g, '<span class="m">$1</span>').replace(/([{}])/g, '<span class="b">$1</span>');
    term.innerHTML = `<div class="bar"><i></i><i></i><i></i><b>demo.tex — nvim</b></div><div class="code"><div class="rows">${SRC.map((t, i) => `<div class="ln" data-l="${i + 1}"><span class="n">${i + 1}</span><span class="t">${tint(t) || " "}</span></div>`).join("")}</div></div>
      <div class="status"><span class="mode">NORMAL</span><span class="file">demo.tex</span><span class="pos"></span></div><div class="msg"></div>`;
  }
  function cursor(line, said) {
    if (!term || !line) return;
    $(".ln.cur", term)?.classList.remove("cur");
    const row = $(`.ln[data-l="${line}"]`, term); if (!row) return;
    row.classList.add("cur"); $(".pos", term).textContent = `${line}:1`; $(".msg", term).textContent = said || "";
    $(".rows", term).style.transform = `translateY(${Math.min(0, $(".code", term).clientHeight * 0.42 - row.offsetTop)}px)`;
  }


  /* the footer on the last page */
  const foot = $("body > footer"); if (foot) $(".install").append(foot);
  /* a card grows out of the button that opened it, and goes back into it */
  let from = null;
  /* the page behind a card tinted and blurred by a layer of its own: WebKit draws no backdrop-filter on ::backdrop */
  const scrim = document.createElement("div"); scrim.className = "scrim"; document.body.append(scrim);
  const unscrim = () => { scrim.classList.remove("on"); scrim.getAnimations().forEach(a => a.cancel()); };
  function show(c, b) {
    from = b; c.showModal(); c.focus();   /* else the browser focuses the close button, ringed */
    scrim.classList.add("on");
    if (still.matches || !b) return;
    const cr = c.getBoundingClientRect(), br = b.querySelector("i")?.getBoundingClientRect() || b.getBoundingClientRect();
    c.style.transformOrigin = `${br.left + br.width / 2 - cr.left}px ${br.top + br.height / 2 - cr.top}px`;
    c.animate([{ transform: "scale(.2)", opacity: 0 }, { opacity: 1, offset: .35 }, { transform: "none", opacity: 1 }], { duration: 340, easing: "cubic-bezier(.2, .9, .25, 1)" });
    scrim.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 240 });
  }
  function hide(c) {
    if (still.matches || !from || c.dataset.going) { c.close(); unscrim(); return; }
    c.dataset.going = 1;
    c.animate([{ transform: "none", opacity: 1 }, { transform: "scale(.2)", opacity: 0 }], { duration: 200, easing: "cubic-bezier(.4, 0, .9, .4)", fill: "forwards" })
      .finished.then(() => { c.close(); c.getAnimations().forEach(a => a.cancel()); unscrim(); delete c.dataset.going; });
    scrim.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 200, fill: "forwards" });
  }
  $$(".open-card").forEach(b => b.onclick = () => show($("#card-" + b.dataset.card), b));
  $$(".install .more a[data-card]").forEach(a => a.onclick = e => { e.preventDefault(); show($("#card-" + a.dataset.card), a); });
  $$(".card").forEach(c => {
    $(".close", c).onclick = () => hide(c);
    c.addEventListener("click", e => { if (e.target === c) hide(c); });   /* the backdrop's clicks land on the dialog itself */
    c.addEventListener("cancel", e => { e.preventDefault(); hide(c); });   /* Esc: the same way out */
  });
  /* the page shown, its mark lit; a mark clicked glides there (a script's scroll is not held by scroll-snap-stop) */
  document.documentElement.classList.add("js");   /* a highlight waits to be drawn only where a script will draw it */
  const shown = new IntersectionObserver(es => es.forEach(e => { if (!e.isIntersecting) return;
    e.target.classList.add("seen");
    $$(".marks a").forEach(a => a.toggleAttribute("aria-current", a.getAttribute("href") === "#" + e.target.id));
    const cs = getComputedStyle(e.target);
    $$(".marks").forEach(m => { m.style.setProperty("--now-day", cs.getPropertyValue("--mark-day")); m.style.setProperty("--now-night", cs.getPropertyValue("--mark-night")); }); }), { threshold: 0.5 });
  $$(".hero, .feature, .install").forEach(el => shown.observe(el));
  $$(".marks a").forEach(a => a.onclick = e => { e.preventDefault();
    scrollTo({ top: $(a.getAttribute("href")).getBoundingClientRect().top + scrollY, behavior: "smooth" }); });
  new IntersectionObserver(es => document.documentElement.classList.toggle("away", !es[0].isIntersecting)).observe($(".download"));
  /* the language Proof's page was read in, remembered: proof-term's page, English only, links back to it */
  if ($(".langmenu")) { try { localStorage.setItem("proof-lang", document.documentElement.lang); } catch (e) {} }
  else { let l = null; try { l = localStorage.getItem("proof-lang"); } catch (e) {}
         if (l === "ja" || l === "zh-Hans") $$('a[href="./"]').forEach(a => a.setAttribute("href", l + "/")); }
  /* the language menu: shut by a click elsewhere or Esc */
  const lm = $(".langmenu");
  if (lm) { addEventListener("click", e => { if (!lm.contains(e.target)) lm.open = false; });
            addEventListener("keydown", e => { if (e.key === "Escape") lm.open = false; }); }
  $(".brand").onclick = e => { e.preventDefault(); scrollTo({ top: 0, behavior: "smooth" }); };
  /* scroll-snap-stop holds Home and End to the next page; a script's scroll is not held */
  addEventListener("keydown", e => {
    if (!document.documentElement.classList.contains("pages") || $("dialog[open]") || (e.key !== "Home" && e.key !== "End") || e.metaKey || e.altKey || e.ctrlKey || e.shiftKey) return;
    if (/^(INPUT|TEXTAREA|SELECT)$/.test(e.target.tagName)) return;
    e.preventDefault(); scrollTo({ top: e.key === "Home" ? 0 : document.documentElement.scrollHeight, behavior: "smooth" });
  });

  /* each film's colour as motion.sh set Proof for it, its pen by day and at night (Proof's Colour.swift) */
  const PEN = { refs: ["#6f86dd", "#6f86dd"], sync: ["#5f3df5", "#7f64f7"], diff: ["#2a88f4", "#64a9f7"],
                marks: ["#f53d81", "#f7649a"], keys: ["#c2780a", "#f7d964"], tour: ["#089b45", "#64f7a1"] };

  /* a film: played once, when it is first half in view; its steps lit as it reaches them, a step clicked plays from there */
  const films = $$("[data-film]").map(el => {
    const name = el.dataset.film, list = $(`[data-steps="${name}"]`);
    if (list && PEN[name]) { list.style.setProperty("--pen-day", PEN[name][0]); list.style.setProperty("--pen-night", PEN[name][1]); }
    el.innerHTML = `<video muted playsinline preload="metadata"></video>`;
    const again = document.createElement("button"); again.className = "again"; again.type = "button"; again.innerHTML = `${REPLAY}<span>${W.Replay}</span>`;
    (list || el).after(again);
    const v = $("video", el), src = () => `${ROOT}films/${name}-${el.dataset.look || look()}`;
    let steps = [], shown = -2, seen = false, frame = 0;
    /* a step's part: from its start (the film's, for the first) to the next step's, or the film's end */
    const from = i => i === 0 ? 0 : steps[i].t, to = i => i + 1 < steps.length ? steps[i + 1].t : (v.duration || steps[i].t + 2);
    function size() {
      if (!list || !steps.length) return;
      const d = steps.map((x, i) => to(i) - from(i));
      list.style.setProperty("--cols", d.map(x => `minmax(110px, ${x.toFixed(2)}fr)`).join(" "));   /* 110 px: its words fit */
      $$("li", list).forEach((li, i) => li.style.setProperty("--h", `${Math.round(d[i] * 22)}px`));   /* 22 px a second */
    }
    function load(keep) {
      if (keep && el.dataset.look) return;   /* its one recording serves both appearances */
      const t = keep ? v.currentTime : 0, playing = keep && !v.paused;
      v.poster = src() + ".jpg"; v.src = src() + ".mp4";
      if (keep) v.addEventListener("loadedmetadata", () => { v.currentTime = t; if (playing) v.play().catch(() => {}); }, { once: true });
    }
    load(false);
    fetch(src() + ".json").then(r => r.json()).then(s => {
      steps = s;
      if (list) {
        list.innerHTML = s.map((x, i) => `<li><button data-i="${i}">${esc(STEPS[x.text] || x.text)}</button></li>`).join("");
        size();
        $$("button", list).forEach(b => b.onclick = () => { v.currentTime = Math.max(0, steps[b.dataset.i].t - 0.15); v.play().catch(() => {}); });
      }
      if (name === "sync") cursor(steps.find(x => x.line)?.line);
    }).catch(() => {});
    function mark() {
      const t = v.currentTime; let k = -1;
      steps.forEach((x, i) => { if (x.t <= t + 0.05) k = i; });
      const lit = steps.length ? Math.max(k, 0) : -1;   /* the bar starts with the film */
      if (list && lit >= 0) list.children[lit]?.querySelector("button").style.setProperty("--p", Math.min(1, Math.max(0, (t - from(lit)) / (to(lit) - from(lit)))));
      if (k === shown) return; shown = k;
      if (list) $$("li", list).forEach((li, i) => { li.classList.toggle("on", i === lit); li.classList.toggle("past", i < lit); if (i !== lit) li.querySelector("button").style.setProperty("--p", 0); });
      if (name === "sync" && k >= 0) cursor(steps.slice(0, k + 1).reverse().find(x => x.line)?.line, k > 0 ? ":VimtexView" : "");
    }
    function tick() { mark(); if (!v.paused) frame = requestAnimationFrame(tick); }
    v.addEventListener("loadedmetadata", size);
    v.addEventListener("timeupdate", mark);
    v.addEventListener("seeked", mark);
    v.addEventListener("ended", () => { el.classList.add("ended"); again.classList.add("ended"); });
    v.addEventListener("play", () => { el.classList.remove("ended", "paused"); again.classList.remove("ended"); cancelAnimationFrame(frame); tick(); });
    v.addEventListener("pause", () => { if (!v.ended && seen) el.classList.add("paused"); });
    v.addEventListener("click", () => v.paused ? v.play().catch(() => {}) : v.pause());
    again.onclick = () => { v.currentTime = 0; v.play().catch(() => {}); };
    new IntersectionObserver(es => {
      for (const e of es) {
        seen = e.isIntersecting;
        if (seen && !still.matches && v.paused && !el.classList.contains("paused") && !el.classList.contains("ended")) v.play().catch(() => {});
        if (!seen && !v.paused) v.pause();
      }
    }, { threshold: 0.5 }).observe(el);
    return { load };
  });

  /* day and night: the page, and the films recorded in the matching appearance */
  function label() { const on = look() === "dark", b = $("#appearance"); b.setAttribute("aria-label", on ? W.Day : W.Night); b.title = on ? W.Day : W.Night; b.innerHTML = on ? SUN : MOON; }
  label();
  $("#appearance").onclick = () => {
    const on = look() !== "dark";
    const turn = () => { document.body.classList.toggle("night", on); label(); films.forEach(f => f.load(true)); };
    try { localStorage.setItem("proof-night", on ? "1" : "0"); } catch (e) {}
    if (still.matches || !document.startViewTransition) turn(); else document.startViewTransition(turn);
  };
})();
