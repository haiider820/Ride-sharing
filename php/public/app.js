// Safar landing · nav state, scroll reveals, 3D phone tilt and spotlight.

document.documentElement.classList.add('js');

const nav = document.getElementById('nav');
const heroPhone = document.getElementById('heroPhone');
const progress = document.getElementById('progress');
const heroWord = document.querySelector('.hero-word');
const heroGlow = document.querySelector('.hero-glow');
const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

function onScroll() {
  if (nav) nav.classList.toggle('scrolled', window.scrollY > 24);
  // Bronze reading progress.
  const max = document.documentElement.scrollHeight - window.innerHeight;
  if (progress) {
    const pct = Math.min(100, Math.max(0, (window.scrollY / Math.max(1, max)) * 100));
    progress.style.width = `${pct}%`;
  }
  // Gentle parallax on the hero backdrop (never on the phone: it tilts).
  if (!reducedMotion) {
    if (heroWord) heroWord.style.transform = `translateY(${window.scrollY * 0.18}px)`;
    if (heroGlow) heroGlow.style.transform = `translateY(${window.scrollY * 0.3}px)`;
  }
}

// One-by-one: every child of a [data-stagger] group becomes its own reveal
// with an increasing delay, so a row animates in sequence.
document.querySelectorAll('[data-stagger]').forEach((group) => {
  [...group.children].forEach((child, i) => {
    child.classList.add('reveal');
    child.style.setProperty('--i', String(i));
  });
});

// Scroll reveals. Unlike a one-shot reveal, this toggles with visibility:
// scroll back up and down again and the page animates again.
const revealObserver = new IntersectionObserver(
  (entries) => {
    for (const entry of entries) {
      entry.target.classList.toggle('in', entry.isIntersecting);
    }
  },
  { threshold: 0.14 },
);
document
  .querySelectorAll('.reveal, .reveal-left, .reveal-right, .reveal-scale, .reveal-blur, .reveal-wipe')
  .forEach((el) => revealObserver.observe(el));

// Subtle 3D tilt on the hero phone (pointer devices only).
if (heroPhone && !reducedMotion) {
  const stage = heroPhone.closest('.hero-stage');
  if (stage) {
    stage.addEventListener('pointermove', (event) => {
      const rect = stage.getBoundingClientRect();
      const x = (event.clientX - rect.left) / rect.width - 0.5;
      const y = (event.clientY - rect.top) / rect.height - 0.5;
      heroPhone.style.transform =
        `rotateY(${(-14 + x * 10).toFixed(2)}deg) rotateX(${(6 - y * 8).toFixed(2)}deg) rotateZ(-2deg)`;
    });
    stage.addEventListener('pointerleave', () => {
      heroPhone.style.transform = '';
    });
  }
}

// Spotlight cards: CSS reads the pointer position from custom properties.
document.querySelectorAll('.spotlight').forEach((card) => {
  card.addEventListener('pointermove', (event) => {
    const rect = card.getBoundingClientRect();
    card.style.setProperty('--mx', `${Math.round(event.clientX - rect.left)}px`);
    card.style.setProperty('--my', `${Math.round(event.clientY - rect.top)}px`);
  });
});

window.addEventListener('scroll', onScroll, { passive: true });
window.addEventListener('resize', onScroll);
const year = document.getElementById('year');
if (year) year.textContent = new Date().getFullYear();
onScroll();

// The end-to-end flow player: two tracks (ride share / ride now), each
// auto-advancing through one trip. Any step can be clicked, and it only
// runs while the section is on screen.
const flow = document.getElementById('flow');
if (flow) {
  const allSteps = [...document.querySelectorAll('#flowSteps li')];
  const allScreens = [...document.querySelectorAll('.flow-screen')];
  const tabs = [...document.querySelectorAll('.flow-tab')];
  const bar = document.getElementById('flowProgress');
  const replay = document.getElementById('flowReplay');
  const DURATION = 3000;
  let track = 'share';
  let index = 0;
  let timer = null;

  const steps = () => allSteps.filter((el) => el.dataset.track === track);
  const screens = () => allScreens.filter((el) => el.dataset.track === track);

  function syncTrack() {
    allSteps.forEach((el) => {
      el.style.display = el.dataset.track === track ? '' : 'none';
    });
    tabs.forEach((el) => {
      const on = el.dataset.track === track;
      el.classList.toggle('on', on);
      el.setAttribute('aria-selected', String(on));
    });
  }

  function show(i) {
    index = i;
    // Clear both tracks first: only the active track may have an .on item.
    allSteps.forEach((el) => el.classList.remove('on'));
    allScreens.forEach((el) => el.classList.remove('on'));
    steps().forEach((el, n) => el.classList.toggle('on', n === i));
    screens().forEach((el, n) => el.classList.toggle('on', n === i));
    if (bar) {
      bar.style.transition = 'none';
      bar.style.width = '0%';
      void bar.offsetWidth;
      bar.style.transition = `width ${DURATION}ms linear`;
      bar.style.width = '100%';
    }
  }

  function stop() {
    if (timer) clearInterval(timer);
    timer = null;
  }

  function start(nextTrack) {
    stop();
    if (nextTrack) track = nextTrack;
    syncTrack();
    show(0);
    if (reducedMotion) return;
    timer = setInterval(() => show((index + 1) % steps().length), DURATION);
  }

  tabs.forEach((tab) => tab.addEventListener('click', () => start(tab.dataset.track)));
  const list = document.getElementById('flowSteps');
  if (list) {
    list.addEventListener('click', (event) => {
      const li = event.target.closest('li');
      if (!li || li.dataset.track !== track) return;
      show(steps().indexOf(li));
    });
  }
  if (replay) replay.addEventListener('click', () => start());

  const flowObserver = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) start();
        else stop();
      }
    },
    { threshold: 0.01 },
  );
  flowObserver.observe(flow);
}
