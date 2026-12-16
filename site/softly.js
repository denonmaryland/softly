const $ = selector => document.querySelector(selector);
const reduced = matchMedia('(prefers-reduced-motion: reduce)');

function setNight(night) {
  document.documentElement.classList.toggle('night', night);
  $('#theme use').setAttribute('href', night ? '#sun' : '#moon');
  $('#theme').setAttribute('aria-label', night ? 'Switch to day' : 'Switch to night');
  $('meta[name="theme-color"]').content = night ? '#05123c' : '#a7d7ff';
}
setNight(document.documentElement.classList.contains('night'));
$('#theme').onclick = () => {
  const night = !document.documentElement.classList.contains('night');
  setNight(night);
  try { localStorage.setItem('softly-night', String(night)); } catch {}
};

// An illustrative recording pill. The site never accesses the microphone.
const samples = [
  ['Notes', $('#sample').textContent],
  ['Messages', 'I’m on my way! Can you save me a seat by the window?'],
  ['Mail', 'Thanks for the feedback. I’ll send the new draft by Friday.']
];
for (let i = 0; i < 19; i++) {
  const bar = document.createElement('i');
  bar.style.height = 6 + 21 * Math.sin(Math.PI * i/18) * (.6 + .4 * Math.cos(i*1.7)) + 'px';
  bar.style.animationDuration = (.48 + .26 * Math.sin(2*i)) + 's';
  bar.style.animationDelay = -i * .13 + 's';
  $('#bars').append(bar);
}
// Preview the eleven app palettes without changing any desktop settings.
const styles = [
    ["Midnight", "12151c", "e6e8ee", "4c8dff"], ["Graphite", "1c1d20", "ededed", "d9dce3"],
    ["Ember", "1f1612", "f5e7dd", "ff7a3d"], ["Forest", "101a14", "dcebe0", "4ade80"],
    ["Lagoon", "0d1a20", "dcf1f5", "2dd4bf"], ["Rose", "1f1318", "f7e4eb", "ff5c8a"],
    ["Violet", "19112b", "efe6ff", "b57bff"], ["Brass", "18150e", "f2ead5", "f2c14e"],
    ["Paper", "f3efe6", "2b2722", "e0703a"], ["Frost", "edf1f6", "1d2633", "2f7cf6"],
    ["Blush", "f7eaec", "3b242a", "e04f78"]
  ];
let palette = 0;
let labelTimer;
$('.pill').onclick = () => {
  const pill = $('.pill');
  palette = (palette + 1) % styles.length;
  const [name, face, type, glow] = styles[palette];
  pill.style.setProperty('--face', '#' + face);
  pill.style.setProperty('--type', '#' + type);
  pill.style.setProperty('--glow', '#' + glow);
  $('#style-name').textContent = name + ' · ' + (palette + 1) + ' of ' + styles.length;
  pill.classList.add('show-label');
  clearTimeout(labelTimer);
  labelTimer = setTimeout(() => pill.classList.remove('show-label'), 1200);
};
let second = 3;
let example = 0;
let paused = reduced.matches;
let visible = true;
let timer;
function updatePreview() {
  clearInterval(timer);
  $('.preview').classList.toggle('paused', paused || !visible);
  $('#motion').setAttribute('aria-label', paused ? 'Play examples' : 'Pause examples');
  $('#motion use').setAttribute('href', paused ? '#play' : '#pause');
  if (paused || !visible) return;
  timer = setInterval(() => {
    second = (second + 1) % 7;
    if (!second) {
      example = (example + 1) % samples.length;
      $('#app').textContent = samples[example][0];
      $('#sample').textContent = samples[example][1];
      if (!reduced.matches) $('.message').animate([{opacity:.2}, {opacity:1}], 310);
    }
    $('#timer').textContent = '0:0' + second;
  }, 1000);
}
$('#motion').onclick = () => { paused = !paused; updatePreview(); };
new IntersectionObserver(([entry]) => { visible = entry.isIntersecting; updatePreview(); }).observe($('.preview'));
reduced.onchange = () => { paused = reduced.matches; updatePreview(); };

function choices(selector, change) {
  const buttons = [...document.querySelectorAll(selector + ' button')];
  function select(index) {
    buttons.forEach((b,i) => b.setAttribute('aria-pressed', i === index));
    change(index);
  }
  buttons.forEach((b,i) => b.onclick = () => select(i));
  return select;
}

const examples = [
  [$('#spoken').textContent, $('#written').textContent],
  ['Let’s go on Tuesday. Scratch that. Let’s go on Wednesday.', 'Let’s go on Wednesday.'],
  ['Open cloud code in the project folder.', 'Open Claude Code in the project folder.']
];
let playback;
let selected = 0;
function play(i) {
  selected = i;
  clearInterval(playback);
  const [said, typed] = examples[i];
  const words = said.split(' ');
  $('#spoken').textContent = said;
  $('#written').textContent = typed;
  if (reduced.matches) return;
  let count = 1;
  $('#spoken').textContent = words[0];
  $('#written').textContent = '…';
  playback = setInterval(() => {
    if (count < words.length) {
      $('#spoken').textContent = words.slice(0, ++count).join(' ');
    } else {
      clearInterval(playback);
      $('#written').textContent = typed;
      $('#written').animate([{opacity:.1, transform:'translateY(4px)'}, {opacity:1, transform:'none'}], 250);
    }
  }, 275);
}
const chooseExample = choices('.choices', play);
const info = $('#info');
function showInfo(hash) {
  const panels = [...info.querySelectorAll(':scope > section')];
  const panel = panels.find(item => '#' + item.id === hash);
  if (!panel) return;
  panels.forEach(item => item.hidden = item !== panel);
  info.setAttribute('aria-label', panel.querySelector('h2').textContent);
  info.showModal();
  info.scrollTop = 0;
}
document.querySelectorAll('#sections a, #try').forEach(link => {
  link.setAttribute('aria-haspopup', 'dialog');
  link.onclick = event => {
    event.preventDefault();
    if (menu.getAttribute('aria-expanded') === 'true') {
      toggleMenu(false);
      menu.focus();
    }
    showInfo(link.hash);
    if (link.id === 'try') chooseExample(0);
  };
});
info.onclick = event => {
  const rect = info.getBoundingClientRect();
  if (event.target === info && (event.clientX < rect.left || event.clientX > rect.right ||
      event.clientY < rect.top || event.clientY > rect.bottom)) info.close();
};
info.onclose = () => {
  clearInterval(playback);
  $('#spoken').textContent = examples[selected][0];
  $('#written').textContent = examples[selected][1];
};
$('.choices').addEventListener('click', event => {
  if (event.target.closest('button') && matchMedia('(max-width:850px)').matches) {
    $('.stage').scrollIntoView({block:'nearest'});
  }
});
$('#replay').onclick = () => play(selected);
function syncReplay() { $('#replay').style.display = reduced.matches ? 'none' : ''; }
syncReplay();
reduced.addEventListener('change', syncReplay);

// Warm Balanced transcriptions, medians of five. Not browser timings.
const timings = [[122,48], [201,140], [178,128], [366,306]];
choices('.clips', i => {
  const [before, after] = timings[i];
  $('#before').textContent = before + ' ms';
  $('#after').textContent = after + ' ms';
  $('.fast').style.width = 100 * after / before + '%';
});
$('#rate').oninput = event => {
  const monthly = Number(event.target.value);
  $('#cost').value = '$' + monthly;
  $('#savings').value = '$' + monthly * 12;
  event.target.setAttribute('aria-valuetext', monthly + ' dollars per month');
};
const downloads = $('#downloads');
const platform = choices('.platforms', index => {
  downloads.querySelectorAll('section').forEach((section,i) => section.hidden = i !== index);
});
const os = navigator.userAgentData?.platform || navigator.platform;
if (/Win/i.test(os)) platform(1);
else if (/Linux/i.test(os) && !/Android/i.test(navigator.userAgent)) platform(2);
document.querySelectorAll('[data-download]').forEach(link => {
  link.setAttribute('aria-haspopup','dialog');
  link.onclick = event => {
    if (!downloads.showModal) return;
    event.preventDefault();
    downloads.showModal();
    downloads.scrollTop = 0;
  };
});
downloads.onclick = event => {
  const rect = downloads.getBoundingClientRect();
  if (event.target === downloads && (event.clientX < rect.left || event.clientX > rect.right ||
      event.clientY < rect.top || event.clientY > rect.bottom)) downloads.close();
};
$('#share').onclick = async () => {
  const url = $('link[rel=canonical]').href;
  try {
    await navigator.clipboard.writeText(url);
    $('#share').textContent = 'Copied!';
    setTimeout(() => $('#share').textContent = 'Copy link', 2000);
  } catch { window.prompt('Copy this link to share Softly', url); }
};

// Keep section links accessible on smaller displays.
const menu = $('#menu');
function toggleMenu(open) {
  menu.setAttribute('aria-expanded', String(open));
  $('#sections').classList.toggle('open', open);
}
menu.onclick = () => {
  const open = menu.getAttribute('aria-expanded') !== 'true';
  toggleMenu(open);
  if (open) $('#sections a').focus({preventScroll:true});
};
document.addEventListener('click', event => {
  if (!menu.contains(event.target)) toggleMenu(false);
});
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && menu.getAttribute('aria-expanded') === 'true') {
    toggleMenu(false);
    menu.focus();
  }
});
document.addEventListener('focusin', event => {
  if (!event.target.closest('nav')) toggleMenu(false);
});

// Old section bookmarks should land on the hero, even after a refresh.
if ([...info.querySelectorAll(':scope > section')].some(panel => location.hash === '#' + panel.id)) {
  history.replaceState(history.state, '', location.pathname + location.search);
}
