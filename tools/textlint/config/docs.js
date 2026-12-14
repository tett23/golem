// docs/**/*.md (but the ADRs, docs/diagnostics/*.md and the records),
// README.md, CONTRIBUTING.md and extensions/README.md. The severity is written notice, not お知らせ,
// as in the developer manual (docs/manual-policy.md).
"use strict";

const { prh, words, markdownRules, golemRules } = require("./common");

module.exports = {
  rules: {
    ...markdownRules,
    ...golemRules([words.machine, words.notice, words.kiku, words.key, words.sidenoteArea]),
    prh: prh("dev"),
  },
};
