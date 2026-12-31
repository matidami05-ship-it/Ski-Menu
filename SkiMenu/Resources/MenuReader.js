// Turns a restaurant's web page, or the text of a photographed or PDF menu, into
// sections and dishes. Runs inside WKWebView (extractPage) and in JavaScriptCore
// (everything else), and is tested with tests/run.mjs.
(function (root) {
  "use strict";

  const MONEY = "(?:US)?[$€£]\\s?\\d{1,3}(?:[.,]\\d{1,2})?(?!\\d)|(?<![\\d.,/$])\\d{1,3}\\.\\d{2}(?![\\d%])";
  const priceAny = new RegExp(MONEY);
  const priceAll = new RegExp(MONEY, "g");
  // One price, or sizes such as "8 / 14" and "cup $4 | bowl $7"
  const priceOnly = new RegExp("^\\W*(?:(?:" + MONEY + "|\\d{1,3}|market price|mkt|m\\.?p\\.?)(?:\\s*(?:[/|,+–-]|to|and)?\\s*(?:sm|med|lg|small|medium|large|cup|bowl|half|full|glass|bottle|ea|each)?\\.?\\s*)?){1,4}$", "i");
  const priceTail = new RegExp("^(.*?\\S)[\\s.·•…_|–—-]*?(?:\\s|\\.{2,}|…)((?:(?:" + MONEY + "|\\d{1,3}|market price|mkt)\\s*(?:[/|–-]\\s*)?){1,3})$", "i");

  const SECTION = /^(?:our |the |all day |house |fresh |classic |signature |specialty |daily |chef'?s |from the )*(?:appetizers?|apps|starters?|small plates|shareables?|shares|sharing|snacks|bites|soups?|salads?|soups? (?:&|and|\+) salads?|salads? (?:&|and|\+) soups?|sandwiches|handhelds?|burgers?|wraps|tacos|burritos|quesadillas|enchiladas|fajitas|pizzas?|pasta|pastas|noodles|rice|curry|curries|sushi|sashimi|nigiri|maki|rolls|ramen|entr[eé]es?|mains?|main courses?|large plates|dinners?|lunch|breakfast|brunch|omelette?s|eggs|pancakes|waffles|griddle|steaks?|chops|grill|seafood|fish|chicken|beef|pork|lamb|vegetarian|vegan|vegetables|bbq|barbecue|wings|ribs|platters|combos?|combinations|specials|specialties|favorites|sides?|side dishes|sides? orders?|extras|add[- ]?ons|toppings|sauces|dips|kids|kids'? menu|children'?s menu|little ones|desserts?|sweets|treats|bakery|pastries|drinks?|beverages?|soft drinks|cocktails|mocktails|beers?|draft beers?|draft|bottles|wines?|red wines?|white wines?|red|white|spirits|coffee|tea|coffee (?:&|and) tea|juices?|smoothies|happy hour|antipasti|primi|secondi|contorni|dolci|tapas|dim sum|bowls|hibachi|teriyaki|tempura|udon|naan|breads?|tandoori|biryani|thali|gyros|kebabs?|mezze|friday fish fry|fish fry)(?: (?:menu|specials|entr[eé]es|plates|dishes|baskets|selections?|platters|favorites))?$/i;
  const JUNK = /(copyright|©|all rights reserved|privacy policy|terms of (?:use|service)|consuming raw|undercooked|foodborne|gratuity|sales tax|subject to change|please (?:inform|notify|alert)|before placing your order|food allerg|follow us|sign up|subscribe|newsletter|powered by|skip to|cookie|reservations?$|open(?:ing)? hours|^hours\b|@\w+\.\w|https?:|www\.|\.com\b|\(?\d{3}\)?[-. ]\d{3}[-. ]\d{4}|\b(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?s?\b.*\d{1,2}(?::\d\d)?\s*(?:am|pm)|^\d+ [a-z]+ (?:st|street|ave|avenue|rd|road|blvd|dr|drive|hwy)\b|^page \d+)/i;
  const BUTTON = /^(?:add(?: to (?:cart|order|bag))?|order(?: now| online)?|view(?: more| details)?|see more|read more|more info|learn more|customize|select|quick view|sold out|popular|new|\+|-|qty|#\d+ most liked|\d+%.*|from|starting at)$/i;
  const NOT_FOOD = /^(?:gift ?cards?|e-?gift.*|delivery(?: fee)?|sub-?total|total|tax|tip|service (?:fee|charge)|cart|checkout|minimum.*|your order.*|search|menu|home|contact.*|about.*|location.*|directions|call.*|reserve.*)$/i;

  // "6-Piece", "1/2 Pound", '12"', "Large": a size of the dish above it, not a dish.
  const SIZE = /^(?:(?:a|per|by the)\s+)?(?:(?:\d+(?:\s*\/\s*\d+)?(?:\.\d+)?|½|¼|¾|one|two|three|four|six|eight|ten|twelve|half|full|quarter|whole|single|double|triple|small|medium|large|regular|personal|family|kids?|sm|med|lg|reg|xl|x-large|extra large)[\s-]*(?:(?:full|half|whole)[\s-]*)?)?(?:pieces?|pcs?\.?|ct\.?|count|pounds?|lbs?\.?|oz\.?|ounces?|inch(?:es)?|in\.|["”″]|''|cup|bowl|pint|quart|glass|bottle|pitcher|carafe|slices?|order|dozen|rack|slab|tray|pan|stack|size|half|full|quarter|whole|single|double|triple|small|medium|large|regular|personal|family|sm|med|lg|reg|xl|x-large|extra large)\.?$/i;
  const INCHES = /^\d{1,2}\s?(?:["”″]|''|-?\s?inch(?:es)?)\s+(.+)$/i;
  const tidy = (s) => s.replace(/^[\s.·•…_|:–—*-]+|[\s.·•…_|:,–—*-]+$/g, "");
  const isSize = (label, title) => { const t = squash(label).replace(/[\s.·•…_|:–—*-]+$/, ""), m = t.match(INCHES); return SIZE.test(t) || !!(m && title && key(title).includes(key(m[1]))); };
  const squash = (s) => String(s == null ? "" : s).replace(/[\u00a0\u2000-\u200b\u202f\t\r\n]+/g, " ").replace(/ {2,}/g, " ").trim();
  function decode(s) {
    return squash(String(s == null ? "" : s).replace(/<[^>]+>/g, " ")
      .replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16)))
      .replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(+d))
      .replace(/&nbsp;/g, " ").replace(/&quot;/g, '"').replace(/&(?:apos|rsquo|lsquo);/g, "'")
      .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&"));
  }
  const letters = (s) => (s.match(/\p{L}/gu) || []).length;
  const isCaps = (s) => letters(s) >= 3 && s === s.toUpperCase() && s !== s.toLowerCase();
  function nice(s) {
    if (!isCaps(s)) return s;
    const small = /^(?:and|or|of|the|with|a|an|in|on|de|la|al|di|con|&)$/;
    return s.toLowerCase().split(" ").map((w, i) => (i && small.test(w)) ? w : w.replace(/(^|[^\p{L}'’])(\p{L})/gu, (_, a, b) => a + b.toUpperCase())).join(" ")
      .replace(/\b(Bbq|Blt|Bbqs|Ipa|Pbr|Nyc|Usda)\b/g, (m) => m.toUpperCase());
  }
  const cleanName = (s) => nice(squash(s).replace(/^[\s•·*\-–—|:]+|[\s.·•…_|:,\-–—*]+$/g, ""));
  const key = (s) => squash(s).toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();
  function cleanPrice(s) {
    s = squash(s).replace(/^[\W]*?(?=[$€£\d]|m)/i, "").replace(/[\s|/,–-]+$/, "");
    if (/^\d/.test(s) && /^[\d.,\s/|–-]+$/.test(s)) s = "$" + s;
    return s.replace(/([$€£])\s+/g, "$1");
  }
  const price = (p) => { const n = parseFloat(String(p).replace(/[^\d.]/g, "")); return n > 0 ? "$" + (Number.isInteger(n) ? n : n.toFixed(2)) : ""; };

  // MARK: Collecting

  function Menu() { this.sections = []; }
  Menu.prototype.add = function (section, item) {
    const name = cleanName(item.name);
    if (letters(name) < 3 || name.length > 90 || NOT_FOOD.test(name) || BUTTON.test(name) || JUNK.test(name)) return null;
    const title = cleanName(section || "") || "Menu";
    let s = this.sections.find((x) => key(x.name) === key(title));
    if (!s) { s = { name: title, items: [] }; this.sections.push(s); }
    const same = s.items.find((x) => key(x.name) === key(name));
    if (same) {
      same.desc = same.desc || squash(item.desc); same.price = same.price || item.price || ""; same.image = same.image || item.image || "";
      return same;
    }
    const it = { name, desc: squash(item.desc).slice(0, 400), price: item.price || "", image: item.image || "" };
    s.items.push(it);
    return it;
  };
  const count = (sections) => sections.reduce((n, s) => n + s.items.length, 0);
  function done(menu) { return menu.sections.filter((s) => s.items.length); }

  /// Combines several menu pages (lunch, dinner, drinks) into one.
  function merge(lists) {
    const m = new Menu();
    const seen = new Map();
    for (const list of lists) for (const s of list) for (const it of s.items) {
      const k = key(it.name) + "|" + it.price;
      const old = seen.get(k);
      if (old) { old.image = old.image || it.image; old.desc = old.desc || it.desc; continue; }
      const added = m.add(s.name, it);
      if (added) seen.set(k, added);
    }
    return done(m);
  }

  // MARK: Plain text

  function splitTail(line) {
    const m = line.match(priceTail);
    if (m && isSize(m[1])) return { rest: tidy(m[1]), price: cleanPrice(m[2]), size: true };
    if (!m || letters(m[1]) < 3) return null;
    // A bare number only counts as a price when it's a believable one ("Salad 12", not "Route 66 Burger 1").
    if (!priceAny.test(m[2]) && !/market|mkt/i.test(m[2])) {
      const n = parseInt(m[2], 10);
      if (n < 2 || n > 250 || /(?:serves|feeds|for|of|no\.?|#|route|choose|pick|any)$/i.test(m[1])) return null;
    }
    return { rest: m[1], price: cleanPrice(m[2]) };
  }
  const looksLikeText = (s) => /^[a-z]/.test(s) || (s.match(/,/g) || []).length >= 2 || /[.!]$/.test(s) || s.length > 60 || /^(?:served|topped|with|choice|includes|add|our|a|an|two|three|fresh|slow|house-?made)\b/i.test(s);
  function splitName(text) {
    let m = text.match(/^(.{3,60}?)(?:\s+[–—|-]\s+|:\s+|\s*\.{2,}\s*)(.+)$/);
    if (m && letters(m[1]) >= 3) return [m[1], m[2]];
    m = text.match(/^((?:[A-Z0-9&'’"-]{2,}\s+){1,7})([A-Z]?[a-z].{8,})$/);          // "CLUB SANDWICH turkey, bacon…"
    if (m) return [m[1], m[2]];
    return [text, ""];
  }

  function parseLines(input) {
    const lines = input.map(squash).filter((l) => l && !JUNK.test(l) && !BUTTON.test(l));
    const menu = new Menu();
    let section = "", last = null;
    const alone = lines.map((l) => priceOnly.test(l) && !/[\p{L}]{4,}/u.test(l.replace(/market|price|small|medium|large|bowl|half|full|glass|bottle|each/gi, "")));
    const tails = lines.map((l, i) => (alone[i] ? null : splitTail(l)));
    const addSize = (t) => { last.price = squash((last.price ? last.price + " / " : "") + t.rest + " " + t.price); };
    const nAlone = alone.filter(Boolean).length, nTail = tails.filter(Boolean).length;
    if (nAlone + nTail === 0) return [];

    if (nAlone > nTail) {
      // Prices sit on their own line: work out whether the name or the description comes right before them.
      let nameFirst = 0, descFirst = 0;
      alone.forEach((a, i) => { if (a && i && !alone[i - 1]) (looksLikeText(lines[i - 1]) || /,/.test(lines[i - 1])) ? descFirst++ : nameFirst++; });
      const namePrecedes = nameFirst >= descFirst;
      let buf = [];
      const isHead = (l) => SECTION.test(l);
      const flushDesc = (rows) => { for (const r of rows) { if (isHead(r)) { section = r; last = null; } else if (last && looksLikeText(r)) last.desc = squash(last.desc + " " + r).slice(0, 400); else if (isCaps(r)) { section = r; last = null; } } };
      lines.forEach((l, i) => {
        if (tails[i] && tails[i].size) { if (buf.length) { last = menu.add(section, { name: buf[0], desc: buf.slice(1).join(" "), price: "" }); buf = []; } if (last) addSize(tails[i]); return; }
        if (tails[i]) { flushDesc(buf); buf = []; const [n, d] = splitName(tails[i].rest); last = menu.add(section, { name: n, desc: d, price: tails[i].price }); return; }
        if (!alone[i]) { buf.push(l); return; }
        if (!buf.length) { if (last && !/\/|\|/.test(last.price)) last.price = squash(last.price + " / " + cleanPrice(l)); return; }
        let at;
        if (namePrecedes) at = buf.length - 1;
        else {
          // [section heading,] name, description…
          at = 0;
          buf.forEach((r, j) => { if (j < buf.length - 1 && isHead(r) && !looksLikeText(buf[j + 1]) && !/,/.test(buf[j + 1])) at = j + 1; });
          while (at < buf.length - 1 && (looksLikeText(buf[at]) || (buf.length - at > 2 && isCaps(buf[at]) && isCaps(buf[at + 1])))) at++;
        }
        flushDesc(buf.slice(0, at));
        last = menu.add(section, { name: buf[at], desc: buf.slice(at + 1).join(" "), price: cleanPrice(l) });
        buf = [];
      });
      flushDesc(buf);
      return done(menu);
    }

    lines.forEach((l, i) => {
      const t = tails[i];
      if (t) {
        const rest = t.rest;
        if (t.size) { if (last) addSize(t); return; }
        // "…sautéed onions and Swiss 14" finishes the dish named on the line above.
        if (last && !last.price && looksLikeText(rest)) { last.desc = squash(last.desc + " " + rest); last.price = t.price; return; }
        const [n, d] = splitName(rest);
        last = menu.add(section, { name: n, desc: d, price: t.price });
        return;
      }
      if (alone[i]) { if (last && !last.price) last.price = cleanPrice(l); return; }
      if (SECTION.test(l)) { section = l; last = null; return; }
      if (last && looksLikeText(l) && !isCaps(l)) { last.desc = squash(last.desc + " " + l).slice(0, 400); return; }
      const next = lines[i + 1] || "";
      const opensDish = (tails[i + 1] && tails[i + 1].size) || next && !SECTION.test(next) && looksLikeText(next) && !isCaps(next) && (tails[i + 1] || alone[i + 2] || tails[i + 2]);
      if (opensDish) { last = menu.add(section, { name: l, desc: "", price: "" }); return; }
      if (l.length <= 40 && !/[.,!?]$/.test(l) && (isCaps(l) || (tails[i + 1] && !/,/.test(l) && l.split(" ").length <= 3))) { section = l; last = null; return; }
      if (last) last.desc = squash(last.desc + " " + l).slice(0, 400);
    });
    return done(menu);
  }

  /// Rebuilds reading order from recognized text boxes (x, y, w, h from 0 to 1, y going down),
  /// joining each price to the dish on its row and reading columns one at a time.
  function linesFromBoxes(boxes) {
    boxes = boxes.filter((b) => squash(b.t));
    if (!boxes.length) return [];
    const isP = (b) => priceOnly.test(squash(b.t));
    function rows(list) {
      const out = [];
      for (const b of list.slice().sort((a, c) => (a.y + a.h / 2) - (c.y + c.h / 2))) {
        const mid = b.y + b.h / 2;
        const r = out.find((q) => Math.abs(q.mid - mid) < Math.min(q.h, b.h) * 0.55);
        if (r) { r.b.push(b); } else out.push({ mid, h: b.h, b: [b] });
      }
      return out.map((r) => r.b.sort((a, c) => a.x - c.x).map((b) => squash(b.t)).join("  "));
    }
    function split(list, depth) {
      const text = list.filter((b) => !isP(b));
      if (depth > 2 || text.length < 8) return rows(list);
      const x0 = Math.min(...list.map((b) => b.x)), x1 = Math.max(...list.map((b) => b.x + b.w)), width = x1 - x0;
      let best = null;
      for (let f = 0.25; f <= 0.75; f += 0.01) {
        const x = x0 + width * f;
        const cross = list.filter((b) => b.x < x - 0.004 && b.x + b.w > x + 0.004);
        const left = text.filter((b) => b.x + b.w <= x + 0.004), right = text.filter((b) => b.x >= x - 0.004);
        if (left.length < 4 || right.length < 4 || cross.length > list.length * 0.12) continue;
        // A real column starts at a shared left edge; loose text to the right of a name doesn't.
        const edges = right.map((b) => b.x).sort((a, b) => a - b), edge = edges[Math.floor(edges.length / 4)];
        const aligned = right.filter((b) => Math.abs(b.x - edge) < 0.035).length / right.length;
        if (aligned < 0.45) continue;
        // Prices for the left column belong left of the split.
        const strays = list.filter((b) => isP(b) && b.x >= x && b.x < edge - 0.02).length;
        const score = cross.length * 3 + strays * 2 + Math.abs(f - 0.5);
        if (!best || score < best.score) best = { score, x, cross };
      }
      if (!best) return rows(list);
      // Full-width lines (titles, banners) split the page into bands read top to bottom.
      const out = [], bars = best.cross.slice().sort((a, b) => a.y - b.y), rest = list.filter((b) => !best.cross.includes(b));
      let top = -1;
      for (const bar of bars.concat([null])) {
        const bottom = bar ? bar.y : 9;
        const band = rest.filter((b) => b.y >= top && b.y < bottom);
        out.push(...split(band.filter((b) => b.x < best.x - 0.004), depth + 1), ...split(band.filter((b) => b.x >= best.x - 0.004), depth + 1));
        if (bar) { out.push(squash(bar.t)); top = bar.y; }
      }
      return out;
    }
    return split(boxes, 0);
  }

  // MARK: Structured data

  function fromJSONLD(texts, base) {
    const menu = new Menu();
    const list = (v) => (v == null ? [] : Array.isArray(v) ? v : [v]);
    const typeIs = (o, t) => list(o && o["@type"]).some((x) => String(x).split("/").pop() === t);
    const img = (v) => { const f = list(v)[0]; const u = typeof f === "string" ? f : f && (f.url || f.contentUrl); try { return u ? new URL(u, base).href : ""; } catch (e) { return ""; } };
    const item = (o, section) => {
      const offer = list(o.offers)[0] || {};
      const p = offer.price != null ? offer.price : (offer.priceSpecification && list(offer.priceSpecification)[0].price) || offer.lowPrice;
      menu.add(section, { name: decode(o.name), desc: decode(o.description), price: p != null ? price(p) : "", image: img(o.image) });
    };
    const seen = new Set();
    const walk = (o, section) => {
      if (!o || typeof o !== "object" || seen.has(o)) return;
      seen.add(o);
      if (Array.isArray(o)) { o.forEach((x) => walk(x, section)); return; }
      if (typeIs(o, "MenuItem")) { item(o, section); return; }
      if (typeIs(o, "MenuSection")) section = decode(o.name) || section;
      for (const k in o) if (typeof o[k] === "object") walk(o[k], section);
    };
    for (const t of texts) { try { walk(JSON.parse(t.replace(/[\n\r\t]+/g, " ")), ""); } catch (e) { /* skip broken blocks */ } }
    return done(menu);
  }

  // MARK: Web page

  function imageOf(el, base) {
    const bad = /\.svg(?:$|\?)|sprite|icon|logo|placeholder|spacer|pixel|blank\./i;
    // Wix serves tiny crops; the part before /v1/ is the original picture.
    const full = (u) => { try { return u && !/^(data|blob):/.test(u) ? new URL(u, base).href.replace(/^(https:\/\/static\.wixstatic\.com\/media\/[^/]+)\/v1\/.*$/, "$1") : ""; } catch (e) { return ""; } };
    const biggest = (set) => (set || "").split(/,\s+/).map((p) => p.trim().split(/\s+/)).map(([u, w]) => [u, parseFloat(w) || 1]).filter(([u, w]) => u && w <= 1600).sort((a, b) => b[1] - a[1]).map((p) => p[0])[0];
    for (const im of el.querySelectorAll("img")) {
      if (im.naturalWidth && im.naturalWidth < 60) continue;
      const src = im.getAttribute("data-src") || im.getAttribute("data-lazy-src") || biggest(im.getAttribute("srcset") || im.getAttribute("data-srcset")) || im.currentSrc || im.getAttribute("src");
      const u = full(src);
      if (u && !bad.test(u)) return u;
    }
    for (const n of [el, ...el.querySelectorAll("[style*=background],[data-bg],[class*=image],[class*=photo],[class*=img]")]) {
      const m = (n.getAttribute("data-bg") || (n.ownerDocument.defaultView.getComputedStyle(n).backgroundImage) || "").match(/url\(["']?([^"')]+)|^(https?:\S+)/);
      const u = m && full(m[1] || m[2]);
      if (u && !bad.test(u)) return u;
    }
    return "";
  }

  const HEAD = "h1,h2,h3,h4,h5,h6,[role=heading]";
  const NAMED = HEAD + ",[class*=name i],[class*=title i],strong,b,dt";
  const textOf = (el) => squash(el.innerText || el.textContent);
  const linesOf = (el) => (el.innerText || el.textContent || "").split(/\n+/).map(squash).filter(Boolean);
  const strip = (s) => squash(s.replace(priceAll, " "));
  const shown = (el) => { const r = el.getClientRects(); return r.length > 0; };

  function describe(card, base, known) {
    let title = "";
    for (const n of card.querySelectorAll(NAMED)) {
      const t = cleanName(strip(textOf(n)));
      if (letters(t) >= 3 && t.length <= 90 && !BUTTON.test(t)) { title = t; break; }
    }
    const lines = linesOf(card).filter((l) => !BUTTON.test(l));
    let desc = [];
    for (const l of lines) {
      const s = strip(l).replace(/^[\s.·•|/–-]+|[\s·•|/–-]+$/g, "");
      if (letters(s) < 3) continue;
      if (!title) { const [n, d] = splitName(s); title = cleanName(n); if (d) desc.push(d); continue; }
      if (key(s) === key(title)) continue;
      const k = key(title);
      desc.push(key(s).startsWith(k + " ") ? s.slice(title.length).replace(/^[\s:–—|-]+/, "") : s);
    }
    const found = known || textOf(card).match(priceAll) || [];
    const unique = [...new Set(found.map(cleanPrice))].slice(0, 3);
    return { name: title, desc: desc.join(" "), price: unique.join(" / "), image: imageOf(card, base) };
  }

  function fromDOM(doc, base) {
    const skip = "script,style,noscript,template,nav,footer,[class*=cart i],[id*=cart i],[aria-hidden=true],del,s";
    const walker = doc.createTreeWalker(doc.body, 4);
    const nodes = [];
    for (let n = walker.nextNode(); n; n = walker.nextNode()) {
      const t = squash(n.nodeValue), p = n.parentElement;
      if (!t || !p) continue;
      const bare = /^\$?\s?\d{1,3}(?:\.\d{2})?$/.test(t) && /price|cost|amount/i.test(p.className + " " + (p.parentElement ? p.parentElement.className : ""));
      if ((priceAny.test(t) || bare) && !p.closest(skip) && shown(p)) nodes.push(n);
    }
    const used = new Set(), cards = [];
    const inside = (el) => nodes.filter((n) => el.contains(n));
    // Heading, description and price that simply follow each other with no box around them.
    const beside = (n, stop) => {
      let at = n.parentElement;
      while (at.parentElement && at.parentElement !== stop) at = at.parentElement;
      if (letters(strip(textOf(at))) >= 3) return null;
      const between = [];
      for (let p = at.previousElementSibling, i = 0; p && i < 5; p = p.previousElementSibling, i++) {
        if (nodes.some((x) => p.contains(x))) return null;
        const t = strip(textOf(p));
        if (p.matches(HEAD) || (p.matches("p,div") && p.querySelector("strong,b") && textOf(p.querySelector("strong,b")) === textOf(p))) {
          if (letters(t) < 3) return null;
          const pic = between.map((b) => imageOf(b, base)).find(Boolean) || "";
          return { el: p, item: { name: cleanName(t), desc: between.reverse().map(textOf).filter(Boolean).join(" "), price: cleanPrice((squash(n.nodeValue).match(priceAll) || [n.nodeValue]).join(" / ")), image: pic } };
        }
        between.push(p);
      }
      return null;
    };
    // The text beside a price, when that row holds just this one price.
    const labelOf = (n) => {
      let at = n.parentElement;
      while (at && at !== doc.body && !tidy(strip(textOf(at)))) at = at.parentElement;
      return at && at !== doc.body && inside(at).length === 1 ? { row: at, text: tidy(strip(textOf(at))) } : null;
    };
    // Sizes listed under a dish: climb to the block that also holds the dish's name, and keep them together.
    const sized = (n) => {
      const first = labelOf(n);
      if (!first || !(isSize(first.text) || INCHES.test(first.text))) return null;
      for (let up = first.row.parentElement, i = 0; up && up !== doc.body && i < 8; up = up.parentElement, i++) {
        const mine = inside(up), rows = mine.map(labelOf);
        if (mine.length > 8 || rows.some((r) => !r)) return null;
        const labels = new Set(rows.map((r) => key(r.text)));
        const rest = linesOf(up).filter((l) => letters(strip(l)) >= 3 && !labels.has(key(strip(l))) && !BUTTON.test(l));
        if (!rest.length) continue;
        const item = describe(up, base, []);
        if (labels.has(key(item.name)) || !item.name) { item.name = cleanName(strip(rest[0])); }
        if (!rows.every((r) => isSize(r.text, item.name))) return null;
        item.desc = rest.map(strip).filter((l) => key(l) !== key(item.name)).join(" ");
        item.price = mine.map((x, k) => rows[k].text.replace(INCHES, (m) => m.split(/\s/)[0]) + " " + cleanPrice((squash(x.nodeValue).match(priceAll) || [x.nodeValue])[0])).join(" / ");
        mine.forEach((x) => used.add(x));
        return { el: up, item };
      }
      return null;
    };
    for (const n of nodes) {
      if (used.has(n)) continue;
      const group = sized(n);
      if (group) { cards.push(group); continue; }
      let el = n.parentElement;
      while (el !== doc.body && letters(strip(textOf(el)).replace(/\b(?:sm|med|lg|small|medium|large|cup|bowl|half|full|glass|bottle|each|from|add|to|cart)\b/gi, "")) < 3) el = el.parentElement;
      if (!el) continue;
      if (el === doc.body) { const f = beside(n, el); if (f) { used.add(n); cards.push(f); } continue; }
      let mine = inside(el);
      const flat = mine.length > 1 && beside(n, el);
      if (flat) { used.add(n); cards.push(flat); continue; }
      if (mine.length > 4 || (mine.length > 1 && linesOf(el).filter((l) => !priceOnly.test(l) && letters(strip(l)) >= 3).length > mine.length + 2)) continue;
      for (let up = el.parentElement; up && up !== doc.body; up = up.parentElement) {
        if (inside(up).length > mine.length || textOf(up).length > 600) break;
        const had = el.matches(NAMED) || el.querySelector(NAMED);
        const adds = [...up.querySelectorAll(HEAD)].some((h) => !el.contains(h) && letters(textOf(h)) >= 3);
        if (had && adds) break;
        el = up;
      }
      mine.forEach((x) => used.add(x));
      const ps = mine.flatMap((x) => squash(x.nodeValue).match(priceAll) || [squash(x.nodeValue)]);
      cards.push({ el, item: describe(el, base, ps) });
    }
    return { cards, total: nodes.length };
  }

  /// Photo grids with no prices: repeated blocks that each have a heading plus a picture or description.
  function fromBlocks(doc, base) {
    let best = [];
    for (const parent of doc.body.querySelectorAll("ul,ol,div,section,main")) {
      if (parent.closest("nav,footer,header")) continue;
      const kids = [...parent.children].filter((c) => {
        const h = c.querySelectorAll("h2,h3,h4,h5,h6");
        return h.length === 1 && textOf(c).length < 500 && (c.querySelector("img") || c.querySelector("p"));
      });
      if (kids.length >= 4 && kids.length >= parent.children.length * 0.6) best.push(...kids);
    }
    return [...new Set(best)].map((el) => ({ el, item: describe(el, base) }));
  }

  function sectioned(doc, cards) {
    const menu = new Menu();
    const heads = [...doc.body.querySelectorAll(HEAD + ",[class*=section-title i],[class*=category-title i],[class*=category-name i],[class*=section-name i],caption,summary")]
      .filter((h) => !cards.some((c) => c.el.contains(h)) && letters(textOf(h)) >= 3 && textOf(h).length <= 50 && !h.closest("header,footer,nav"));
    // Some builders (Wix) label each group of dishes instead of using headings.
    const labelled = (el) => {
      const names = [];
      for (let at = el.parentElement; at && at !== doc.body; at = at.parentElement) {
        const name = at.matches("ul,ol,section,[role=list],[role=region],[role=tabpanel]") && squash(at.getAttribute("aria-label"));
        if (name && letters(name) >= 3 && name.length <= 50 && !/content|slide|gallery|carousel/i.test(name) && !names.some((x) => key(x) === key(name))) names.unshift(name);
      }
      return names.slice(-2).join(": ");
    };
    for (const c of cards) {
      let s = labelled(c.el);
      if (!s) for (const h of heads) { if (h.compareDocumentPosition(c.el) & 4) s = textOf(h); else break; }
      menu.add(strip(s), c.item);
    }
    return done(menu);
  }

  const MENU_WORD = /\b(?:menus?|carta|speisekarte)\b/i;
  function links(doc, base) {
    const here = new URL(base), out = new Map();
    const push = (href, text, frame) => {
      let u; try { u = new URL(href, base); } catch (e) { return; }
      if (!/^https?:$/.test(u.protocol)) return;
      u.hash = "";
      if (u.href === here.href.replace(/#.*/, "")) return;
      const path = decodeURIComponent(u.pathname + u.search).replace(/[-_/+]/g, " "), pdf = /\.pdf$/i.test(u.pathname), pic = /\.(?:jpe?g|png|webp)$/i.test(u.pathname);
      let s = 0;
      if (MENU_WORD.test(text)) s += 5;
      if (/\bmenus?/i.test(path)) s += 3;
      if (/\b(?:dinner|lunch|brunch|breakfast|food|eat|entrees)\b/i.test(text + " " + path)) s += 3;
      if (/\border(?: online| now)?\b/i.test(text)) s += 2;
      if (/toasttab|square\.site|popmenu|singleplatform|clover\.com|chownow|menufy|slicelife|spoton|bentobox|untappd/i.test(u.host) && !/\/(?:login|account)/.test(u.pathname)) s += 2;
      if (frame && s > 0) s += 2;
      // Category tabs on a menu page: /menu?menu=salads, /menu/salads
      const there = u.pathname.replace(/\/$/, ""), now = here.pathname.replace(/\/$/, "");
      if (u.host === here.host && /menu/i.test(now) && ((there === now && u.search !== here.search && /menu|categ|section|tab/i.test(u.search)) || there.startsWith(now + "/"))) s += 5;
      if (/\b(?:drinks?|wine|beer|cocktails?|dessert|kids|happy hour)\b/i.test(text + " " + path)) s -= s > 3 ? 2 : 0;
      if (/\b(?:catering|careers?|jobs|gift|reserv|events?|part(?:y|ies)|blog|press|contact|privacy|login|merch|shop|allergen|nutrition|facebook|instagram|yelp|tripadvisor)\b/i.test(text + " " + path + " " + u.host)) s -= 6;
      if (pic && !MENU_WORD.test(text + " " + path)) return;
      if (s < 3) return;
      const old = out.get(u.href);
      if (!old || old.score < s) out.set(u.href, { url: u.href, text: squash(text).slice(0, 60), score: s, kind: pdf ? "pdf" : pic ? "image" : "page" });
    };
    doc.querySelectorAll("a[href]").forEach((a) => { if (!/^\s*(#|javascript:|tel:|mailto:)/i.test(a.getAttribute("href"))) push(a.getAttribute("href"), squash(a.textContent) || a.getAttribute("aria-label") || a.title || ""); });
    doc.querySelectorAll("iframe[src],embed[src],object[data]").forEach((f) => push(f.getAttribute("src") || f.getAttribute("data"), f.title || "", true));
    return [...out.values()].sort((a, b) => b.score - a.score).slice(0, 16);
  }

  /// Large pictures that are probably photos of the menu itself.
  function menuPictures(doc, base) {
    const onMenuPage = MENU_WORD.test(new URL(base).pathname.replace(/[-_/]/g, " ")) || MENU_WORD.test(doc.title);
    return [...new Set([...doc.images].filter((im) => {
      const label = (im.alt + " " + im.src).replace(/[-_/]/g, " ");
      const w = im.naturalWidth, h = im.naturalHeight;
      return w >= 600 && h >= 600 && (MENU_WORD.test(label) || (onMenuPage && h > w * 1.15 && w >= 800)) && !im.closest("nav,header,footer");
    }).map((im) => im.currentSrc || im.src).filter((u) => /^https?:/.test(u)))].slice(0, 6);
  }

  /// Pictures elsewhere on the page whose caption names what they show.
  function namedPhotos(doc, base) {
    const out = [];
    for (const im of doc.images) {
      const name = squash(im.alt).replace(/\.(?:jpe?g|png|webp)$/i, "");
      if (letters(name) < 4 || name.length > 80 || im.closest("header,footer,nav") || /logo|icon|banner|exterior|interior/i.test(name)) continue;
      const box = doc.createElement("div"); box.appendChild(im.cloneNode());
      const url = imageOf(box, base);
      if (url) out.push({ name, url });
    }
    return out.slice(0, 80);
  }

  /// Gives dishes without a picture the captioned photo that names them.
  function attach(sections, photos) {
    const words = (t) => key(t).split(" ").filter((w) => w.length > 1 && !/^(?:the|and|with|our|of|style)$/.test(w));
    const list = photos.map((p) => ({ url: p.url, key: key(p.name), words: new Set(words(p.name)) }));
    for (const s of sections) for (const it of s.items) {
      if (it.image) continue;
      const k = key(it.name), w = words(it.name);
      const hit = list.find((p) => p.key === k) || (w.length >= 2 && list.find((p) => w.every((x) => p.words.has(x)) && p.words.size <= w.length + 2));
      if (hit) it.image = hit.url;
    }
    return sections;
  }

  function extractPage() {
    const doc = document, base = location.href;
    const results = [];
    const ld = fromJSONLD([...doc.querySelectorAll('script[type="application/ld+json"]')].map((s) => s.textContent), base);
    const dom = fromDOM(doc, base);
    const cards = sectioned(doc, dom.cards);
    let text = [];
    const main = doc.querySelector("main,[role=main]");
    // Text is the fallback when most prices couldn't be tied to a block of their own.
    if (dom.total >= 3 && dom.cards.length < dom.total * 0.5) text = parseLines(linesOf(main && textOf(main).length > 300 ? main : doc.body));
    else if (dom.total < 3 && MENU_WORD.test(base + " " + doc.title)) text = parseLines(linesOf(main && textOf(main).length > 300 ? main : doc.body));
    let blocks = [];
    if (Math.max(count(ld), count(cards), count(text)) < 4 && MENU_WORD.test(base.replace(/[-_/]/g, " ") + " " + doc.title)) blocks = sectioned(doc, fromBlocks(doc, base));
    results.push(ld, cards, text, blocks);
    results.sort((a, b) => count(b) - count(a));
    const best = results[0];
    // Borrow photos and descriptions the winning method missed.
    const extra = new Map();
    for (const r of results.slice(1)) for (const s of r) for (const it of s.items) if (it.image || it.desc) extra.set(key(it.name), it);
    for (const s of best) for (const it of s.items) { const e = extra.get(key(it.name)); if (e) { it.image = it.image || e.image; it.desc = it.desc || e.desc; it.price = it.price || e.price; } }
    // One picture repeated on many dishes is a placeholder, not a dish photo.
    const uses = {};
    for (const s of best) for (const it of s.items) if (it.image) uses[it.image] = (uses[it.image] || 0) + 1;
    for (const s of best) for (const it of s.items) if (uses[it.image] > 2) it.image = "";
    return { url: base, title: squash(doc.title), sections: best, count: count(best), links: links(doc, base), photos: namedPhotos(doc, base), pictures: menuPictures(doc, base) };
  }

  /// Scrolls through the page so lazy menus and photos load, then reads it.
  async function readPage() {
    const wait = (ms) => new Promise((r) => setTimeout(r, ms));
    let height = 0;
    for (let i = 0; i < 4; i++) {
      for (let y = 0; y < Math.min(document.documentElement.scrollHeight, 30000); y += innerHeight * 1.5) { scrollTo(0, y); await wait(60); }
      await wait(500);
      const h = document.documentElement.scrollHeight;
      if (h === height && i > 0) break;
      height = h;
    }
    scrollTo(0, 0);
    const page = extractPage();
    // Menus split into tabs on one page: open each tab and collect them all.
    const tabs = [...document.querySelectorAll("[role=tab]:not(a[href]),.menu-select-label")].filter((t) => shown(t) && letters(textOf(t)) >= 3).slice(0, 16);
    if (tabs.length > 1 && (page.count > 0 || MENU_WORD.test(location.href.replace(/[-_/]/g, " ")))) {
      const all = [page.sections];
      const start = location.href;
      for (const t of tabs) {
        t.click();
        await wait(700);
        if (location.href.split("#")[0] !== start.split("#")[0]) break;
        const more = extractPage();
        for (const s of more.sections) if (s.name === "Menu") s.name = textOf(t);
        all.push(more.sections);
      }
      page.sections = merge(all);
      page.count = count(page.sections);
    }
    return JSON.stringify(page);
  }

  // MARK: Example photos

  // Dish words -> the Wikipedia article whose lead photo shows that dish. Longer phrases win.
  const FOODS = {
    "cheese fries": "Cheese fries", "breaded mushrooms": "Fried mushrooms", "fried mushrooms": "Fried mushrooms", "toasted ravioli": "Toasted ravioli", "fried ravioli": "Toasted ravioli", "fried cheese ravioli": "Toasted ravioli", "drummies": "Buffalo wing", "chicago dog": "Chicago-style hot dog", "chicago hot dog": "Chicago-style hot dog", "polish": "Maxwell Street Polish", "polish sausage": "Maxwell Street Polish", "chicken nuggets": "Chicken nugget", "breaded shrimp": "Fried shrimp", "nacho": "Nachos", "sicilian pizza": "Sicilian pizza", "tuna sandwich": "Tuna fish sandwich", "red hot": "Hot dog",
    "cheeseburger": "Cheeseburger", "burger": "Hamburger", "hamburger": "Hamburger", "patty melt": "Patty melt", "sliders": "Slider (sandwich)", "veggie burger": "Veggie burger",
    "hot dog": "Hot dog", "chili dog": "Chili dog", "corn dog": "Corn dog", "bratwurst": "Bratwurst", "brat": "Bratwurst", "sausage": "Sausage",
    "club sandwich": "Club sandwich", "blt": "BLT sandwich", "reuben": "Reuben sandwich", "philly": "Cheesesteak", "cheesesteak": "Cheesesteak", "french dip": "French dip", "cuban": "Cuban sandwich", "grilled cheese": "Grilled cheese", "pulled pork": "Pulled pork", "italian beef": "Italian beef", "meatball sub": "Meatball sandwich", "lobster roll": "Lobster roll", "chicken sandwich": "Chicken sandwich", "croque": "Croque monsieur", "panini": "Panini (sandwich)", "gyro": "Gyros", "gyros": "Gyros", "falafel": "Falafel", "shawarma": "Shawarma", "banh mi": "Bánh mì", "sub": "Submarine sandwich", "hoagie": "Submarine sandwich", "sandwich": "Sandwich", "wrap": "Wrap (food)", "sloppy joe": "Sloppy joe", "avocado toast": "Avocado toast",
    "wings": "Buffalo wing", "mozzarella sticks": "Mozzarella sticks", "cheese curds": "Fried cheese", "curds": "Fried cheese", "nachos": "Nachos", "onion rings": "Onion ring", "loaded skins": "Potato skins", "potato skins": "Potato skins", "spinach dip": "Spinach dip", "artichoke dip": "Spinach dip", "bruschetta": "Bruschetta", "shrimp cocktail": "Prawn cocktail", "crab cake": "Crab cake", "crab cakes": "Crab cake", "pretzel": "Pretzel", "deviled eggs": "Deviled egg", "egg rolls": "Egg roll", "egg roll": "Egg roll", "spring rolls": "Spring roll", "spring roll": "Spring roll", "hummus": "Hummus", "guacamole": "Guacamole", "chips and salsa": "Salsa (food)", "queso": "Chile con queso", "charcuterie": "Charcuterie", "escargot": "Escargot", "poutine": "Poutine", "chicken tenders": "Chicken fingers", "chicken strips": "Chicken fingers", "chicken fingers": "Chicken fingers", "tater tots": "Tater tots", "garlic bread": "Garlic bread", "stuffed mushrooms": "Stuffed mushrooms", "edamame": "Edamame", "mussels": "Moules-frites", "steamed mussels": "Moules-frites", "ceviche": "Ceviche", "carpaccio": "Carpaccio", "meatballs": "Meatball", "jalapeno poppers": "Jalapeño popper",
    "clam chowder": "Clam chowder", "chowder": "Chowder", "french onion": "French onion soup", "chicken noodle": "Chicken soup", "tomato soup": "Tomato soup", "tomato bisque": "Tomato soup", "minestrone": "Minestrone", "chili": "Chili con carne", "gumbo": "Gumbo", "miso soup": "Miso soup", "tortilla soup": "Tortilla soup", "wonton soup": "Wonton", "hot and sour soup": "Hot and sour soup", "egg drop soup": "Egg drop soup", "bisque": "Bisque (food)", "soup": "Soup",
    "caesar": "Caesar salad", "cobb": "Cobb salad", "greek salad": "Greek salad", "caprese": "Caprese salad", "wedge salad": "Wedge salad", "house salad": "Garden salad", "garden salad": "Garden salad", "coleslaw": "Coleslaw", "cole slaw": "Coleslaw", "salad": "Salad",
    "margherita": "Pizza Margherita", "pepperoni": "Pepperoni", "pepperoni pizza": "Pizza", "deep dish": "Chicago-style pizza", "hawaiian pizza": "Hawaiian pizza", "calzone": "Calzone", "stromboli": "Stromboli (food)", "flatbread": "Flatbread", "pizza": "Pizza",
    "spaghetti and meatballs": "Spaghetti and meatballs", "spaghetti": "Spaghetti", "bolognese": "Bolognese sauce", "alfredo": "Fettuccine Alfredo", "carbonara": "Carbonara", "lasagna": "Lasagna", "ravioli": "Ravioli", "gnocchi": "Gnocchi", "penne vodka": "Penne alla vodka", "penne": "Pasta", "linguine": "Pasta", "mac and cheese": "Macaroni and cheese", "mac & cheese": "Macaroni and cheese", "macaroni": "Macaroni and cheese", "tortellini": "Tortellini", "risotto": "Risotto", "cacio e pepe": "Cacio e pepe", "pesto": "Pesto", "manicotti": "Manicotti", "pasta": "Pasta", "chicken parmesan": "Chicken parmesan", "chicken parm": "Chicken parmesan", "chicken parmigiana": "Chicken parmesan", "eggplant parmesan": "Parmigiana", "chicken marsala": "Chicken marsala", "chicken piccata": "Piccata", "veal piccata": "Piccata", "saltimbocca": "Saltimbocca", "osso buco": "Ossobuco",
    "ribeye": "Steak", "rib eye": "Steak", "filet mignon": "Steak", "filet": "Steak", "tenderloin": "Steak", "new york strip": "Steak", "ny strip": "Steak", "strip steak": "Steak", "sirloin": "Steak", "t-bone": "Steak", "porterhouse": "Steak", "flank steak": "Steak", "skirt steak": "Steak", "steak frites": "Steak frites", "steak tartare": "Steak tartare", "prime rib": "Roast beef", "steak": "Steak", "pork chop": "Pork chop", "pork chops": "Pork chop", "ribs": "Ribs (food)", "baby back": "Ribs (food)", "brisket": "Brisket", "meatloaf": "Meatloaf", "pot roast": "Pot roast", "schnitzel": "Schnitzel", "beef wellington": "Beef Wellington", "beef stroganoff": "Beef Stroganoff", "lamb chops": "Rack of lamb", "rack of lamb": "Rack of lamb", "duck": "Duck as food", "shepherd's pie": "Shepherd's pie", "pot pie": "Pot pie",
    "fried chicken": "Fried chicken", "roast chicken": "Roast chicken", "rotisserie chicken": "Rotisserie chicken", "chicken and waffles": "Chicken and waffles", "cordon bleu": "Cordon bleu (dish)", "chicken kiev": "Chicken Kiev", "grilled chicken": "Barbecue chicken", "jambalaya": "Jambalaya", "shrimp and grits": "Shrimp and grits",
    "fish and chips": "Fish and chips", "fish & chips": "Fish and chips", "fish fry": "Fried fish", "lobster": "Lobster Thermidor", "fried shrimp": "Fried shrimp", "coconut shrimp": "Fried shrimp", "shrimp": "Shrimp and prawn as food", "paella": "Paella", "walleye": "Fried fish", "perch": "Fried fish", "cod": "Fried fish",
    "taco": "Taco", "tacos": "Taco", "fish tacos": "Fish taco", "birria": "Birria", "burrito": "Burrito", "quesadilla": "Quesadilla", "enchilada": "Enchilada", "enchiladas": "Enchilada", "fajita": "Fajita", "fajitas": "Fajita", "chimichanga": "Chimichanga", "tamale": "Tamale", "tamales": "Tamale", "tostada": "Tostada (tortilla)", "elote": "Elote", "chile relleno": "Chile relleno", "carnitas": "Carnitas", "carne asada": "Carne asada", "pozole": "Pozole", "churros": "Churro", "empanada": "Empanada", "empanadas": "Empanada", "arepa": "Arepa",
    "california roll": "California roll", "sushi": "Sushi", "sashimi": "Sashimi", "nigiri": "Sushi", "spicy tuna": "Sushi", "dragon roll": "Sushi", "tempura": "Tempura", "ramen": "Ramen", "udon": "Udon", "teriyaki": "Teriyaki", "hibachi": "Teppanyaki", "gyoza": "Jiaozi", "potstickers": "Jiaozi", "dumplings": "Dumpling", "katsu": "Tonkatsu", "poke": "Poke (dish)", "bibimbap": "Bibimbap", "bulgogi": "Bulgogi", "korean bbq": "Korean barbecue", "japchae": "Japchae", "pho": "Pho", "pad thai": "Pad thai", "green curry": "Green curry", "red curry": "Red curry", "massaman": "Massaman curry", "tom yum": "Tom yum", "satay": "Satay", "drunken noodles": "Pad kee mao", "pad see ew": "Pad see ew", "papaya salad": "Green papaya salad", "fried rice": "Fried rice", "lo mein": "Lo mein", "chow mein": "Chow mein", "chow fun": "Beef chow fun", "general tso": "General Tso's chicken", "orange chicken": "Orange chicken", "kung pao": "Kung Pao chicken", "sweet and sour": "Sweet and sour pork", "sesame chicken": "Sesame chicken", "mongolian beef": "Mongolian beef", "beef and broccoli": "Beef and broccoli", "mapo tofu": "Mapo tofu", "peking duck": "Peking duck", "crab rangoon": "Crab rangoon", "xiao long bao": "Xiaolongbao", "soup dumplings": "Xiaolongbao", "dim sum": "Dim sum",
    "tikka masala": "Chicken tikka masala", "butter chicken": "Butter chicken", "saag paneer": "Saag", "palak paneer": "Palak paneer", "tandoori chicken": "Tandoori chicken", "biryani": "Biryani", "samosa": "Samosa", "samosas": "Samosa", "naan": "Naan", "vindaloo": "Vindaloo", "korma": "Korma", "chana masala": "Chana masala", "pakora": "Pakora", "dosa": "Dosa (food)", "curry": "Curry", "kebab": "Kebab", "kabob": "Kebab", "moussaka": "Moussaka", "spanakopita": "Spanakopita", "souvlaki": "Souvlaki", "dolmades": "Dolma", "tzatziki": "Tzatziki", "baba ganoush": "Baba ghanoush", "shakshuka": "Shakshouka",
    "pancakes": "Pancake", "pancake": "Pancake", "waffle": "Waffle", "waffles": "Waffle", "french toast": "French toast", "eggs benedict": "Eggs Benedict", "benedict": "Eggs Benedict", "omelet": "Omelette", "omelette": "Omelette", "biscuits and gravy": "Biscuits and gravy", "huevos rancheros": "Huevos rancheros", "breakfast burrito": "Breakfast burrito", "hash browns": "Hash browns", "corned beef hash": "Hash (food)", "bagel": "Bagel", "oatmeal": "Oatmeal", "quiche": "Quiche", "crepe": "Crêpe", "crepes": "Crêpe", "bacon": "Bacon", "scrambled eggs": "Scrambled eggs", "croissant": "Croissant", "cinnamon roll": "Cinnamon roll", "granola": "Granola", "acai bowl": "Açaí na tigela",
    "french fries": "French fries", "fries": "French fries", "sweet potato fries": "French fries", "truffle fries": "French fries", "mashed potatoes": "Mashed potato", "baked potato": "Baked potato", "potato pancakes": "Potato pancake", "potato salad": "Potato salad", "cornbread": "Cornbread", "baked beans": "Baked beans", "rice and beans": "Rice and beans", "applesauce": "Apple sauce",
    "cheesecake": "Cheesecake", "tiramisu": "Tiramisu", "creme brulee": "Crème brûlée", "brownie": "Chocolate brownie", "lava cake": "Molten chocolate cake", "molten": "Molten chocolate cake", "chocolate cake": "Chocolate cake", "carrot cake": "Carrot cake", "key lime pie": "Key lime pie", "apple pie": "Apple pie", "pecan pie": "Pecan pie", "sundae": "Sundae", "ice cream": "Ice cream", "gelato": "Gelato", "cannoli": "Cannoli", "bread pudding": "Bread pudding", "panna cotta": "Panna cotta", "beignets": "Beignet", "baklava": "Baklava", "flan": "Crème caramel", "tres leches": "Tres leches cake", "mochi": "Mochi", "milkshake": "Milkshake", "shake": "Milkshake", "cobbler": "Cobbler (food)", "donut": "Doughnut", "donuts": "Doughnut", "cookie": "Cookie", "cookies": "Cookie",
    "margarita": "Margarita", "old fashioned": "Old fashioned (cocktail)", "brandy old fashioned": "Old fashioned (cocktail)", "bloody mary": "Bloody Mary (cocktail)", "moscow mule": "Moscow mule", "martini": "Martini (cocktail)", "manhattan": "Manhattan (cocktail)", "mojito": "Mojito", "sangria": "Sangria", "mimosa": "Mimosa (cocktail)", "aperol spritz": "Spritz (cocktail)", "negroni": "Negroni", "pina colada": "Piña colada", "latte": "Latte", "cappuccino": "Cappuccino", "espresso": "Espresso", "iced tea": "Iced tea", "lemonade": "Lemonade", "smoothie": "Smoothie", 
  };
  const plain = (s) => " " + String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/’/g, "'").replace(/&/g, " and ").replace(/[^a-z0-9' -]+/g, " ").replace(/\s+/g, " ") + " ";
  const terms = Object.keys(FOODS).sort((a, b) => b.length - a.length).map((k) => [" " + k.replace(/&/g, "and") + " ", FOODS[k]]);
  /// The kind of dish this is ("Al's Smokehouse Burger" -> "Hamburger"), or "" when it isn't clear.
  function generic(name, desc, section) {
    const n = plain(name), sec = plain(section);
    const extra = /\b(?:extra|add|added|ingredients?|toppings?|sauce|dressing|crust|side of|substitute|upgrade)\b/.test(n);
    // On a pizza menu "Bacon Cheeseburger" is a pizza, not a burger.
    if (/ pizzas? /.test(sec) && !extra) {
      const kind = [["hawaiian", "Hawaiian pizza"], ["margherita", "Pizza Margherita"], ["calzone", "Calzone"], ["stromboli", "Stromboli (food)"], ["deep dish", "Chicago-style pizza"], ["stuffed", "Chicago-style pizza"], ["pepperoni", "Pepperoni"]].find(([w]) => n.includes(w));
      if (kind) return kind[1];
      return / (?:sicilian|silician) /.test(sec + n) ? "Sicilian pizza" : "Pizza";
    }
    const known = named(n, desc);
    if (known || extra) return known;
    const kind = [[/ burgers? /, "Hamburger"], [/ wings? /, "Buffalo wing"], [/ (?:hot dogs?|red hots?) /, "Hot dog"], [/ tacos? /, "Taco"], [/ salads? /, / soups? /.test(sec) ? "" : "Salad"], [/ (?:sandwiches|subs|hoagies) /, "Sandwich"], [/ (?:pasta|pastas) /, "Pasta"], [/ omelett?e?s? /, "Omelette"], [/ (?:sushi|rolls|maki) /, "Sushi"]].find(([re]) => re.test(sec));
    return kind ? kind[1] : "";
  }
  function named(n, desc) {
    const multi = terms.find(([k]) => k.trim().includes(" ") && n.includes(k));
    if (multi) return multi[1];
    // Otherwise the last food word names the dish: "Taco Salad" is a salad, "Steak Quesadilla" a quesadilla.
    const head = n.split(/ (?:with|w\/|over|in|topped|served|and) /)[0] + " ";
    let best = null, at = -1;
    for (const [k, v] of terms) { const i = head.lastIndexOf(k); if (i > at) { at = i; best = v; } }
    if (best) return best;
    const d = plain(desc);
    const hit = terms.find(([k]) => k.trim().includes(" ") && d.includes(k));
    return hit ? hit[1] : "";
  }

  // MARK: A different photo for each dish, from Wikimedia Commons

  // Names for the same sushi topping; the first match wins, so the specific ones come first.
  const TOPPINGS = [["ikura", "salmon roe"], ["tobiko", "flying fish roe"], ["masago", "smelt roe"], ["amaebi", "ama ebi", "sweet shrimp"], ["otoro", "chutoro", "toro", "fatty tuna"], ["hokkigai", "hokki", "surf clam"], ["uni", "sea urchin"], ["anago", "sea eel"], ["unagi", "eel"], ["hamachi", "yellowtail"], ["maguro", "tuna"], ["hotate", "scallop"], ["ebi", "shrimp", "prawn"], ["tako", "octopus"], ["ika", "squid"], ["tamago", "egg"], ["saba", "mackerel"], ["tai", "snapper", "sea bream"], ["hirame", "flounder", "fluke"], ["kani", "crab"], ["suzuki", "sea bass"], ["inari"], ["sake", "salmon"]];
  const INGREDIENTS = "sausage pepperoni mushroom onion pepper pineapple ham bacon chicken beef meatball shrimp spinach olive tomato garlic cheese cheddar mozzarella feta gorgonzola blue avocado egg turkey tuna salmon crab lobster pork lamb steak brisket potato broccoli artichoke eggplant basil pesto jalapeno bean rice corn apple strawberry blueberry chocolate caramel lemon peanut cucumber kale beet walnut anchovy".split(" ");
  const KINDS = [["pizza"], ["burger", "hamburger", "cheeseburger"], ["sandwich"], ["salad"], ["pasta", "spaghetti", "penne", "linguine"], ["wing", "wings"], ["taco"], ["burrito"], ["soup"], ["omelette", "omelet"], ["curry"], ["steak"], ["wrap"], ["quesadilla"], ["ramen"], ["pancake"], ["waffle"]];
  const DULL = new Set("a an and the of with in on or our your my by for to style special specials house homemade fresh classic original famous signature supreme deluxe favorite giant large small medium mini jumbo side order piece pieces served choice new world best plate dish combo basket platter".split(" "));
  const stem = (w) => w.length > 3 ? w.replace(/(?:ies)$/, "y").replace(/([^s])s$/, "$1").replace(/(ch|sh|to)es?$/, "$1") : w;
  const tokens = (t) => plain(t).replace(/['-]/g, " ").trim().split(/ +/).filter((w) => w && !/^\d+$/.test(w)).map(stem);
  const has = (title, phrase) => (" " + tokens(title).join(" ") + " ").includes(" " + tokens(phrase).join(" ") + " ");

  /// Searches to try for a dish, best first. Each says which words the photo's title must contain.
  function photoSearches(name, desc, section) {
    const n = plain(name), sec = plain(section), out = [];
    if (/\b(?:extra|add|added|ingredients?|toppings?|dressing|crust|substitute|upgrade)\b/.test(n)) return out;
    const roll = / (?:rolls?|maki|temaki) /.test(n + " " + sec) && !/ (?:egg|spring|cinnamon|lobster|summer) /.test(n);
    const japanese = / (?:sushi|sashimi|nigiri|maki|temaki) /.test(n + " " + sec);
    if (japanese) {
      const top = TOPPINGS.find((g) => g.some((w) => has(n, w)));
      const kind = / sashimi /.test(n) || (/ sashimi /.test(sec) && !/ (?:sushi|nigiri) /.test(sec + n)) ? ["sashimi"] : roll && / (?:rolls?|maki) /.test(n) ? ["roll", "maki", "makizushi"] : ["nigiri", "nigirizushi", "sushi", "zushi", "gunkan"];
      if (top && kind[0] !== "roll") { out.push({ query: any(top) + " " + any(kind.slice(0, 3)), all: [top, kind], like: [], topping: top[0] }); return out; }
    }
    const pizza = / pizzas? /.test(sec + " " + n);
    const kindName = generic(name, desc, section);
    const words = [...new Set(tokens(name))].filter((w) => !DULL.has(w) && w.length > 2).slice(0, 4);
    const food = [...new Set(tokens(name + " " + desc))].filter((w) => INGREDIENTS.includes(w));
    if (pizza && !words.includes("pizza")) words.push("pizza");
    const sure = kindName || words.some((w) => INGREDIENTS.includes(w)) || japanese;
    if (sure && (words.length > 1 || (words.length === 1 && named(n, "")))) out.push({ query: words.join(" "), all: words.map((w) => [w]), like: food });
    const kinds = pizza ? KINDS[0] : KINDS.find((k) => k.some((w) => tokens(name).includes(w))) || KINDS.find((k) => k.some((w) => tokens(kindName).includes(stem(w))));
    const fill = food.filter((w) => !kinds || !kinds.includes(w)).slice(0, 5);
    if (kinds && fill.length) out.push({ query: "intitle:" + kinds[0] + " " + any(fill), all: [kinds, fill], like: fill });
    return out;
  }
  const any = (list) => list.length > 1 ? "(" + list.map((w) => w.includes(" ") ? '"' + w + '"' : w).join(" OR ") + ")" : list[0];

  const WRONG = /\b(?:market|stall|sell(?:ing|er)|sale|vendor|farm|field|plant|tree|leaf|leaves|raw|uncooked|dough|logo|sign|signage|neon|menu|packag\w*|box(?:es)?|frozen|machine|museum|painting|drawing|map|poster|costume|cake|factory|shop front|storefront|exterior|interior|building|street|truck|menus|book|label|can|tin|fish market|live|species|specimen|person|people|man|woman|girl|boy|chef|cook(?:ing)? class|preparation|preparing|making|oven|blend\w*|festival|mascot|statue|toy|fake|plastic|replica|model|display|vending|receipt|advert\w*)\b/i;
  /// The title that best shows the dish and isn't already used on this menu, or "".
  function pickPhoto(titles, search, used) {
    let best = "", top = -Infinity;
    titles.forEach((title, i) => {
      const t = title.replace(/^File:/, "").replace(/\.\w+$/, "").replace(/\([\d\s]+\)/g, "");
      if (used.includes(title) || !search.all.every((group) => group.some((w) => has(t, w)))) return;
      const asked = search.all.flat().join(" ");
      const wrong = t.match(WRONG);
      if (wrong && !new RegExp("\\b" + wrong[0], "i").test(asked)) return;
      const hits = search.like.filter((w) => has(t, w)).length;
      let score = hits * 2 - i * 0.12 - Math.max(0, tokens(t).length - 6) * 0.15;
      score -= 2 * ["sandwich", "soup", "salad", "pizza", "burger", "wrap", "maki", "roll", "sashimi", "pasta", "taco", "sauce", "burrito"].filter((w) => has(t, w) && !has(asked, w)).length;
      if (search.topping) score -= 3 * TOPPINGS.filter((g) => !search.all[0].includes(g[0]) && g.some((w) => !search.all[0].some((x) => x.includes(w)) && has(t, w))).length;
      else score -= INGREDIENTS.filter((w) => has(t, w) && !search.like.includes(w) && !asked.includes(w)).length * 0.8;
      if (score > top) { top = score; best = title; }
    });
    return best;
  }

  root.SkiMenu = {
    photoSearches, pickPhoto,
    photoSearchesJSON: (name, desc, section) => JSON.stringify(photoSearches(name, desc, section)),
    pickPhotoJSON: (titles, search, used) => pickPhoto(JSON.parse(titles), JSON.parse(search), JSON.parse(used)),
    readPage, extractPage, parseLines, merge, generic, linesFromBoxes, foods: FOODS,
    parseText: (json) => JSON.stringify(parseLines(JSON.parse(json))),
    parseBoxes: (json) => JSON.stringify(merge(JSON.parse(json).map((page) => parseLines(linesFromBoxes(page))))),
    mergeJSON: (json, photos) => JSON.stringify(attach(merge(JSON.parse(json)), JSON.parse(photos || "[]"))),
  };
})(globalThis);
