'use strict';
const shop = window.SNOWDESK || {};
const support = /^[\w.+-]+@[\w.-]+\.[a-z]{2,}$/i.test(shop.support || '') ? shop.support : '';
document.querySelectorAll('[data-support]').forEach(el => {
  if (!support) return;
  const a = document.createElement('a');
  a.href = 'mailto:' + support;
  a.textContent = support;
  el.replaceChildren('Email ', a, '.');
});

function checkout(config, origin) {
  if (config.mode !== 'live' || !origin.startsWith('https://')) return null;
  if (config.provider === 'gumroad') {
    const href = config.checkout;
    return typeof href === 'string' && /^https:\/\/[a-z0-9][a-z0-9-]*\.gumroad\.com\/l\/[a-z0-9_-]+$/i.test(href)
      ? href : null;
  }
  if (config.provider === 'direct') return new URL('/transfer.html', origin).href;
  if (config.provider === 'polar') {
    const href = config.checkout;
    // Only a reusable production Checkout Link. Sessions and sandbox links expire or cannot charge.
    return typeof href === 'string' && /^https:\/\/buy\.polar\.sh\/polar_cl_[A-Za-z0-9_-]+$/.test(href) ? href : null;
  }
  if (config.provider !== undefined && config.provider !== 'dodo') return null;
  if (typeof config.product !== 'string' || !/^pdt_[a-zA-Z0-9]+$/.test(config.product)) return null;
  const url = new URL('https://checkout.dodopayments.com/buy/' + config.product);
  url.searchParams.set('quantity', 1);
  url.searchParams.set('redirect_url', origin + '/delivery.html');
  return url.href;
}

function connectShop(links, href, showTerms, label = 'Buy SnowDesk') {
  links.forEach(link => {
    if (href) {
      link.href = href;
      link.querySelector('span').textContent = label;
      return;
    }
    link.setAttribute('aria-haspopup', 'dialog');
    link.onclick = event => {
      event.preventDefault();
      showTerms();
    };
  });
}

function main() {
  const href = checkout(shop, location.origin);
  if (shop.provider === 'polar') {
    const merchant = document.querySelector('[data-merchant]');
    if (merchant) merchant.textContent = 'WH SnowDesk uses Polar for checkout, downloads and license keys.';
    document.querySelectorAll('[data-portal]').forEach(el => {
      const a = document.createElement('a');
      a.href = 'https://polar.sh/here/portal';
      a.textContent = 'WH SnowDesk customer portal';
      el.replaceChildren('After purchase, sign in to the ', a, ' with your checkout email. Your download, key and receipt are available there.');
    });
  }
  if (href && shop.provider === 'gumroad') {
    document.querySelectorAll('[data-gumroad-buy]').forEach(link => {
      link.href = href;
      link.hidden = false;
    });
    const messages = {
      '[data-gumroad-status]': 'One-time purchase',
      '[data-gumroad-availability]': 'Gumroad provides the download and license key after payment.',
      '[data-provider]': 'Gumroad processes your purchase and provides a receipt and download.',
      '[data-portal]': 'Open your Gumroad receipt or library to get your ZIP and license key.'
    };
    for (const [selector, message] of Object.entries(messages)) {
      document.querySelectorAll(selector).forEach(el => { el.textContent = message; });
    }
  }
  if (href && !['direct', 'gumroad'].includes(shop.provider)) {
    const polar = shop.provider === 'polar';
    const policy = document.querySelector('[data-provider]');
    if (policy) {
      const a = document.createElement('a');
      a.href = polar ? 'https://polar.sh/legal/privacy-policy' : 'https://dodopayments.com/privacy-policy';
      a.textContent = polar ? 'Polar’s privacy policy' : 'Dodo’s privacy policy';
      policy.replaceChildren('Our merchant of record handles payments, delivery and license checks. See ', a, '.');
    }
    if (polar) {
      document.querySelectorAll('[data-delivery]').forEach(el => {
        el.textContent = 'Open the Polar customer portal from your purchase email to get your ZIP and license key.';
      });
    }
  }
  const video = document.querySelector('video');
  if (!video) return;
  const modal = document.querySelector('dialog');
  if (modal) {
    const availability = document.getElementById('availability');
    if (href && availability) availability.textContent = 'One-time purchase';
    connectShop(document.querySelectorAll('[data-shop]'), href, () => {
      video.pause();
      modal.showModal();
    }, shop.provider === 'direct' ? 'Pay by bank transfer' : undefined);
    document.getElementById('requirements').onclick = () => {
      modal.close();
      document.querySelector('#faq details').open = true;
    };
    document.querySelector('.close').onclick = () => modal.close();
    modal.onclick = e => {
      const r = modal.getBoundingClientRect();
      if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) modal.close();
    };
  }
  function play(time) {
    video.currentTime = time;
    video.play().catch(() => video.focus());
  }
  function watch(event) {
    event.preventDefault();
    if (modal?.open) modal.close();
    history.replaceState(null, '', '#demo');
    video.scrollIntoView({block:'center'});
    play(0);
  }
  document.querySelector('.watch').onclick = watch;
  const steps = document.querySelectorAll('[data-time]');
  steps.forEach(step => step.onclick = () => {
    video.scrollIntoView({block:'nearest'});
    play(Number(step.dataset.time));
  });
  video.ontimeupdate = () => {
    const current = [...steps].reverse().find(el => Number(el.dataset.time) <= video.currentTime);
    steps.forEach(el => el.classList.toggle('active', el === current));
  };
  new IntersectionObserver(entries => {
    if (!entries[0].isIntersecting) video.pause();
  }).observe(video);
  document.addEventListener('visibilitychange', () => { if (document.hidden) video.pause(); });
  function showSupport() {
    if (location.hash === '#support') document.querySelector('#support').open = true;
  }
  window.addEventListener('hashchange', showSupport);
  showSupport();
  snow();
}

function snow() {
  const canvas = document.querySelector('canvas');
  const ctx = canvas.getContext('2d');
  const toggle = document.querySelector('.snow');
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  let w, h, flakes, frame, last, visible = true, enabled = !motion.matches;
  function size() {
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    w = canvas.offsetWidth;
    h = canvas.offsetHeight;
    canvas.width = w*dpr;
    canvas.height = h*dpr;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    flakes = Array.from({length: Math.min(225, Math.floor(w*h/5100))}, () => {
      const depth = Math.random()**2;
      return {x: Math.random()*w, y: Math.random()*h, r: 0.68+2.45*depth,
        speed: 15+48*depth, phase: Math.random()*6.28, opacity: 0.26+Math.random()*0.57};
    });
  }
  function draw(t) {
    const dt = Math.min(0.05, (t-last)/1000);
    if (dt >= 0.03) {
      last = t;
      ctx.clearRect(0, 0, w, h);
      ctx.fillStyle = 'white';
      for (const f of flakes) {
        f.x += (8+12*Math.sin(t/1300+f.phase))*dt;
        f.y += f.speed*dt;
        if (f.x > w+5) f.x = -4;
        if (f.y > h+5) { f.y = -4; f.x = Math.random()*w; }
        ctx.globalAlpha = f.opacity;
        ctx.beginPath();
        ctx.arc(f.x, f.y, f.r, 0, Math.PI*2);
        ctx.fill();
      }
    }
    frame = requestAnimationFrame(draw);
  }
  function sync() {
    cancelAnimationFrame(frame);
    toggle.setAttribute('aria-pressed', String(enabled));
    toggle.querySelector('span').textContent = enabled ? 'Snow on' : 'Snow off';
    if (!enabled) ctx.clearRect(0,0,w,h);
    if (enabled && visible && !document.hidden) { last=performance.now()-40; draw(performance.now()); }
  }
  toggle.onclick = () => { enabled = !enabled; sync(); };
  motion.onchange = () => { enabled = !motion.matches; sync(); };
  new IntersectionObserver(entries => { visible = entries[0].isIntersecting; sync(); }).observe(canvas);
  document.addEventListener('visibilitychange', sync);
  new ResizeObserver(size).observe(canvas);
  size();
  sync();
}
main();
