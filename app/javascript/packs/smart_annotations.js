/* global I18n */

const SA_REGEX = /\[@([^~\]]+)~([0-9a-zA-Z]+)\]|\[#(.*?)~(rep_item|rep|prj|exp|tsk|file)~([0-9a-zA-Z]+)(?:~\d+)?\]/g;

const escapeHtml = (unsafe) => (
  unsafe.replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#039;')
);

const isInViewport = (element, padding = 0) => {
  const rect = element.getBoundingClientRect();
  const html = document.documentElement;

  return (
    rect.top >= 0 && rect.left >= 0
    && rect.bottom <= (window.innerHeight || html.clientHeight) + padding
    && rect.right <= (window.innerWidth || html.clientWidth) + padding
  );
};

const renderUserMention = (tag) => {
  return `<a
            role="button"
            class="user-tooltip"
            data-container="body"
            data-html="true"
            tabindex="0"
            data-trigger="manual"
            data-placement="auto"
            data-toggle="popover"
            data-content=""
            data-url="/sa/u?tag=${tag}"
          ><span class="sa-name"><span class="sci-loader-inline"></span></span></a>`;
};

window.renderSmartAnnotations = (text) => (
  text.replace(SA_REGEX, (match, userName, _userId, _label, type) => {
    const tag = encodeURIComponent(match.slice(1, -1));

    if (userName) {
      return renderUserMention(tag);
    }

    switch (type) {
      case 'rep_item':
        return `<a class="sa-link record-info-link" href="/sa?tag=${tag}"><span class="sa-type"></span><span class="sa-name"><span class="sci-loader-inline"></span></span></a>`;
      case 'file':
        return `<a class="sa-link file-preview-link file-name" data-no-turbolink="true" href="/sa?tag=${tag}"><span class="sa-type"></span><span class="sa-name"><span class="sci-loader-inline"></span></span></a>`;
      default:
        return `<a class="sa-link" href="/sa?tag=${tag}" target="_blank"><span class="sa-type"></span><span class="sa-name"><span class="sci-loader-inline"></span></span></a>`;
    }
  })
);

async function fetchSmartAnnotationData(element) {
  const response = await fetch(`${element.getAttribute('href') || element.getAttribute('data-url')}&data=true`);

  const data = await response.json();

  if (data.hidden) {
    element.remove();
    return;
  }

  element.querySelector('.sa-name').innerHTML = data.name && escapeHtml(data.name) || `(${I18n.t('general.private')})`;

  if (element.querySelector('.sa-type')) {
    element.querySelector('.sa-type').innerHTML = escapeHtml(data.type);
  }

  if (data.archived || data.deleted) {
    const label = document.createElement('span');
    label.className = 'sa-status';
    label.textContent = ` ${I18n.t(data.deleted ? 'atwho.res.deleted' : 'atwho.res.archived')}`;
    element.appendChild(label);

    if (data.deleted || !element.classList.contains('record-info-link')) {
      const span = document.createElement('span');
      span.className = 'sa-unlinked';
      span.append(...element.childNodes);
      element.replaceWith(span);
      return;
    }
  }

  if (data.preview_url) {
    element.setAttribute('href', data.url);
    element.setAttribute('data-preview-url', data.preview_url);
    element.setAttribute('data-id', data.id);
    if (data.page) element.setAttribute('data-page', data.page);
  }
}

window.renderElementSmartAnnotations = (parentElement, selector, scrollElements = null) => {
  if (!parentElement) return true;

  // support for multiple scroll element bindings (convert to array if not array), default to window
  if (!Array.isArray(scrollElements)) scrollElements = [scrollElements || window];

  // Check if it was not initialized yet and contains SA strings
  if (parentElement.classList.contains('sa-initialized' || !parentElement.innerHTML.match(SA_REGEX))) return true;

  // Handle rendering smart annotations when innerElement scrolls into viewport
  const renderFunction = () => {
    const elements = Array.from(parentElement.querySelectorAll(selector)).filter((e) => e.innerHTML.match(SA_REGEX));
    if (elements.length === 0) {
      (scrollElements).forEach((e) => e.removeEventListener('scroll', renderFunction));
      return;
    }

    elements.forEach((innerElement) => {
      if (isInViewport(innerElement, 50)) {
        innerElement.innerHTML = window.renderSmartAnnotations(innerElement.innerHTML);
        innerElement.querySelectorAll('.sa-link, .user-tooltip').forEach((el) => {
          fetchSmartAnnotationData(el);
        });
      }
    });
  };

  renderFunction();
  (scrollElements).forEach((e) => e.addEventListener('scroll', renderFunction));

  parentElement.classList.add('sa-initialized');

  return true;
};

// using legacy jQuery style, as we need it for tooltips anyway
$(document).on('click', '.user-tooltip', function () {
  $.get($(this).data('url'), (data) => {
    const content = `<div class="user-name-popover-wrapper">
      <div class='col-xs-3'>
        <img
          class='avatar img-responsive'
          src='${data.avatar_url}'
          alt='thumb'>
      </div>
      <div class='col-xs-9 pl-3'>
        <div class='row'>
          <div class='col-xs-12 text-left font-bold'>
            ${escapeHtml(data.name)}
          </div>
        </div>
        <div class='row'>
          <div class='col-xs-12'>
            <p class='silver email'>${escapeHtml(data.email)}</p>
            <p>${data.info}</p>
          </div>
        </div>
      </div>
    </div>`;

    $(this).attr('data-content', content);
    $(this).popover('show');

    $(this).one('blur', () => { $(this).popover('hide'); });
  });
});
