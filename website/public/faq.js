// Closing an answer: hold it open while it folds, then close it, so a close moves as an
// open does. Nothing is loaded or sent.
// One listener on the page, since the page may run this before the answers exist.
document.addEventListener('click', (e) => {
  const summary = e.target.closest?.('.faq summary');
  const d = summary?.parentElement;
  if (!d || !d.open) return;
  e.preventDefault();
  if (d.dataset.closing !== undefined) return;
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) { d.open = false; return; }
  d.dataset.closing = '';
  setTimeout(() => { d.open = false; delete d.dataset.closing; }, 350);
});
