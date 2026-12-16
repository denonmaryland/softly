// Sample the painted scenery once per layout, then animate only the glyphs.
// The CSS background stays in place while a new theme loads.
(() => {
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  const scenes = [...document.querySelectorAll('.scenery, .stage, #download')];
  const art = new Image();
  const layers = new Map();
  const pointer = {x: -1000, y: -1000, time: -10};
  const clamp = v => Math.min(1, Math.max(0, v));
  const hash = (x, y) => ((Math.imul(x, 73856093) ^ Math.imul(y, 19349663)) >>> 0) % 997 / 997;
  let night, frame, last = -1;

  function sample(scene) {
    if (!art.complete || !art.naturalWidth || !layers.get(scene).visible) return;
    const layer = layers.get(scene);
    const {canvas, ctx} = layer;
    const w = scene.clientWidth, h = scene.clientHeight;
    if (!w || !h) return;
    const hero = scene === scenes[0];
    const size = Math.max(hero ? (w < 600 ? 9 : 11) : 9, Math.ceil(Math.sqrt(w*h / 13200)));
    const dx = size * .61, dy = size * .89;
    const cols = Math.ceil(w / dx), rows = Math.ceil(h / dy);
    // Match the hero's responsive crop and the two cover backgrounds.
    let width = w, height = h, left = 0, top = 0;
    if (!hero) {
      const scale = Math.max(w / art.width, h / art.height);
      width = art.width * scale;
      height = art.height * scale;
      left = (w - width) / 2;
      top = (h - height) * (scene.id === 'download' ? .47 : .5);
    } else if (matchMedia('(max-width:540px)').matches) {
      width = w * 2.1;
      left = (w - width) * .6;
    } else if (matchMedia('(max-aspect-ratio:13/10)').matches) {
      width = Math.max(w, window.innerHeight * 1.35);
      left = (w - width) / 2;
    } else if (matchMedia('(min-aspect-ratio:21/10)').matches) {
      height = h * 1.15;
      top = (h - height) * .3;
    }
    const grid = document.createElement('canvas');
    grid.width = cols;
    grid.height = rows;
    const sampler = grid.getContext('2d');
    sampler.imageSmoothingQuality = 'high';
    sampler.drawImage(art, left/dx, top/dy, width/dx, height/dy);
    const pixels = sampler.getImageData(0, 0, cols, rows).data;
    const ratio = Math.min(devicePixelRatio, w < 700 ? 1.5 : 2, Math.sqrt(3500000 / (w*h)));
    canvas.width = Math.round(w * ratio);
    canvas.height = Math.round(h * ratio);
    ctx.scale(ratio, ratio);
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = 'bold ' + size + 'px monospace';
    const cells = [];
    for (let row = 0; row < rows; row++) {
      for (let col = 0; col < cols; col++) {
        const i = (row*cols + col)*4;
        const r = pixels[i], g = pixels[i+1], b = pixels[i+2];
        const x = (col+.5)*dx, y = (row+.5)*dy;
        const u = (x-left)/width, v = (y-top)/height;
        const lum = (.25*r + .65*g + .1*b)/255;
        const seed = hash(col, row);
        const horizon = .62 - .3 * Math.abs(u-.5);
        const haze = clamp((horizon - v + .065) / .13);
        const sky = hash(row+31,col) < haze && b > r && b > g;
        const edge = clamp(Math.abs(x/w-.5)*3.2-.45 + (y/h-.42)*1.9);
        const strength = sky ? .12 + .36*edge : (.5 + .48*edge) * (night ? 1 - .56*haze : 1);
        if (sky && seed > .18 + .45*edge) continue;
        const grass = v > .56 && g > b;
        const flower = r > b*1.4 && r > g*1.12;
        const alphabet = sky ? '...,:~+*' : flower ? '*+@' : grass ? '.,:/|vXW#@' : '.,:;=+x%#@';
        const density = sky ? seed**3 : night ? lum*1.9 : 1-lum;
        const index = Math.floor(clamp(density + (seed-.5)*.36)*(alphabet.length-1));
        const light = night || (seed > .5 && !sky);
        const color = light ? [r+125,g+116,b+92] : [r*.32,g*.42,b*.53];
        const ink = color.map(c=>Math.min(255, Math.round(c)));
        ctx.fillStyle = 'rgba('+r+','+g+','+b+','+(strength*.62)+')';
        ctx.fillRect(x-dx/2,y-dy/2,dx+.25,dy+.25);
        cells.push({x,y,sky,grass,seed,alphabet,index,ink:'rgb('+ink+')',strength});
      }
    }
    layer.cells = cells;
    layer.w = w;
    layer.h = h;
    // Preserve the sampled colour tiles under the moving character layer.
    layer.base = document.createElement('canvas');
    layer.base.width = canvas.width;
    layer.base.height = canvas.height;
    layer.base.getContext('2d').drawImage(canvas,0,0);
    draw(layer, performance.now()/1000);
  }

  function draw(layer, t) {
    const {ctx, cells, w, h, base} = layer;
    ctx.globalAlpha = 1;
    ctx.clearRect(0,0,w,h);
    ctx.drawImage(base,0,0,w,h);
    const ripple = !motion.matches && t - pointer.time < 1.8 && layer === layers.get(scenes[0]);
    for (const c of cells) {
      const {x,y,sky,grass,seed,alphabet,index} = c;
      const breeze = Math.sin(x*.023 + y*.045 - t*2.2 + 1.6*Math.sin(y*.035-t));
      const shimmer = Math.sin(seed*35 + t*2.7);
      const swell = Math.sin(x*.012 + y*.03 - t*1.3);
      const wave = ripple ? clamp(1-Math.abs(Math.hypot(x-pointer.x,y-pointer.y)-(t-pointer.time)*155)/58)*(1-(t-pointer.time)/1.8) : 0;
      const offset = Math.round((grass ? 1.5 : .9)*breeze + .65*shimmer + 4*wave);
      const char = alphabet[Math.max(0, Math.min(alphabet.length-1, index+offset))];
      ctx.globalAlpha = clamp(c.strength*(sky ? .46+.32*swell+.21*shimmer : .68+.16*breeze+.1*shimmer)+wave*.55);
      ctx.fillStyle = wave > .45 ? '#fffee1' : c.ink;
      ctx.fillText(char,x + (sky ? Math.sin(t*.6+y*.01)*7 : breeze*(grass ? 2.3 : .7)),y + (sky ? 2*swell : .65*shimmer) - 4*wave);
    }
    // Loose seeds by day and fireflies at night rise out of the meadow.
    ctx.fillStyle = night ? '#fff59c' : '#ffffed';
    for (let i=1; i<=Math.ceil(w/27); i++) {
      const seed = hash(i,23);
      const age = (seed + t*(.055+.035*hash(i,2))) % 1;
      const x = (hash(i,13)*w + 90*age + 12*Math.sin(age*7+i)) % w;
      const y = h*(1-age*(.26+.32*hash(i,4)));
      ctx.globalAlpha = (.6+.35*Math.sin(t*2+i))*Math.sin(age*Math.PI);
      ctx.fillText(i%3 ? '+' : '*',x,y);
    }
  }

  function tick(now) {
    frame = 0;
    if (now - last >= 1000/(innerWidth < 700 ? 12 : 15) - 1) {
      for (const layer of layers.values()) {
        if (layer.visible && layer.cells) draw(layer, now/1000);
      }
      last = now;
    }
    start();
  }
  function start() {
    if (!frame && !motion.matches && [...layers.values()].some(l => l.visible && l.cells)) {
      frame = requestAnimationFrame(tick);
    }
  }

  function load() {
    night = document.documentElement.classList.contains('night');
    art.src = night ? 'moonlight.webp' : 'meadow.webp';
  }
  art.onload = () => { scenes.forEach(sample); start(); };
  const observer = new IntersectionObserver(entries => {
    for (const entry of entries) {
      const layer = layers.get(entry.target);
      layer.visible = entry.isIntersecting;
      if (layer.visible) sample(entry.target);
    }
    start();
  });
  const resize = new ResizeObserver(entries => entries.forEach(entry => sample(entry.target)));
  for (const scene of scenes) {
    const canvas = document.createElement('canvas');
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    canvas.className = 'ascii';
    canvas.setAttribute('aria-hidden','true');
    scene.prepend(canvas);
    layers.set(scene,{canvas, ctx});
    observer.observe(scene);
    resize.observe(scene);
  }
  function disturb(event) {
    const bounds = scenes[0].getBoundingClientRect();
    pointer.x = event.clientX - bounds.left;
    pointer.y = event.clientY - bounds.top;
    pointer.time = performance.now()/1000;
  }
  const header = document.querySelector('header');
  header.addEventListener('pointermove', disturb, {passive:true});
  header.addEventListener('pointerdown', disturb, {passive:true});
  motion.addEventListener('change', start);
  new MutationObserver(load).observe(document.documentElement, {attributes:true, attributeFilter:['class']});
  load();
})();
