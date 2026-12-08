{
  // "lines of writing" dash texture, as on the home page
  const draw = (svg, seed) => {
    const W = svg.clientWidth, H = svg.clientHeight;
    if (!W || !H) return;
    let s = seed, out = '';
    const r = () => (s = s * 16807 % 2147483647) / 2147483647;
    for (let y = 18; y < H; y += 26) {
      let x = -r() * 60;
      while (x < W) {
        const w = 14 + r() * 70;
        out += '<rect x="'+x.toFixed(1)+'" y="'+y+'" width="'+w.toFixed(1)+'" height="3" rx="1.5" fill="#fff" opacity="'+(0.08 + r() * 0.14).toFixed(2)+'"/>';
        x += w + 8 + r() * 26;
      }
    }
    svg.innerHTML = out;
  };
  const svgs = [...document.querySelectorAll('svg.dashes')];
  new ResizeObserver(() => svgs.forEach((svg, i) => draw(svg, 7 + i * 4))).observe(document.body);

  // point the download button at the newest release
  fetch('https://api.github.com/repos/dhanson-wp/notchpress/releases/latest', { headers: { Accept: 'application/vnd.github+json' } })
    .then(r => r.ok ? r.json() : null)
    .then(rel => {
      if (!rel || !Array.isArray(rel.assets)) return;
      const dmg = rel.assets.find(a => /\.dmg$/i.test(a.name));
      if (!dmg || !/^https:\/\/github\.com\//.test(dmg.browser_download_url)) return;
      document.querySelectorAll('a.dl').forEach(a => { a.href = dmg.browser_download_url; });
      const v = String(rel.tag_name || '').replace(/^v/, '');
      const ver = document.querySelector('.ver');
      if (v && ver) ver.textContent = 'Latest: version ' + v + '.';
    })
    .catch(() => {});
}
