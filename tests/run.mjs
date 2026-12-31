// node tests/run.mjs  (needs Playwright + Chrome). Checks the menu reader on typical page layouts.
import { createRequire } from "module"; import fs from "fs"; import http from "http";
const require = createRequire(import.meta.url);
let chromium; try { ({ chromium } = require("playwright")); } catch { ({ chromium } = require("/opt/npm-tools/node_modules/playwright")); }
const src = fs.readFileSync(new URL("../SkiMenu/Resources/MenuReader.js", import.meta.url), "utf8");
(0, eval)(src); const M = globalThis.SkiMenu;
let bad = 0; const flat = (s) => s.map((x) => `[${x.name}] ` + x.items.map((i) => `${i.name}|${i.price}|${i.desc}${i.image ? "|IMG " + i.image.split("/").pop() : ""}`).join(" ;; ")).join("\n");
function check(name, got, want) { const g = typeof got === "string" ? got : flat(got); const miss = want.filter((w) => !g.includes(w)); if (miss.length) { bad++; console.log("FAIL", name, "\n  missing:", miss, "\n  got:\n" + g); } else console.log("ok  ", name); }

const pages = {
"/toast/menu": `<title>Order online</title><nav><a href="/menu">Menu</a></nav><main><h2>Starters</h2><ul>
 <li><button><div><h3>Cheese Curds</h3><p>Beer battered, house ranch</p><span>$11.00</span></div><img src="/i/curds.jpg" width=200 height=200></button></li>
 <li><button><div><h3>Wings</h3><p>Buffalo, BBQ or dry rub</p><span>$14.50</span></div><img src="/i/wings.jpg" width=200 height=200></button></li></ul>
 <h2>Burgers</h2><ul><li><button><div><h3>Lakefront Burger</h3><p>Two patties, American cheese</p><span>$16.00</span></div><div style="background-image:url(/i/burger.jpg);width:90px;height:90px"></div></button></li>
 <li><button><div><h3>Patty Melt</h3><p>Rye, onions, Swiss</p><span>$15.00</span></div></button></li></ul></main><footer>Gift cards from $25.00</footer>`,
"/wp/menu": `<title>Dinner Menu</title><h1>Dinner</h1><h2>SOUPS &amp; SALADS</h2><h4>FRENCH ONION SOUP</h4><p>Gruyere, crostini</p><p>$9</p><h4>CAESAR SALAD</h4><p>Romaine, parmesan, croutons</p><p>$12</p><h2>ENTREES</h2><h4>GRILLED SALMON</h4><p>Lemon butter, asparagus, rice</p><p>$27</p><h4>CHICKEN MARSALA</h4><p>Mushrooms, marsala wine</p><p>$23</p>`,
"/sq/menu": `<title>Menu - Cafe</title><div class="menu-section"><div class="menu-section-title">Breakfast</div><div class="menu-items">
 <div class="menu-item"><div class="menu-item-title">Eggs Benedict</div><div class="menu-item-description">Ham, hollandaise</div><span class="menu-item-price-bottom"><span>$</span>14</span></div>
 <div class="menu-item"><div class="menu-item-title">French Toast</div><div class="menu-item-description">Brioche, maple syrup</div><div class="menu-item-price">12</div></div>
 <div class="menu-item"><div class="menu-item-title">Soup of the Day</div><div class="menu-item-price">Cup $4.00 | Bowl $7.00</div></div></div></div>
 <div class="menu-section"><div class="menu-section-title">Lunch</div><div class="menu-item"><div class="menu-item-title">BLT</div><div class="menu-item-description">Bacon, lettuce, tomato</div><div class="menu-item-price">$11.50</div></div>
 <div class="menu-item"><div class="menu-item-title">Turkey Club</div><div class="menu-item-price">$13</div></div></div>`,
"/ld/menu": `<title>x</title><script type="application/ld+json">{"@context":"https://schema.org","@type":"Restaurant","hasMenu":{"@type":"Menu","hasMenuSection":[{"@type":"MenuSection","name":"Pizza","hasMenuItem":[{"@type":"MenuItem","name":"Margherita","description":"Basil &amp; mozzarella","image":"/i/marg.jpg","offers":{"@type":"Offer","price":"15.50"}},{"@type":"MenuItem","name":"Pepperoni","offers":[{"price":17}]},{"@type":"MenuItem","name":"Hawaiian","offers":{"price":"18.00"}},{"@type":"MenuItem","name":"Veggie","offers":{"price":"16"}}]}]}}</script><p>Hi</p>`,
"/grid/menu": `<title>Our Menu</title><h2>Tacos</h2><div class=g>${["Al Pastor","Carnitas","Birria","Pescado"].map((t) => `<div><img src="/i/${t.replace(" ","")}.jpg" width=300 height=300><h3>${t}</h3><p>Served with onion and cilantro</p></div>`).join("")}</div>`,
"/home": `<title>Joe's</title><nav><a href="/menus/dinner">Dinner Menu</a><a href="/files/lunch-menu.pdf">Lunch</a><a href="/careers">Careers</a><a href="#menu">Menu</a><a href="/catering-menu">Catering Menu</a><a href="https://www.toasttab.com/joes">Order Online</a></nav><p>Welcome. Lunch from $10.</p><iframe src="https://joes.popmenu.com/embed"></iframe>`,
};
const png = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==", "base64");
const server = http.createServer((q, r) => { const p = pages[q.url]; if (p) { r.setHeader("content-type", "text/html; charset=utf-8"); r.end("<!doctype html><body>" + p); } else if (q.url.startsWith("/i/")) { r.setHeader("content-type", "image/svg+xml"); r.end(`<svg xmlns="http://www.w3.org/2000/svg" width="400" height="400"/>`); } else { r.statusCode = 404; r.end(); } }).listen(0);
const port = server.address().port, b = await chromium.launch({ executablePath: "/usr/bin/google-chrome", args: ["--no-sandbox", "--no-proxy-server"] }), page = await b.newPage({ viewport: { width: 430, height: 900 } });
const read = async (p) => { await page.goto(`http://127.0.0.1:${port}${p}`, { waitUntil: "domcontentloaded" }); return JSON.parse(await page.evaluate(src + "; SkiMenu.readPage()")); };
let r = await read("/toast/menu");
check("ordering page", r.sections, ["[Starters] Cheese Curds|$11.00|Beer battered, house ranch|IMG curds.jpg", "[Burgers] Lakefront Burger|$16.00|Two patties, American cheese|IMG burger.jpg", "Patty Melt|$15.00|Rye, onions, Swiss"]);
if (flat(r.sections).includes("Gift")) { bad++; console.log("FAIL footer leaked"); }
check("flat WordPress page", (await read("/wp/menu")).sections, ["[Soups & Salads] French Onion Soup|$9|Gruyere, crostini", "Caesar Salad|$12|", "[Entrees] Grilled Salmon|$27|Lemon butter, asparagus, rice", "Chicken Marsala|$23|Mushrooms, marsala wine"]);
check("Squarespace menu", (await read("/sq/menu")).sections, ["[Breakfast] Eggs Benedict|$14|Ham, hollandaise", "French Toast|$12|Brioche, maple syrup", "Soup of the Day|$4.00 / $7.00|", "[Lunch] BLT|$11.50|Bacon, lettuce, tomato", "Turkey Club|$13|"]);
check("structured data", (await read("/ld/menu")).sections, ["[Pizza] Margherita|$15.50|Basil & mozzarella|IMG marg.jpg", "Pepperoni|$17|"]);
check("photo grid, no prices", (await read("/grid/menu")).sections, ["[Tacos] Al Pastor||Served with onion and cilantro|IMG AlPastor.jpg", "Pescado||"]);
r = await read("/home"); const ls = r.links.map((l) => l.kind + " " + l.url.replace(/^https?:\/\/[^/]*:\d+/, "")).join("\n");
check("menu links", ls, ["page /menus/dinner", "pdf /files/lunch-menu.pdf", "https://www.toasttab.com/joes", "https://joes.popmenu.com/embed"]);
if (/careers|catering/.test(ls) || r.count > 1) { bad++; console.log("FAIL extra links", ls, flat(r.sections)); }

check("text: price at end", M.parseLines(["THE BOATHOUSE", "APPETIZERS", "Cheese Curds .......... 10.95", "White cheddar, ranch", "Bruschetta 9", "BURGERS", "Boathouse Burger  $15.95", "Half pound, bacon, cheddar,", "fried onions", "SANDWICHES", "Reuben – corned beef, kraut, Swiss $14", "Call 262-555-1212", "Lake Perch  Market Price"]), ["[Appetizers] Cheese Curds|$10.95|White cheddar, ranch", "Bruschetta|$9|", "[Burgers] Boathouse Burger|$15.95|Half pound, bacon, cheddar, fried onions", "[Sandwiches] Reuben|$14|corned beef, kraut, Swiss", "Lake Perch|Market Price|"]);
check("text: name, price, description", M.parseLines(["Pasta", "Lasagna", "$18.00", "Beef, ricotta, mozzarella", "Penne Vodka", "$16.00", "Tomato cream, basil, parmesan", "Desserts", "Tiramisu", "$8.00"]), ["[Pasta] Lasagna|$18.00|Beef, ricotta, mozzarella", "Penne Vodka|$16.00|Tomato cream, basil, parmesan", "[Desserts] Tiramisu|$8.00|"]);
check("text: name, description, price", M.parseLines(["SALADS","COBB SALAD","Bacon, egg, avocado","$14","HOUSE SALAD","Greens, cucumber","$8","SOUPS","CLAM CHOWDER","New England style","$7"]), ["[Salads] Cobb Salad|$14|Bacon, egg, avocado ;; House Salad|$8|Greens, cucumber","[Soups] Clam Chowder|$7|New England style"]);
check("text: price after description", M.parseLines(["MAINS", "RIBEYE", "topped with herb butter and served with fries 42", "WALLEYE", "pan fried, lemon, capers 28"]), ["[Mains] Ribeye|$42|topped with herb butter and served with fries", "Walleye|$28|pan fried, lemon, capers"]);

// A photographed two-column menu: every price is its own box at the right of its column.
const box = (t, x, y, w = t.length * 0.011) => ({ t, x, y, w, h: 0.015 }); const L = [], col = (x, y, rows) => rows.forEach(([n, p, d], i) => { L.push(box(n, x, y + i * 0.05)); if (p) L.push(box(p, x + 0.36, y + i * 0.05, 0.03)); if (d) L.push(box(d, x, y + 0.02 + i * 0.05)); });
L.push(box("LAKESIDE GRILL AND SUPPER CLUB", 0.33, 0.03)); 
col(0.05, 0.1, [["STARTERS"], ["Onion Rings", "8", "beer batter, ranch"], ["Nachos", "13", "beef, cheese, salsa"], ["Calamari", "14", "lemon aioli"], ["BURGERS"], ["Classic Burger", "13", "lettuce, tomato, onion"], ["Bacon Burger", "15", "cheddar, bacon"]]);
col(0.54, 0.1, [["STEAKS"], ["Filet Mignon", "44", "eight ounces, butter"], ["Sirloin", "29", "ten ounces, mushrooms"], ["SEAFOOD"], ["Friday Fish Fry", "18", "cod, slaw, rye bread"], ["Salmon", "27", "dill sauce, rice"], ["Scallops", "34", "seared, risotto"]]);
check("photographed two-column menu", M.parseLines(M.linesFromBoxes(L)), ["[Starters] Onion Rings|$8|beer batter, ranch ;; Nachos|$13|beef, cheese, salsa ;; Calamari|$14|lemon aioli", "[Burgers] Classic Burger|$13|lettuce, tomato, onion", "[Steaks] Filet Mignon|$44|eight ounces, butter ;; Sirloin|$29|", "[Seafood] Friday Fish Fry|$18|cod, slaw, rye bread ;; Salmon|$27|"]);
const one = []; [["PIZZA"], ["Margherita", "14"], ["Pepperoni", "15"], ["Sausage", "15"], ["Veggie", "14"], ["PASTA"], ["Lasagna", "16"], ["Alfredo", "15"], ["Ravioli", "17"], ["Gnocchi", "18"]].forEach(([n, p], i) => { one.push(box(n, 0.1, 0.1 + i * 0.04)); if (p) one.push(box(p, 0.85, 0.1 + i * 0.04 + 0.002, 0.03)); });
check("photographed one-column menu", M.parseLines(M.linesFromBoxes(one)), ["[Pizza] Margherita|$14| ;; Pepperoni|$15| ;; Sausage|$15| ;; Veggie|$14|", "[Pasta] Lasagna|$16|"]);

for (const [n, w] of [["Al's Smokehouse Burger", "Hamburger"], ["Taco Salad", "Salad"], ["Steak Quesadilla", "Quesadilla"], ["Friday Fish Fry", "Fried fish"], ["Crème Brûlée", "Crème brûlée"], ["Spaghetti & Meatballs", "Spaghetti and meatballs"], ["Chicken Parmesan Sandwich", "Chicken parmesan"], ["The Big Kahuna", ""], ["12 oz Ribeye", "Steak"], ["Salmon with Asparagus", ""], ["Wisconsin Cheese Curds", "Fried cheese"], ["Brandy Old Fashioned", "Old fashioned (cocktail)"]]) if (M.generic(n, "") !== w) { bad++; console.log("FAIL generic", n, "->", M.generic(n, "")); }
await b.close(); server.close(); console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
