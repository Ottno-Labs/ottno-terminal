import assert from "node:assert/strict";
import test from "node:test";
import { assertNoInlineScripts } from "../html-checks.mjs";

test("allows an external script with an empty body", () => {
  assert.doesNotThrow(() => assertNoInlineScripts('<script src="gallery.js"></script>'));
});

test("allows whitespace in an external script body", () => {
  assert.doesNotThrow(() => assertNoInlineScripts('<script src="gallery.js"> \n </script >'));
});

test("rejects inline script content with a whitespace-delimited end tag", () => {
  assert.throws(
    () => assertNoInlineScripts("<script>run()</script >"),
    { message: "No inline scripts" },
  );
});

test("rejects inline content when the apparent end tag is malformed", () => {
  assert.throws(() => assertNoInlineScripts("<script>run()</script!>"), {
    message: "Unterminated script element",
  });
});

test("rejects an unterminated script start tag", () => {
  assert.throws(() => assertNoInlineScripts('<script src="gallery.js"'), {
    message: "Unterminated script tag",
  });
});

test("does not mistake similarly named elements for script elements", () => {
  assert.doesNotThrow(() => assertNoInlineScripts("<scripture>not a script</scripture>"));
});
