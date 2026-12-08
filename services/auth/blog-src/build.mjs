#!/usr/bin/env node
// Builds the NotchPress blog from blog-src/posts/*.md into the Space root:
//   blog/index.html, blog/<slug>/index.html, blog/feed.xml
// and refreshes the "From the blog" band and nav link in index.html.
//
//   node blog-src/build.mjs            (from services/auth)
//   node blog-src/build.mjs --preview  links point at index.html files, for
//                                      viewing the output without a web server
//
// Posts are Markdown with front matter (title, date, tag, summary, optional
// version and slug). The file name is YYYY-MM-DD-slug.md. No dependencies.

import { readFileSync, writeFileSync, mkdirSync, readdirSync, rmSync, existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const SITE = "https://notchpress.space.fast";
const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, "..");
const preview = process.argv.includes("--preview");
const DMG = "https://github.com/dhanson-wp/notchpress/releases/download/v0.5.0/NotchPress-0.5.0.dmg";

// ---------- posts ----------
const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

function parse(file) {
  const raw = readFileSync(join(here, "posts", file), "utf8");
  const m = raw.match(/^---\n([\s\S]*?)\n---\n([\s\S]*)$/);
  if (!m) throw new Error(file + ": missing front matter");
  const meta = {};
  for (const line of m[1].split("\n")) {
    const kv = line.match(/^(\w+):\s*(.*)$/);
    if (kv) meta[kv[1]] = kv[2].replace(/^"(.*)"$/, "$1");
  }
  const fm = file.match(/^(\d{4}-\d{2}-\d{2})-(.+)\.md$/);
  if (!fm) throw new Error(file + ": name it YYYY-MM-DD-slug.md");
  for (const k of ["title", "summary", "tag"]) if (!meta[k]) throw new Error(file + ": missing " + k);
  return { ...meta, date: meta.date || fm[1], slug: meta.slug || fm[2], body: m[2] };
}

// small Markdown: headings, paragraphs, lists, blockquotes, images, links,
// bold, italic, code, and raw HTML inline (<kbd> and the like)
function inline(s, rootPath) {
  const codes = [];
  s = s.replace(/`([^`]+)`/g, (_, c) => { codes.push("<code>" + esc(c) + "</code>"); return "\u0000" + (codes.length - 1) + "\u0000"; });
  if (preview) s = s.replace(/\{root\}(?=[)#])/g, rootPath + "index.html");
  s = s.replace(/\{root\}/g, rootPath);
  s = s.replace(/!\[([^\]]*)\]\(([^)\s]+)\)/g, (_, alt, src) => '<img src="' + src + '" alt="' + esc(alt) + '" loading="lazy">');
  s = s.replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, (_, t, href) => '<a href="' + href + '">' + t + "</a>");
  s = s.replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>");
  s = s.replace(/(^|[\s(])\*([^*\s][^*]*)\*/g, "$1<em>$2</em>");
  return s.replace(/\u0000(\d+)\u0000/g, (_, i) => codes[+i]);
}

function markdown(md, rootPath) {
  const out = [];
  const blocks = md.trim().split(/\n\s*\n/);
  for (const b of blocks) {
    const lines = b.split("\n");
    const h = b.match(/^(#{2,3}) (.+)$/);
    if (h && lines.length === 1) {
      const id = h[2].toLowerCase().replace(/<[^>]+>/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
      out.push("<h" + h[1].length + ' id="' + id + '">' + inline(h[2], rootPath) + "</h" + h[1].length + ">");
    } else if (lines.every((l) => /^- /.test(l))) {
      out.push("<ul>" + lines.map((l) => "<li>" + inline(l.slice(2), rootPath) + "</li>").join("") + "</ul>");
    } else if (lines.every((l) => /^\d+\. /.test(l))) {
      out.push("<ol>" + lines.map((l) => "<li>" + inline(l.replace(/^\d+\. /, ""), rootPath) + "</li>").join("") + "</ol>");
    } else if (lines.every((l) => /^>/.test(l))) {
      const text = lines.map((l) => l.replace(/^> ?/, "")).join(" ");
      const tip = text.match(/^\*\*(Tip|Note):\*\*\s*(.*)$/);
      out.push(tip
        ? '<aside class="tip"><b>' + tip[1] + "</b><p>" + inline(tip[2], rootPath) + "</p></aside>"
        : "<blockquote><p>" + inline(text, rootPath) + "</p></blockquote>");
    } else if (/^!\[[^\]]*\]\([^)]+\)$/.test(b.trim())) {
      out.push('<figure class="pic">' + inline(b.trim(), rootPath) + "</figure>");
    } else {
      out.push("<p>" + inline(lines.join(" "), rootPath) + "</p>");
    }
  }
  return out.join("\n");
}

const posts = readdirSync(join(here, "posts"))
  .filter((f) => f.endsWith(".md"))
  .map(parse)
  .sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0));

const nice = (d) => new Date(d + "T12:00:00Z").toLocaleDateString("en-US", { year: "numeric", month: "long", day: "numeric", timeZone: "UTC" });
const dir = (p) => (preview ? p + "index.html" : p); // "" -> home, "blog/" -> blog index
const postHref = (rootPath, p) => rootPath + dir("blog/" + p.slug + "/");

// ---------- shared page parts ----------
const css = readFileSync(join(here, "blog.css"), "utf8");

function head({ title, description, url, rootPath, type = "website" }) {
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)}</title>
<meta name="description" content="${esc(description)}">
<meta property="og:title" content="${esc(title)}">
<meta property="og:description" content="${esc(description)}">
<meta property="og:type" content="${type}">
<meta property="og:url" content="${SITE}${url}">
<meta property="og:image" content="${SITE}/assets/og.jpg">
<meta name="twitter:card" content="summary_large_image">
<link rel="canonical" href="${SITE}${url}">
<link rel="alternate" type="application/atom+xml" title="NotchPress blog" href="${SITE}/blog/feed.xml">
<link rel="icon" type="image/svg+xml" href="${rootPath}assets/icon.svg">
<link rel="icon" type="image/png" href="${rootPath}assets/favicon-64.png">
<link rel="apple-touch-icon" href="${rootPath}assets/apple-touch-icon.png">
<style>
${css}</style>
</head>
<body>
`;
}

function hero(rootPath, inner) {
  return `<header class="hero band">
  <svg class="dashes" aria-hidden="true"></svg>
  <div class="notch" aria-hidden="true"></div>
  <nav class="nav" aria-label="Main">
    <a class="brand" href="${rootPath}${dir("")}"><img src="${rootPath}assets/icon-256.png" alt="" width="30" height="30">NotchPress</a>
    <ul>
      <li class="opt"><a href="${rootPath}${dir("")}#features">Features</a></li>
      <li class="opt"><a href="${rootPath}${dir("")}#install">Install</a></li>
      <li><a href="${rootPath}${dir("blog/")}" aria-current="page">Blog</a></li>
      <li><a href="https://github.com/dhanson-wp/notchpress">GitHub</a></li>
    </ul>
  </nav>
  <div class="wrap">
${inner}
  </div>
</header>
`;
}

function tail(rootPath) {
  return `<section class="band close">
  <svg class="dashes" aria-hidden="true"></svg>
  <div class="wrap close-in">
    <div class="brandbig">
      <img src="${rootPath}assets/icon-256.png" alt="NotchPress app icon" width="104" height="104" loading="lazy">
      <div>
        <h2>Try NotchPress.</h2>
        <p>Free and open source, for macOS 14 or later. <span class="ver"></span></p>
      </div>
    </div>
    <div class="btns">
      <a class="btn primary dl" href="${DMG}">
        <svg viewBox="0 0 20 20" aria-hidden="true"><path d="M10 3v10m0 0l-4-4m4 4l4-4M4 16h12" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>
        Download for Mac</a>
      <a class="btn ghost" href="${rootPath}blog/feed.xml">
        <svg viewBox="0 0 20 20" aria-hidden="true"><path d="M4 4a12 12 0 0112 12M4 9a7 7 0 017 7" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/><circle cx="5" cy="15" r="1.6" fill="currentColor"/></svg>
        Subscribe by feed</a>
    </div>
  </div>
</section>
</main>

<footer class="band" style="padding-block:28px">
  <div class="wrap">
    <span>Made by <a href="https://derekhanson.blog">Derek Hanson</a>. Not affiliated with Apple or the WordPress Foundation.</span>
    <ul>
      <li><a href="${rootPath}${dir("blog/")}">Blog</a></li>
      <li><a href="https://github.com/dhanson-wp/notchpress">GitHub</a></li>
      <li><a href="https://github.com/dhanson-wp/notchpress/blob/main/CHANGELOG.md">Changelog</a></li>
      <li><a href="https://github.com/dhanson-wp/notchpress/issues">Report a bug</a></li>
    </ul>
  </div>
</footer>

<script>
${readFileSync(join(here, "blog.js"), "utf8")}</script>
</body>
</html>
`;
}

const chip = (p) => `<span class="chip">${esc(p.tag)}</span>`;
const meta = (p) => `<p class="when">${chip(p)}<time datetime="${p.date}">${nice(p.date)}</time>${p.version ? `<span>Version ${esc(p.version)}</span>` : ""}</p>`;

// ---------- write ----------
const blogDir = join(root, "blog");
if (existsSync(blogDir)) rmSync(blogDir, { recursive: true });
mkdirSync(blogDir, { recursive: true });

// index
{
  const r = "../";
  const list = posts.map((p) => `    <article class="entry">
      ${meta(p)}
      <h2><a href="${postHref(r, p)}">${esc(p.title)}</a></h2>
      <p>${esc(p.summary)}</p>
      <a class="more" href="${postHref(r, p)}" aria-label="Read “${esc(p.title)}”">Read the post <span aria-hidden="true">→</span></a>
    </article>`).join("\n");
  writeFileSync(join(blogDir, "index.html"),
    head({ title: "NotchPress blog", description: "New releases, features, and tips for NotchPress, the WordPress composer in your Mac's notch.", url: "/blog/", rootPath: r }) +
    hero(r, `    <div class="hero-text">
      <h1>The NotchPress blog</h1>
      <p class="lede">New releases, features, and tips for posting to WordPress from your Mac's notch.</p>
    </div>`) +
    `<main>
<section class="band">
  <div class="wrap posts">
${list}
  </div>
</section>
` + tail(r));
}

// posts
posts.forEach((p, i) => {
  const r = "../../";
  const newer = posts[i - 1], older = posts[i + 1];
  const pager = [
    older ? `<a class="prev" href="${postHref(r, older)}"><small>Older</small>${esc(older.title)}</a>` : "<span></span>",
    newer ? `<a class="next" href="${postHref(r, newer)}"><small>Newer</small>${esc(newer.title)}</a>` : "<span></span>",
  ].join("\n      ");
  mkdirSync(join(blogDir, p.slug), { recursive: true });
  writeFileSync(join(blogDir, p.slug, "index.html"),
    head({ title: p.title + " · NotchPress", description: p.summary, url: "/blog/" + p.slug + "/", rootPath: r, type: "article" }) +
    hero(r, `    <div class="hero-text">
      ${meta(p).replace('class="when"', 'class="when on-blue"')}
      <h1 class="post-title">${esc(p.title)}</h1>
      <p class="lede">${esc(p.summary)}</p>
    </div>`) +
    `<main>
<article class="band">
  <div class="prose">
${markdown(p.body, r)}
  </div>
  <nav class="pager" aria-label="More posts">
      ${pager}
  </nav>
  <p class="back"><a href="${r}${dir("blog/")}">← All posts</a></p>
</article>
` + tail(r));
});

// Atom feed
{
  const updated = posts[0].date + "T12:00:00Z";
  const entries = posts.map((p) => `  <entry>
    <title>${esc(p.title)}</title>
    <link href="${SITE}/blog/${p.slug}/"/>
    <id>${SITE}/blog/${p.slug}/</id>
    <published>${p.date}T12:00:00Z</published>
    <updated>${p.date}T12:00:00Z</updated>
    <category term="${esc(p.tag)}"/>
    <summary>${esc(p.summary)}</summary>
    <content type="html">${esc(markdown(p.body, SITE + "/"))}</content>
  </entry>`).join("\n");
  writeFileSync(join(blogDir, "feed.xml"), `<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>NotchPress blog</title>
  <subtitle>New releases, features, and tips for NotchPress.</subtitle>
  <link href="${SITE}/blog/feed.xml" rel="self"/>
  <link href="${SITE}/blog/"/>
  <id>${SITE}/blog/</id>
  <updated>${updated}</updated>
  <author><name>Derek Hanson</name></author>
  <icon>${SITE}/assets/favicon-64.png</icon>
${entries}
</feed>
`);
}

// landing page: "From the blog" band (latest three posts)
{
  const file = join(root, "index.html");
  let html = readFileSync(file, "utf8");
  const cards = posts.slice(0, 3).map((p) => `      <a class="post-card" href="${postHref("", p)}">
        ${meta(p).replace(/<p class="when">/, '<span class="when">').replace(/<\/p>$/, "</span>")}
        <h3>${esc(p.title)}</h3>
        <span class="sum">${esc(p.summary)}</span>
      </a>`).join("\n");
  const band = `<!-- blog:latest (generated by blog-src/build.mjs) -->
<section class="band" id="blog">
  <div class="wrap">
    <div class="head">
      <h2>From the blog.</h2>
      <p class="lede">New releases, features, and tips. <a href="${dir("blog/")}">All posts</a> · <a href="blog/feed.xml">Feed</a></p>
    </div>
    <div class="post-cards">
${cards}
    </div>
  </div>
</section>
<!-- /blog:latest -->`;
  const re = /<!-- blog:latest[\s\S]*?<!-- \/blog:latest -->/;
  if (!re.test(html)) throw new Error("index.html: missing <!-- blog:latest --> markers");
  html = html.replace(re, band);
  html = html.replace(/(<li[^>]*><a href=")(?:blog\/(?:index\.html)?)(">Blog<\/a><\/li>)/g, "$1" + dir("blog/") + "$2");
  writeFileSync(file, html);
}

console.log("Built " + posts.length + " posts" + (preview ? " (preview links)" : "") + ": " + posts.map((p) => p.slug).join(", "));
