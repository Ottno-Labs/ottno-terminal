function findTagEnd(markup, start) {
  let quote = null;
  for (let index = start; index < markup.length; index += 1) {
    const character = markup[index];
    if (quote) {
      if (character === quote) quote = null;
    } else if (character === '"' || character === "'") {
      quote = character;
    } else if (character === ">") {
      return index;
    }
  }
  return -1;
}

function isTagNameBoundary(character) {
  return [">", "/", "\t", "\n", "\f", "\r", " "].includes(character);
}

function findScriptTag(markup, start, closing) {
  const token = closing ? "</script" : "<script";
  let index = start;
  while ((index = markup.indexOf("<", index)) !== -1) {
    if (markup.slice(index, index + token.length).toLowerCase() !== token) {
      index += 1;
      continue;
    }
    const boundary = markup[index + token.length];
    if (isTagNameBoundary(boundary)) {
      const end = findTagEnd(markup, index + token.length);
      if (end === -1) throw new Error(`Unterminated ${closing ? "script end" : "script"} tag`);
      return { start: index, end };
    }
    index += 1;
  }
  return null;
}

export function assertNoInlineScripts(markup) {
  let cursor = 0;
  let script;
  while ((script = findScriptTag(markup, cursor, false))) {
    const endTag = findScriptTag(markup, script.end + 1, true);
    if (!endTag) throw new Error("Unterminated script element");
    if (markup.slice(script.end + 1, endTag.start).trim()) {
      throw new Error("No inline scripts");
    }
    cursor = endTag.end + 1;
  }
}
