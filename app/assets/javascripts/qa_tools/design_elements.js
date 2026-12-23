/* global HelperModule */

// Design elements page: highlights the section in view in the contents
// sidebar, filters sections by name and copies a link to a section.
(function() {
  const page = document.querySelector('.design-elements');
  if (!page) return;

  const ACTIVE_CLASSES = ['text-sn-blue', 'border-sn-blue', 'font-medium'];
  const filter = page.querySelector('.design-elements-filter');
  const empty = page.querySelector('.design-elements-empty');
  const links = Array.from(page.querySelectorAll('.design-elements-toc-link'));
  const sections = Array.from(page.querySelectorAll('.design-elements-section'));

  function scrollParent(element) {
    let parent = element.parentElement;
    while (parent && parent !== document.body) {
      const { overflowY } = window.getComputedStyle(parent);
      if ((overflowY === 'auto' || overflowY === 'scroll') && parent.scrollHeight > parent.clientHeight) {
        return parent;
      }
      parent = parent.parentElement;
    }
    return window;
  }
  const scroller = scrollParent(page);
  const scrollerTop = () => (scroller === window ? 0 : scroller.getBoundingClientRect().top);
  const atBottom = () => {
    const el = scroller === window ? document.scrollingElement : scroller;
    return el.scrollTop + el.clientHeight >= el.scrollHeight - 2;
  };

  function setActive(anchor) {
    links.forEach((link) => {
      const active = link.getAttribute('href') === `#${anchor}`;
      ACTIVE_CLASSES.forEach((cls) => link.classList.toggle(cls, active));
      link.classList.toggle('border-transparent', !active);
      if (active) {
        link.setAttribute('aria-current', 'true');
      } else {
        link.removeAttribute('aria-current');
      }
    });
  }

  function updateActive() {
    const visible = sections.filter((section) => !section.closest('.hidden') && !section.classList.contains('hidden'));
    if (!visible.length) return;
    const top = scrollerTop() + 24;
    let current = visible[0];
    visible.forEach((section) => {
      if (section.getBoundingClientRect().top - top <= 1) current = section;
    });
    if (atBottom()) current = visible[visible.length - 1];
    setActive(current.id);
  }

  function focusSection(anchor) {
    const title = document.getElementById(`${anchor}-title`);
    if (title) title.focus({ preventScroll: true });
  }

  page.addEventListener('click', (event) => {
    const link = event.target.closest('.design-elements-toc-link');
    if (link) {
      event.preventDefault();
      const anchor = link.getAttribute('href').slice(1);
      document.getElementById(anchor).scrollIntoView({ behavior: 'smooth', block: 'start' });
      window.history.replaceState(null, '', `#${anchor}`);
      setActive(anchor);
      focusSection(anchor);
      return;
    }

    const copyButton = event.target.closest('.design-elements-copy-link');
    if (copyButton) {
      const { anchor } = copyButton.dataset;
      const url = `${window.location.href.split('#')[0]}#${anchor}`;
      window.history.replaceState(null, '', `#${anchor}`);
      const done = () => HelperModule.flashAlertMsg('Link copied', 'success');
      if (navigator.clipboard) {
        navigator.clipboard.writeText(url).then(done, done);
      } else {
        done();
      }
    }
  });

  function applyFilter() {
    const query = filter.value.trim().toLowerCase();
    let anyMatch = false;

    page.querySelectorAll('.design-elements-toc-group').forEach((group) => {
      let groupMatch = false;
      group.querySelectorAll('li').forEach((item) => {
        const match = !query || item.dataset.name.includes(query);
        item.classList.toggle('hidden', !match);
        groupMatch = groupMatch || match;
      });
      group.classList.toggle('hidden', !groupMatch);
      page.querySelector(`.design-elements-family[data-family="${group.dataset.family}"]`)
        .classList.toggle('hidden', !groupMatch);
      anyMatch = anyMatch || groupMatch;
    });

    sections.forEach((section) => {
      section.classList.toggle('hidden', !!query && !section.dataset.name.includes(query));
    });
    empty.classList.toggle('hidden', anyMatch);
    updateActive();
  }

  filter.addEventListener('input', applyFilter);
  filter.addEventListener('keydown', (event) => {
    if (event.key === 'Escape') {
      filter.value = '';
      applyFilter();
    }
  });

  scroller.addEventListener('scroll', updateActive, { passive: true });

  // Opening the page with an anchor (#de-toast) lands on that section.
  // Vue demos mount after load and shift the layout, so scroll once they are in.
  const start = window.location.hash.slice(1);
  if (start && document.getElementById(start)) {
    window.requestAnimationFrame(() => {
      setTimeout(() => {
        document.getElementById(start).scrollIntoView({ block: 'start' });
        setActive(start);
      }, 300);
    });
  } else {
    updateActive();
  }
}());
