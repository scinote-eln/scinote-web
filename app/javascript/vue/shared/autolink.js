// Splits plain text into text and link tokens, so links can be rendered with Vue templates
// (no v-html). Only http(s) URLs are ever produced as links.

// Excludes whitespace, HTML-significant characters and square brackets (smart annotation delimiters).
const URL_REGEX = /\b(?:https?:\/\/|www\.)[^\s<>"'`[\]{}]+/gi;
const TRAILING_PUNCTUATION = /[.,;:!?'")]$/;

const trimTrailingPunctuation = (url) => {
  let result = url;

  while (TRAILING_PUNCTUATION.test(result)) {
    // keep closing parenthesis if it is balanced, i.e. https://en.wikipedia.org/wiki/Plasmid_(biology)
    if (result.endsWith(')')
        && (result.match(/\(/g) || []).length >= (result.match(/\)/g) || []).length) {
      break;
    }
    result = result.slice(0, -1);
  }

  return result;
};

const safeHref = (url) => {
  try {
    const parsed = new URL(/^www\./i.test(url) ? `https://${url}` : url);

    return ['http:', 'https:'].includes(parsed.protocol) ? parsed.href : null;
  } catch (_e) {
    return null;
  }
};

export const autolinkTokens = (text) => {
  const str = text == null ? '' : String(text);
  const tokens = [];
  let lastIndex = 0;

  str.replace(URL_REGEX, (match, offset) => {
    const url = trimTrailingPunctuation(match);
    const href = safeHref(url);

    if (!href) return match;

    if (offset > lastIndex) tokens.push({ type: 'text', value: str.slice(lastIndex, offset) });
    tokens.push({ type: 'link', value: url, href });
    lastIndex = offset + url.length;

    return match;
  });

  if (lastIndex < str.length) tokens.push({ type: 'text', value: str.slice(lastIndex) });

  return tokens;
};

export const AUTOLINK_ATTRIBUTE = 'data-autolink';

// Smart annotation rendering replaces innerHTML, which drops Vue listeners on the links,
// so link clicks are detected via delegation on a parent element instead.
export const isAutolinkClick = (event) => !!event?.target?.closest?.(`a[${AUTOLINK_ATTRIBUTE}]`);

export default autolinkTokens;
