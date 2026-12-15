// CO-Ride landing · nav state, scroll reveals, 3D phone tilt and the
// scroll-driven frame sequence (the "video", scrubbed frame by frame).

document.documentElement.classList.add('js');

const nav = document.getElementById('nav');
const heroPhone = document.getElementById('heroPhone');
const scrub = document.querySelector('.scrub');
const frames = Array.from(document.querySelectorAll('#screenStack .frame'));
const indexItems = Array.from(document.querySelectorAll('#frameIndex li'));

const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

function onScroll() {
  nav.classList.toggle('scrolled', window.scrollY > 24);
  updateScrub();
}

function clamp(v, min, max) {
  return Math.max(min, Math.min(max, v));
}

function updateScrub() {
  if (!scrub || frames.length === 0) return;
  const rect = scrub.getBoundingClientRect();
  const total = rect.height - window.innerHeight;
  const progress = clamp(-rect.top / Math.max(1, total), 0, 1);
  const index = Math.min(frames.length - 1, Math.floor(progress * frames.length));
  frames.forEach((frame, i) => frame.classList.toggle('on', i === index));
  indexItems.forEach((item, i) => item.classList.toggle('on', i === index));
}

// One-by-one: every child of a [data-stagger] group becomes its own reveal
// with an increasing delay, so a row animates in sequence.
document.querySelectorAll('[data-stagger]').forEach((group) => {
  [...group.children].forEach((child, i) => {
    child.classList.add('reveal');
    child.style.setProperty('--i', String(i));
  });
});

// Scroll reveals.
const revealObserver = new IntersectionObserver(
  (entries) => {
    for (const entry of entries) {
      if (entry.isIntersecting) {
        entry.target.classList.add('in');
        revealObserver.unobserve(entry.target);
      }
    }
  },
  { threshold: 0.14 },
);
document.querySelectorAll('.reveal').forEach((el) => revealObserver.observe(el));

// Subtle 3D tilt on the hero phone (pointer devices only).
if (heroPhone && !reducedMotion) {
  const stage = heroPhone.closest('.hero-stage');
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
document.getElementById('year').textContent = new Date().getFullYear();
onScroll();
