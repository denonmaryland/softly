// Colour ASCII, using brightness ramps as in three.js AsciiEffect and
// TheZoraiz/ascii-image-converter. Only the offscreen sampler sees the art.
(() => {
  const scene = document.querySelector('.scenery');
  const canvas = document.createElement('canvas');
  const ctx = canvas.getContext('2d');
  if (!ctx) return;
  canvas.className = 'ascii';
  scene.append(canvas);
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  const pointer = {x:0, y:0, time:-10};
  const clamp = v => Math.min(1, Math.max(0, v));
  const hash = (x,y) => ((Math.imul(x,73856093) ^ Math.imul(y,19349663)) >>> 0) % 997 / 997;
  const art = new Image();
  let night, w, h, cells, frame, last = -100, visible = true;

  function sample() {
    if (!art.complete || !art.naturalWidth) return;
    w = scene.clientWidth;
    h = scene.clientHeight;
    if (!w || !h) return;
    const font = Math.max(w<600 ? 9 : 11, Math.ceil(Math.sqrt(w*h/14500)));
    const dx = font*.58, dy = font*.84;
    const cols = Math.ceil(w/dx), rows = Math.ceil(h/dy);
    // Preserve both slopes on phones. Compensate for tall monospace glyphs.
    const width = Math.max(w, h*.94);
    const grid = document.createElement('canvas');
    grid.width = cols;
    grid.height = rows;
    const sampler = grid.getContext('2d');
    sampler.imageSmoothingQuality = 'high';
    sampler.drawImage(art,(w-width)*.78/dx,0,width/dx,rows);
    const data = sampler.getImageData(0,0,cols,rows).data;
    const ratio = Math.min(devicePixelRatio,2,Math.sqrt(3600000/(w*h)));
    canvas.width = Math.round(w*ratio);
    canvas.height = Math.round(h*ratio);
    ctx.scale(ratio,ratio);
    ctx.textBaseline = 'middle';
    ctx.textAlign = 'center';
    ctx.font = 'bold '+font+'px monospace';
    cells = [];
    for(let row=0;row<rows;row++) {
      for(let col=0;col<cols;col++) {
        const i = (row*cols+col)*4;
        const r=data[i], g=data[i+1], b=data[i+2];
        const x=(col+.5)*dx, y=(row+.5)*dy;
        const v=y/h, u=x/w, seed=hash(col,row);
        const light = (.299*r+.587*g+.114*b)/255;
        const sky = v < .58 + .12*hash(row+97,col) && b>r && b>g && (night ? light<.33 : r>123 && g-r>15);
        const edge = clamp((Math.abs(u-.5)-.26)*5);
        const openness = clamp((v-.43)*6 + edge);
        const field = g>b && v>.51;
        const ramp = sky ? '  .,:~+=x' : field ? '.,:/!vYXW#@' : '.,:;=+xo%#@';
        const density = night ? light*2.2 : (1-light)*1.52;
        const tone = sky ? density*.65 + seed*.26 : density + (seed-.5)*.13;
        const index = Math.round(clamp(tone)*(ramp.length-1));
        const alpha = sky ? .1+.42*openness : .27+.73*openness;
        if(sky && seed>.21+.7*openness) continue;
        // Increase saturation on pale paper and lift shadows on dark paper.
        let rgb;
        if(night) rgb=[r*1.45+28,g*1.45+42,b*1.45+64];
        else if (light>.83 && !sky && !field) rgb=[94,159,204];
        else rgb=[r*1.55-125,g*1.38-95,b*1.48-100];
        const ink = 'rgb('+rgb.map(n=>Math.round(clamp(n/255)*255)).join(',')+')';
        cells.push({x,y,sky,field,seed,ramp,index,ink,alpha});
      }
    }
    draw(performance.now()/1000);
    start();
  }

  function draw(t) {
    ctx.clearRect(0,0,w,h);
    const age=t-pointer.time;
    for (const c of cells) {
      const {x,y,sky,field,seed,ramp,index,alpha,ink}=c;
      const wind=Math.sin(x*.022+y*.035-t*2+Math.sin(y*.038-t));
      const shimmer=Math.sin(seed*25+t*2.5);
      const wave = motion.matches || age>1.8 ? 0 :
        clamp(1-Math.abs(Math.hypot(x-pointer.x,y-pointer.y)-age*155)/55)*(1-age/1.8);
      const shift=Math.round((field ? 1.4 : .55)*wind + .5*shimmer + 3*wave);
      const char=ramp[Math.max(0,Math.min(ramp.length-1,index+shift))];
      if(char===' ') continue;
      ctx.globalAlpha=clamp(alpha*(.91+.09*shimmer)+wave*.55);
      ctx.fillStyle=wave>.55 ? (night?'#fff6aa':'#116987') : ink;
      ctx.fillText(char,x+(sky ? Math.sin(t*.55+y*.02)*6 : wind*(field?1.55:.35)),y+shimmer*.48-wave*4);
    }
    ctx.fillStyle=night?'#fff69d':'#cf871e';
    for(let i=1;i<w/30;i++) {
      const progress=(hash(i,23)+t*(.055+.035*hash(i,2)))%1;
      const x=(hash(i,13)*w+90*progress+12*Math.sin(progress*7+i))%w;
      const y=h*(1-progress*(.26+.32*hash(i,4)));
      ctx.globalAlpha=(.6+.35*Math.sin(t*2+i))*Math.sin(progress*Math.PI);
      ctx.fillText(i%3?'+':'*',x,y);
    }
  }
  function tick(now) {
    frame=0;
    if(now-last>=1000/(w<700?12:15)-1) {
      draw(now/1000);
      last=now;
    }
    start();
  }
  function start() {
    if(visible && !frame && cells && !motion.matches && !document.hidden && !document.querySelector('dialog[open]')) {
      frame=requestAnimationFrame(tick);
    }
  }
  function load() {
    night=document.documentElement.classList.contains('night');
    art.src=night?'moonlight.webp':'meadow.webp';
  }
  function disturb(event) {
    const bounds=scene.getBoundingClientRect();
    pointer.x=event.clientX-bounds.left;
    pointer.y=event.clientY-bounds.top;
    pointer.time=performance.now()/1000;
  }
  const header=document.querySelector('header');
  header.addEventListener('pointermove',disturb,{passive:true});
  header.addEventListener('pointerdown',disturb,{passive:true});
  motion.addEventListener('change',start);
  document.addEventListener('visibilitychange',start);
  document.querySelectorAll('dialog').forEach(dialog=>dialog.addEventListener('close',start));
  new MutationObserver(load).observe(document.documentElement,{attributes:true,attributeFilter:['class']});
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    start();
  }).observe(scene);
  new ResizeObserver(sample).observe(scene);
  art.onload=sample;
  load();
})();
