import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const fragment = process.argv[2] === '--fragment';
const [input, output] = process.argv.slice(fragment ? 3 : 2);
if (!input || !output) {
  console.error('usage: node generate.mjs [--fragment] Golem.hpeg Generated.lean');
  process.exit(2);
}

const grammar = readFileSync(input, 'utf8');
const errors = [];
const peg = spawnSync(process.env.PEG_HS ?? 'peg-hs', ['lint', input], { encoding: 'utf8' });
if (peg.error || peg.status !== 0) {
  errors.push(`peg-hs: ${peg.error?.message ?? (peg.stderr || peg.stdout).trim()}`);
}
// Use the exact peg-grammar package selected by this Cabal plan.  Several
// versions can have the same package name in the store.
let ast;
try {
  const plan = JSON.parse(readFileSync(process.env.CABAL_PLAN ?? 'dist-newstyle/cache/plan.json', 'utf8'));
  const packageId = name => plan['install-plan'].find(unit => unit['pkg-name'] === name)?.id;
  const pegId = packageId('peg-grammar');
  const aesonId = packageId('aeson');
  if (!pegId || !aesonId) throw new Error('Cabal plan needs peg-grammar and aeson');
  const compiler = plan['compiler-id'];
  const store = join(process.env.CABAL_DIR ?? join(homedir(), '.cabal'), 'store');
  const packageDb = process.env.GHC_PACKAGE_DB ?? readdirSync(store)
    .filter(name => name.startsWith(compiler) && existsSync(join(store, name, 'package.db')))
    .map(name => join(store, name, 'package.db'))[0];
  if (!packageDb) throw new Error(`no package database for ${compiler}`);
  const runghc = process.env.RUNGHC ?? `runghc-${compiler.slice(4)}`;
  const exporter = fileURLToPath(new URL('./export-peg.hs', import.meta.url));
  const result = spawnSync(runghc, [
    `--ghc-arg=-package-db=${packageDb}`,
    `--ghc-arg=-package-id=${pegId}`,
    `--ghc-arg=-package-id=${aesonId}`,
    exporter,
    input
  ], { encoding: 'utf8' });
  if (result.error || result.status !== 0) throw new Error(result.error?.message ?? result.stderr.trim());
  ast = JSON.parse(result.stdout);
} catch (error) {
  errors.push(`peg-hs AST: ${error.message}`);
}
const sourceRules = [];
let activeRule = false;
for (const [lineNumber, line] of grammar.split('\n').entries()) {
  const start = line.match(/^([A-Za-z][A-Za-z0-9]*) <-\s*(.*)$/);
  if (start) {
    sourceRules.push([start[1], start[2], lineNumber + 1]);
    activeRule = true;
  } else if (activeRule && /^\s+\S/.test(line)) {
    sourceRules[sourceRules.length - 1][1] += `\n${line}`;
  } else {
    activeRule = false;
  }
}
const names = sourceRules.map(([name]) => name);
for (const name of new Set(names)) {
  if (names.filter(other => other === name).length !== 1) errors.push(`${name}: duplicate production`);
}
// Report choices from peg-hs's AST, including branches nested under labels,
// repetition and templates. A second PEG scanner could miss syntax it does not
// understand, so the report and Lean model share this one canonical source.
function describeExpr(expr) {
  const child = () => describeExpr(expr.expr);
  switch (expr.tag) {
    case 'lit': return expr.written;
    case 'class': return expr.written;
    case 'any': return '.';
    case 'ref': return `${expr.name}${expr.args.length ? `(${expr.args.join(', ')})` : ''}`;
    case 'choice': return `(${expr.alts.map(describeItems).join(' / ')})`;
    case 'star': return `${child()}*`;
    case 'plus': return `${child()}+`;
    case 'opt': return `${child()}?`;
    case 'and': return `&${child()}`;
    case 'not': return `!${child()}`;
    case 'capture': return `$${child()}`;
    case 'label': return `${child()}^${expr.name}`;
    case 'pred': return `${expr.positive ? '&' : '!'}{${expr.source}}`;
    case 'template': return `${expr.name}<${expr.children.map(describeExpr).join(', ')}>${expr.args.length ? `(${expr.args.join(', ')})` : ''}`;
    case 'discard': return `~${child()}`;
    default: throw new Error(`unknown peg-hs expression ${expr.tag}`);
  }
}
function describeItems(items) {
  return items.map(item => `${item.bind === null ? '' : `${item.bind}:`}${describeExpr(item.expr)}`).join(' ');
}
function nestedChoices(expr, visit) {
  switch (expr.tag) {
    case 'choice':
      if (expr.alts.length > 1 && !expr.alts.every(items =>
          items.length === 1 && items[0].bind === null && items[0].expr.tag === 'ref') &&
          !provedNlEofChoice(expr) &&
          !provedClassNlEofChoice(expr) &&
          !provedLiteralNlEofChoice(expr) && !provedClassLookaheadOrEof(expr))
        expr.alts.filter(items => !provedEscapeItems(items) && !provedReservedOrdinary(items) &&
          !provedReservedComment(items)).forEach(visit);
      expr.alts.flat().forEach(item => nestedChoices(item.expr, visit));
      break;
    case 'star': case 'plus': case 'opt': case 'and': case 'not':
    case 'capture': case 'label': case 'discard':
      nestedChoices(expr.expr, visit);
      break;
    case 'template':
      expr.children.forEach(child => nestedChoices(child, visit));
      break;
    case 'lit': case 'class': case 'any': case 'ref': case 'pred':
      break;
    default: throw new Error(`unknown peg-hs expression ${expr.tag}`);
  }
}

function rule(name) {
  const lines = grammar.split('\n');
  const starts = lines.flatMap((line, index) => line.startsWith(`${name} <- `) ? [index] : []);
  if (starts.length !== 1) {
    errors.push(`${name}: expected one production, found ${starts.length}`);
    return '';
  }
  const first = starts[0];
  const body = [lines[first].slice(name.length + 4)];
  for (let i = first + 1; i < lines.length && /^\s+\S/.test(lines[i]); i++) {
    body.push(lines[i].trim());
  }
  return body.join(' ').replaceAll(' { () }', '').replace(/\s+/g, ' ').trim();
}

const string = rule('StringLit');
const escape = String.raw`'\\' ('\r\n' / .)`;
const ordinary = String.raw`!["\n] !'\r\n' .`;
const nestedString = String.raw`&{ nested _env } '\\"' ('\\\\' NestedChar / !'\\"' NestedChar)* '\\"'`;
const stringEscapeFirst = string === `&{ not (nested _env) } '"' (${escape} / ${ordinary})* '"' / ${nestedString}`;
const stringOrdinaryFirst = string === `&{ not (nested _env) } '"' (${ordinary} / ${escape})* '"' / ${nestedString}`;
const stringSupported = stringEscapeFirst || stringOrdinaryFirst;
if (!stringSupported) {
  errors.push(`StringLit: unsupported production ${JSON.stringify(string)}`);
}

const ident = rule('Ident');
const word = rule('Word');
const args = rule('Arguments');
const argValue = rule('ArgValue');
const keyword = rule('KeywordArgument');
function forbiddenChars(source) {
  const begin = source.indexOf('![');
  if (begin < 0) return null;
  const chars = [];
  let escaped = false;
  for (let i = begin + 2; i < source.length; i++) {
    const char = source[i];
    if (escaped) {
      chars.push({ t: '\t', n: '\n', r: '\r' }[char] ?? char);
      escaped = false;
    } else if (char === '\\') {
      escaped = true;
    } else if (char === ']') {
      return chars;
    } else {
      chars.push(char);
    }
  }
  return null;
}
const wordChoice = word.lastIndexOf(' / ');
const ordinaryWord = wordChoice < 0 ? word : word.slice(wordChoice + 3);
const forbidden = forbiddenChars(ordinaryWord);
if (!forbidden) errors.push(`Word: unsupported character class ${JSON.stringify(word)}`);
const productions = { Ident: ident, Word: word, Arguments: args, ArgValue: argValue, KeywordArgument: keyword };
const shapes = {
  Ident: ["[a-z] [a-z0-9\\-]* ('.' [a-z] [a-z0-9\\-]*)? !('.' [a-z])"],
  Word: [
    '\'%%=\' (![ \\t\\n\\]:|\\["\\\\] !\'\\r\\n\' .)* / (![ \\t\\n\\]:|=\\["\\\\] !\'\\r\\n\' .)+'
  ],
  Arguments: [
    '(Sp ArgComment)* (PosArg(allowSymbol, ind) (Sp ArgComment)*)* (Sp KwArg(ind) (Sp ArgComment)*)* (!PosArg(allowSymbol, ind))^arg_order'
  ],
  ArgValue: ['&{ allowSymbol } SymbolLit / StringLit / ExprCtx / ReservedBracket / InlineCommand(ind) / Word'],
  KeywordArgument: ['Word Eq ArgValue(True, ind)']
};
// PegModelTest.generated_word_special and generated_word_ordinary_total cover
// both outcomes for every input of this exact canonical Word production.
const wordAst = ast?.rules.find(rule => rule.name === 'Word');
const wordFullyProved = word === shapes.Word[0] &&
  wordAst?.params.length === 0 && wordAst.templateParams.length === 0 &&
  wordAst.alts.length === 2 && wordAst.alts.every(alt =>
    alt.action?.trim() === '()' && alt.constructor === null &&
    alt.items.every(item => item.bind === null));
// PegModelTest.generated_mul_choice_total covers the guarded operators and
// the slash fallback on every input, including ** and %% boundaries.
const mulOpAst = ast?.rules.find(rule => rule.name === 'MulOp');
const mulOpFullyProved = rule('MulOp') === "'*' !'*' / '/' / '%' !'%'" &&
  mulOpAst?.params.length === 0 && mulOpAst.templateParams.length === 0 &&
  mulOpAst.alts.length === 3 && mulOpAst.alts.every(alt =>
    alt.action?.trim() === '()' && alt.constructor === null &&
    alt.items.every(item => item.bind === null));
// PegModelTest.generated_keyword_total covers all ordered keyword literals
// followed by the identifier-character boundary check.
const keywordAst = ast?.rules.find(rule => rule.name === 'Keyword');
const keywordFullyProved = rule('Keyword') === "('true' / 'false' / 'nil') ![a-z0-9_]" &&
  keywordAst?.params.length === 0 && keywordAst.templateParams.length === 0 &&
  keywordAst.alts.length === 1 && keywordAst.alts[0].items.length === 2 &&
  keywordAst.alts[0].items.every(item => item.bind === null) &&
  keywordAst.alts[0].action?.trim() === '()' && keywordAst.alts[0].constructor === null;
// PegModelTest.generated_block_command_start proves the @ + lowercase
// branch; plain set text has no declaration fallback (root ADR 0391).
const blockCommandStartAst = ast?.rules.find(rule => rule.name === 'BlockCommandStart');
const blockCommandStartFullyProved = rule('BlockCommandStart') === "'@' [a-z]" &&
  blockCommandStartAst?.params.length === 0 && blockCommandStartAst.templateParams.length === 0 &&
  blockCommandStartAst.alts.length === 1 && blockCommandStartAst.alts.every(alt =>
    alt.action?.trim() === '()' && alt.constructor === null &&
    alt.items.every(item => item.bind === null));
// PegModelTest.generated_skip_all proves that .* consumes every input to EOF.
const skipAllAst = ast?.rules.find(rule => rule.name === 'SkipAll');
const skipAllFullyProved = rule('SkipAll') === '.*' &&
  skipAllAst?.params.length === 0 && skipAllAst.templateParams.length === 0 &&
  skipAllAst.alts.length === 1 && skipAllAst.alts[0].items.length === 1 &&
  skipAllAst.alts[0].items[0].bind === null &&
  skipAllAst.alts[0].action?.trim() === '()' && skipAllAst.alts[0].constructor === null;
// PegModelTest.generated_skip_line proves consumption up to the next newline.
const skipLineAst = ast?.rules.find(rule => rule.name === 'SkipLine');
const skipLineFullyProved = rule('SkipLine') === '(!Nl .)*' &&
  skipLineAst?.params.length === 0 && skipLineAst.templateParams.length === 0 &&
  skipLineAst.alts.length === 1 && skipLineAst.alts[0].items.length === 1 &&
  skipLineAst.alts[0].items[0].bind === null &&
  skipLineAst.alts[0].action?.trim() === '()' && skipLineAst.alts[0].constructor === null;
// PegModelTest.generated_code_line composes the scan with a required Nl.
const codeLineAst = ast?.rules.find(rule => rule.name === 'CodeLine');
const codeLineFullyProved = rule('CodeLine') === '(!Nl .)* Nl' &&
  codeLineAst?.params.length === 0 && codeLineAst.templateParams.length === 0 &&
  codeLineAst.alts.length === 1 && codeLineAst.alts[0].items.length === 2 &&
  codeLineAst.alts[0].items.every(item => item.bind === null) &&
  codeLineAst.alts[0].action?.trim() === '()' && codeLineAst.alts[0].constructor === null;
// ReservedBracketTotal.generated_reserved_total proves the canonical reference
// for every input: [! throws the reserved label; every other prefix misses.
const reservedBracketAst = ast?.rules.find(rule => rule.name === 'ReservedBracket');
const reservedBracketFullyProved = rule('ReservedBracket') === "&'[!' (&{ False } '[!')^reserved" &&
  reservedBracketAst?.params.length === 0 && reservedBracketAst.templateParams.length === 0 &&
  reservedBracketAst.alts.length === 1 && reservedBracketAst.alts[0].items.length === 2 &&
  reservedBracketAst.alts[0].items.every(item => item.bind === null) &&
  reservedBracketAst.alts[0].action?.trim() === '()' &&
  reservedBracketAst.alts[0].constructor === null;
// PrefixBoundaryTotal proves this canonical reference for every input.
const setIdentAst = ast?.rules.find(rule => rule.name === 'SetIdent');
const setIdentFullyProved = rule('SetIdent') === String.raw`'set' ![a-z0-9\-]` &&
  setIdentAst?.params.length === 0 && setIdentAst.templateParams.length === 0 &&
  setIdentAst.alts.length === 1 && setIdentAst.alts[0].items.length === 2 &&
  setIdentAst.alts[0].items.every(item => item.bind === null) &&
  setIdentAst.alts[0].action?.trim() === '()' && setIdentAst.alts[0].constructor === null;
// ThrowingPrefixTotal proves both lookahead-then-label and
// literal-then-label errors for every input. ReservedBracket shares the former.
const tooDeepAst = ast?.rules.find(rule => rule.name === 'TooDeep');
const tooDeepFullyProved = rule('TooDeep') === "&'#' (&{ False } '#')^heading_level" &&
  tooDeepAst?.params.length === 0 && tooDeepAst.templateParams.length === 0 &&
  tooDeepAst.alts.length === 1 && tooDeepAst.alts[0].items.length === 2 &&
  tooDeepAst.alts[0].items.every(item => item.bind === null) &&
  tooDeepAst.alts[0].action?.trim() === '()' && tooDeepAst.alts[0].constructor === null;
const badBreakAst = ast?.rules.find(rule => rule.name === 'BadBreak');
const badBreakFullyProved = rule('BadBreak') === String.raw`'\\' (&{ False })^hard_break` &&
  badBreakAst?.params.length === 0 && badBreakAst.templateParams.length === 0 &&
  badBreakAst.alts.length === 1 && badBreakAst.alts[0].items.length === 2 &&
  badBreakAst.alts[0].items.every(item => item.bind === null) &&
  badBreakAst.alts[0].action?.trim() === '()' && badBreakAst.alts[0].constructor === null;
const literalRules = (ast?.rules ?? []).filter(rule =>
  rule.params.length === 0 && rule.templateParams.length === 0 &&
  rule.alts.length === 1 && rule.alts[0].items.length === 1 &&
  rule.alts[0].items[0].bind === null && rule.alts[0].items[0].expr.tag === 'lit' &&
  rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null);
const literalNames = new Set(literalRules.map(rule => rule.name));
const badBracketAst = ast?.rules.find(rule => rule.name === 'BadBracket');
const badBracketFullyProved = rule('BadBracket') === '&LBr (&{ False } LBr)^bracket' &&
  rule('LBr') === "'['" && literalNames.has('LBr') && badBracketAst?.params.length === 0 &&
  badBracketAst.templateParams.length === 0 && badBracketAst.alts.length === 1 &&
  badBracketAst.alts[0].items.length === 2 &&
  badBracketAst.alts[0].items.every(item => item.bind === null) &&
  badBracketAst.alts[0].action?.trim() === '()' && badBracketAst.alts[0].constructor === null;
// EscapeTotal.literal_not_class_any proves the three-item sequence for any
// literal and class. Its generated_reserved_body_escape_shape ties the nested
// ReservedBracketBody branch to the exported canonical AST.
function provedEscapeItems(items) {
  return items.length === 3 && items.every(item => item.bind === null) &&
    items[0].expr.tag === 'lit' && items[1].expr.tag === 'not' &&
    ((items[1].expr.expr.tag === 'ref' && items[1].expr.expr.name === 'Nl' && items[1].expr.expr.args.length === 0) ||
     items[1].expr.expr.tag === 'class') &&
    items[2].expr.tag === 'any';
}
const backslashAst = ast?.rules.find(rule => rule.name === 'Backslash');
const backslashFullyProved = rule('Backslash') === String.raw`'\\' &Nl` &&
  backslashAst?.params.length === 0 && backslashAst.templateParams.length === 0 &&
  backslashAst.alts.length === 1 && backslashAst.alts[0].items.length === 2 &&
  backslashAst.alts[0].items.every(item => item.bind === null) &&
  backslashAst.alts[0].action?.trim() === '()' && backslashAst.alts[0].constructor === null;
function provedReservedOrdinary(items) {
  return items.length === 3 && items.every(item => item.bind === null) &&
    items[0].expr.tag === 'not' && items[0].expr.expr.tag === 'class' &&
    items[0].expr.expr.written === String.raw`[\[\]\\\n]` &&
    items[1].expr.tag === 'not' && items[1].expr.expr.tag === 'lit' &&
    items[1].expr.expr.written === String.raw`'\r\n'` &&
    items[2].expr.tag === 'any';
}
// ReservedCommentTotal proves the complete same-line delimited comment for
// arbitrary input, and identifies this branch in the exported actual grammar.
function provedReservedComment(items) {
  return items.length === 3 && items.every(item => item.bind === null) &&
    describeItems(items) === String.raw`'%%' (!'%%' !Nl .)* '%%'`;
}
const escapeAst = ast?.rules.find(rule => rule.name === 'Escape');
const escapeFullyProved = rule('Escape') === String.raw`'\\' !Nl .` &&
  escapeAst?.params.length === 0 && escapeAst.templateParams.length === 0 &&
  escapeAst.alts.length === 1 && provedEscapeItems(escapeAst.alts[0].items) &&
  escapeAst.alts[0].action?.trim() === '()' && escapeAst.alts[0].constructor === null;
const classPlusRules = (ast?.rules ?? []).filter(rule =>
  rule.params.length === 0 && rule.templateParams.length === 0 &&
  rule.alts.length === 1 && rule.alts[0].items.length === 1 &&
  rule.alts[0].items[0].bind === null && rule.alts[0].items[0].expr.tag === 'plus' &&
  rule.alts[0].items[0].expr.expr.tag === 'class' &&
  rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null);
const classPlusNames = new Set(classPlusRules.map(rule => rule.name));
const optionalRefRules = (ast?.rules ?? []).filter(rule =>
  rule.params.length === 0 && rule.templateParams.length === 0 &&
  rule.alts.length === 1 && rule.alts[0].items.length === 1 &&
  rule.alts[0].items[0].bind === null && rule.alts[0].items[0].expr.tag === 'opt' &&
  rule.alts[0].items[0].expr.expr.tag === 'ref' &&
  rule.alts[0].items[0].expr.expr.args.length === 0 &&
  classPlusNames.has(rule.alts[0].items[0].expr.expr.name) &&
  rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null);
const optionalRefNames = new Set(optionalRefRules.map(rule => rule.name));
const aliasRules = (ast?.rules ?? []).filter(rule =>
  stringSupported && rule.params.length === 0 && rule.templateParams.length === 0 &&
  rule.alts.length === 1 && rule.alts[0].items.length === 1 &&
  rule.alts[0].items[0].bind === null && rule.alts[0].items[0].expr.tag === 'ref' &&
  rule.alts[0].items[0].expr.name === 'StringLit' &&
  rule.alts[0].items[0].expr.args.length === 0 &&
  rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null);
const orderedLiteralRules = (ast?.rules ?? []).filter(rule =>
  rule.params.length === 0 && rule.templateParams.length === 0 && rule.alts.length > 1 &&
  rule.alts.every(alt => alt.items.length === 1 && alt.items[0].bind === null &&
    alt.items[0].expr.tag === 'lit' && alt.action?.trim() === '()' && alt.constructor === null));
const orderedLiteralNames = new Set(orderedLiteralRules.map(rule => rule.name));
// PegModelTest.interpreted_ref_choices proves first success/error for any
// ordered list of single references. Referenced productions are checked on
// their own and are not discharged by this classifier.
const orderedRefRules = (ast?.rules ?? []).filter(rule =>
  rule.templateParams.length === 0 && rule.alts.length > 0 &&
  rule.alts.every(alt => alt.items.length === 1 && alt.items[0].bind === null &&
    alt.items[0].expr.tag === 'ref' && alt.action?.trim() === '()' && alt.constructor === null));
const orderedRefNames = new Set(orderedRefRules.map(rule => rule.name));
// PegModelTest.generated_newline_or_eof proves this exact choice for any
// parameter environment. The enclosing alternatives still need proofs.
function provedNlEofChoice(expr) {
  if (!nlProved || expr.tag !== 'choice' || expr.alts.length !== 2 ||
      expr.alts.some(items => items.length !== 1)) return false;
  const [[nl], [eof]] = expr.alts;
  return nl?.bind === null && nl.expr.tag === 'ref' && nl.expr.name === 'Nl' && nl.expr.args.length === 0 &&
    eof?.bind === null && eof.expr.tag === 'not' && eof.expr.expr.tag === 'any';
}
// PegModelTest.newline_or_eof covers this direct literal form in RowBreak.
function provedLiteralNlEofChoice(expr) {
  if (expr.tag !== 'choice' || expr.alts.length !== 2 ||
      expr.alts.some(items => items.length !== 1)) return false;
  const [[nl], [eof]] = expr.alts;
  return nl?.bind === null && nl.expr.tag === 'lit' && nl.expr.value === '\n' &&
    nl.expr.written === "'\\n'" && eof?.bind === null && eof.expr.tag === 'not' &&
    eof.expr.expr.tag === 'any';
}
// PegModelTest.class_lookahead_or_eof covers any character class in this form.
function provedClassNlEofChoice(expr) {
  if (!nlProved || expr.tag !== 'choice' || expr.alts.length !== 3 ||
      expr.alts.some(items => items.length !== 1)) return false;
  const [[cls], [nl], [eof]] = expr.alts;
  return cls?.bind === null && cls.expr.tag === 'class' &&
    nl?.bind === null && nl.expr.tag === 'ref' && nl.expr.name === 'Nl' && nl.expr.args.length === 0 &&
    eof?.bind === null && eof.expr.tag === 'not' && eof.expr.expr.tag === 'any';
}
function provedClassLookaheadOrEof(expr) {
  if (expr.tag !== 'choice' || expr.alts.length !== 2 ||
      expr.alts.some(items => items.length !== 1)) return false;
  const [[hit], [eof]] = expr.alts;
  return hit?.bind === null && hit.expr.tag === 'and' && hit.expr.expr.tag === 'class' &&
    eof?.bind === null && eof.expr.tag === 'not' && eof.expr.expr.tag === 'any';
}
const nlRule = ast?.rules.find(r => r.name === 'Nl');
const nlProved = nlRule?.params.length === 0 && nlRule.templateParams.length === 0 &&
  nlRule.alts.length === 2 && nlRule.alts.every(alt => alt.action?.trim() === '()' && alt.constructor === null &&
    alt.items.length === 1 && alt.items[0].bind === null && alt.items[0].expr.tag === 'lit') &&
  describeItems(nlRule.alts[0].items) === "'\\r\\n'" && describeItems(nlRule.alts[1].items) === "'\\n'";
const lineLeavesProved = classPlusNames.has('Ws') && rule('Ws') === '[ \\t]+' && nlProved;
const blankRule = ast?.rules.find(rule => rule.name === 'BlankLine');
const blankLineProved = lineLeavesProved && blankRule?.params.length === 0 && blankRule.templateParams.length === 0 &&
  blankRule.alts.length === 2 && blankRule.alts.every(alt => alt.action?.trim() === '()' && alt.constructor === null) &&
  describeItems(blankRule.alts[0].items) === 'Ws? Nl' && describeItems(blankRule.alts[1].items) === 'Ws !.';
const paraRule = ast?.rules.find(rule => rule.name === 'ParaEnd');
const paraEndProved = blankLineProved && paraRule?.params.length === 0 && paraRule.templateParams.length === 0 &&
  paraRule.alts.length === 2 && paraRule.alts.every(alt => alt.action?.trim() === '()' && alt.constructor === null) &&
  describeItems(paraRule.alts[0].items) === 'Nl (BlankLine / !.)' && describeItems(paraRule.alts[1].items) === '!.';
const spUsesWs = optionalRefNames.has('Sp') && rule('Sp') === 'Ws?';
const listMarkersProved = literalNames.has('BulletMark') && rule('BulletMark') === "'-'" &&
  literalNames.has('OrderedMark') && rule('OrderedMark') === "'+'";
// PegModel.atom and PegModel.predicate give col, fenced and inFence the
// meaning of these Haskell definitions (root ADR 0459). Any other helper
// block leaves the rules that use them unsupported.
const helperBlocks = [...grammar.matchAll(/^%\{\n([\s\S]*?)^\}%$/gm)].map(match => match[1]
  .split('\n').map(line => line.trim()).filter(line => line !== '' && !line.startsWith('--')).join('\n'));
const helpersProved = /^%env \(Bool, Bool, Bool\)$/m.test(grammar) && helperBlocks.length === 1 && helperBlocks[0] === [
  'fenceBit :: Int', 'fenceBit = 1048576',
  'col :: Int -> Int', 'col n = mod n fenceBit',
  'fenced :: Int -> Int', 'fenced n = col n + fenceBit + delimiters n',
  'deeper :: Int -> Int', 'deeper n = col n + 2 + delimiters n',
  'inFence :: Int -> Bool', 'inFence n = mod n quoteBit >= fenceBit',
  'quoteBit :: Int', 'quoteBit = 2097152',
  'proseBit :: Int', 'proseBit = 4194304',
  'quoted :: Int -> Int', 'quoted n = mod n quoteBit + quoteBit + delimiters n',
  'prosed :: Int -> Int', 'prosed n = mod n quoteBit + proseBit + delimiters n',
  'inQuote :: Int -> Bool', 'inQuote n = mod n proseBit >= quoteBit',
  'inProse :: Int -> Bool', 'inProse n = mod n dollarBit >= proseBit',
  'dollarBit :: Int', 'dollarBit = 8388608',
  'displayBit :: Int', 'displayBit = 16777216',
  'delimiters :: Int -> Int', 'delimiters n = n - mod n dollarBit',
  'dollars :: Int -> Bool', 'dollars n = mod n displayBit >= dollarBit',
  'displays :: Int -> Bool', 'displays n = n >= displayBit',
  'undelimited :: Int -> Int', 'undelimited n = mod n dollarBit',
  'declared :: (Bool, Bool, Bool) -> Int',
  'declared (inline, display, _) = (if inline then dollarBit else 0) + (if display then displayBit else 0)',
  'nested :: (Bool, Bool, Bool) -> Bool', 'nested (_, _, inString) = inString',
].join('\n');
const indentRule = ast?.rules.find(rule => rule.name === 'Ind');
const indentFullyProved = helpersProved && indentRule?.params.length === 1 && indentRule.params[0] === 'n' &&
  indentRule.templateParams.length === 0 && indentRule.alts.length === 2 &&
  describeItems(indentRule.alts[0].items) === '&{ col n == 0 }' &&
  describeItems(indentRule.alts[1].items) === "' ' Ind(n - 1)" &&
  indentRule.alts.every(alt => alt.action?.trim() === '()' && alt.constructor === null);
const textRuns = new Map([
  ['Text', "(![\\[\\\\\\n] !'\\r\\n' !'%%' .)+"],
  ['SlotText', "(![\\[\\\\\\n|\\]] !'\\r\\n' !'%%' .)+"],
  ['CellText', "(![\\[\\\\\\n|] !'\\r\\n' !'%%' .)+"],
  ['LineTextWord', "(![ \\t\\n\\[\\\\] !'%%' .)+"],
  ['DollarText', "(![\\[\\\\\\n$] !'\\r\\n' !'%%' .)+"],
  ['DollarSlotText', "(![\\[\\\\\\n|\\]$] !'\\r\\n' !'%%' .)+"],
  ['DollarCellText', "(![\\[\\\\\\n|$] !'\\r\\n' !'%%' .)+"],
  ['DollarWord', "(![ \\t\\n\\[\\\\$] !'%%' .)+"],
]);
function singleUnitRuleMatches(rule, expected) {
  return rule?.params.length === 0 && rule.templateParams.length === 0 && rule.alts.length === 1 &&
    rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null &&
    describeItems(rule.alts[0].items) === expected;
}
const attributedBranches = ['Heading', 'BulletList', 'OrderedList', 'DefList', 'Table', 'Quote', 'ProseBlock', 'CodeBlock', 'DisplayMath', 'OpenDisplay', 'Paragraph'];
const blockBranches = ['BadIndent', 'OrphanDef', 'ReservedBlock', 'SeparatorLine', 'BlockGroup', ...attributedBranches];
const blockDispatch = new Map([
  ['AttributedBlock', '(' + attributedBranches.map(name => name + '(ind)').join(' / ') + ')'],
  ['Block', '(' + blockBranches.map(name => name + '(ind)').join(' / ') + ')^block'],
]);
const indentedLabels = new Map([
  ['BadIndent', 'Ind(ind) &Deeper(ind) (&{ False } [ \\t])^indent'],
  ['OrphanDef', "Ind(ind) &'=:' (&{ False } '=:')^def_orphan"],
  ['ReservedBlock', "Ind(ind) &'@!' (&{ False } '@!')^reserved"],
]);
// LexicalTotal preserves complete optional groups and the identifier guard;
// digit/name runs have arbitrary-input maximal-prefix proofs.
const lexicalRules = new Map([
  ['Number', "[0-9]+ ('.' [0-9]+)? ('e' [+\\-]? [0-9]+)?"],
  ['Ident', "[a-z] [a-z0-9\\-]* ('.' [a-z] [a-z0-9\\-]*)? !('.' [a-z])"],
  ['ES', '(Ws? ExprComment)* Ws?'],
]);
const expressionComments = ast?.rules.find(r => r.name === 'ExprComment');
const expressionCommentsProved = orderedRefNames.has('ExprComment') && expressionComments?.params.length === 0 &&
  expressionComments.alts.length === 2 && describeItems(expressionComments.alts[0].items) === 'ProofComment' &&
  describeItems(expressionComments.alts[1].items) === 'Comment';
// TableDelimiterTotal proves the canonical delimiter for every input and the
// row's indentation, one-or-more repetition, trailing pipe and whitespace.
const delimiterProved = spUsesWs && lineLeavesProved && singleUnitRuleMatches(
  ast?.rules.find(r => r.name === 'Delim'), "Sp ':'? '-'+ ':'? Sp");
const tableDelimiterRule = ast?.rules.find(r => r.name === 'TableDelimiter');
const tableDelimiterProved = delimiterProved && indentFullyProved &&
  literalNames.has('Pipe') && rule('Pipe') === "'|'" &&
  tableDelimiterRule?.params.length === 1 && tableDelimiterRule.params[0] === 'ind' &&
  tableDelimiterRule.templateParams.length === 0 && tableDelimiterRule.alts.length === 1 &&
  tableDelimiterRule.alts[0].action?.trim() === '()' && tableDelimiterRule.alts[0].constructor === null &&
  describeItems(tableDelimiterRule.alts[0].items) === 'Ind(ind) (Pipe Delim)+ Pipe Sp';
// SyntaxComposition proves these exact guarded sequences and repetitions.
function indentedUnitRuleMatches(r, expected) {
  return r?.params.length === 1 && r.params[0] === 'ind' && r.templateParams.length === 0 &&
    r.alts.length === 1 && r.alts[0].action?.trim() === '()' && r.alts[0].constructor === null &&
    describeItems(r.alts[0].items) === expected;
}
const expressionSpaceProved = lineLeavesProved && expressionCommentsProved &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'ES'), lexicalRules.get('ES'));
const variableProved = expressionSpaceProved && keywordFullyProved &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'ExprIdent'), '[a-zA-Z_] [a-zA-Z0-9_]*') &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'Dot'), "'.'") &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'VarExpr'), '!Keyword ExprIdent (ES Dot ES ExprIdent)*');
const proseSlotsProved = spUsesWs && lineLeavesProved &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'Colon'), "':'") &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'Pipe'), "'|'") &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'ProseSlot'), 'SlotInline(ind)*') &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'ProseSlots'), 'Sp Colon Sp ProseSlot(ind) (Sp Pipe Sp ProseSlot(ind))*');
const expectedBlockStarts = ["'---' Sp (Nl / !.)", "'#'", String.raw`'-' [ \t]`, String.raw`'+' [ \t]`,
  String.raw`'=' [ \t:]`, "'|'", "'```'", "'>' ([ \\t] / Nl / !.)", String.raw`'@' [a-z]`, "'@!'",
  '&{ displays ind } DisplayStart'];
const blockStartRule = ast?.rules.find(r => r.name === 'BlockStart');
const blockStartsProved = blockStartRule?.params.length === 1 && blockStartRule.params[0] === 'ind' &&
  blockStartRule.templateParams.length === 0 && blockStartRule.alts.length === expectedBlockStarts.length &&
  blockStartRule.alts.every((alt, index) => alt.action?.trim() === '()' && alt.constructor === null &&
    describeItems(alt.items) === expectedBlockStarts[index]);
// IndentedMarkerLine.div_line_total proves the ::: line (root ADR 0459) for
// every input, and fence_guard_outside/inside the guard of a continuation.
const divLineProved = lineLeavesProved && spUsesWs &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'DivLine'), "':::' Sp (Nl / !.)");
const continuationRule = ast?.rules.find(r => r.name === 'LineContinuation');
const continuationProved = lineLeavesProved && blankLineProved && indentFullyProved && blockStartsProved &&
  divLineProved && spUsesWs && continuationRule?.params.length === 1 && continuationRule.params[0] === 'ind' &&
  continuationRule.templateParams.length === 0 && continuationRule.alts.length === 3 &&
  continuationRule.alts.every(alt => alt.action?.trim() === '()' && alt.constructor === null) &&
  describeItems(continuationRule.alts[0].items) === '&{ inQuote ind } Nl Ind(ind) QuoteMark Ws !(Nl / !.)' &&
  describeItems(continuationRule.alts[1].items) === '&{ inProse ind } Nl !BlankLine !CodeClose(ind) Ind(ind)' &&
  describeItems(continuationRule.alts[2].items) === '&{ not (inQuote ind || inProse ind) } Nl !BlankLine Ind(ind) !BlockStart(ind) !(&{ inFence ind } DivLine)';
// ExpressionComposition retains every alternative, its priority, and both
// range_end labels. Label recovery and action/AST values remain unproved.
function unitAlternativesMatch(r, expected) {
  return r?.params.length === 0 && r.templateParams.length === 0 && r.type.trim() === '()' &&
    r.alts.length === expected.length && r.alts.every((alt, index) => alt.action?.trim() === '()' &&
      alt.constructor === null && describeItems(alt.items) === expected[index]);
}
const callProved = expressionSpaceProved &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'ExprIdent'), '[a-zA-Z_] [a-zA-Z0-9_]*') &&
  [['Dot', "'.'"], ['Comma', "','"], ['LParen', "'('"], ['RParen', "')'"]].every(([name, rhs]) =>
    singleUnitRuleMatches(ast?.rules.find(r => r.name === name), rhs)) &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'CallKwHead'), "ExprIdent ES Eq !'='") &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'CallKwArg'), 'CallKwHead ES Expr') &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'CallKwArgs'), 'CallKwArg (ES Comma ES CallKwArg)* ES (!Comma)^call_arg_order') &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'CallPosArg'), '!CallKwHead Expr') &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'CallPosArgs'), 'CallPosArg (ES Comma ES CallPosArg)*') &&
  unitAlternativesMatch(ast?.rules.find(r => r.name === 'CallArgs'), ['CallPosArgs (ES Comma ES CallKwArgs)?', 'CallKwArgs']) &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'CallExpr'), 'ExprIdent (ES Dot ES ExprIdent)? ES LParen ES (CallArgs ES)? RParen');
const expectedRanges = ["&'...' (&{ False } '...')^range_end", 'ReservedRange', 'AddExpr ES ReservedRange',
  "AddExpr ES RangeOp ES (AddExpr)^range_end (!(ES '..'))^range_end", 'CompareExpr'];
const rangeProved = expressionSpaceProved &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'RangeOp'), "'...'") &&
  unitAlternativesMatch(ast?.rules.find(r => r.name === 'AddExpr'), ['AddExpr ES AddOp ES MulExpr', 'MulExpr']) &&
  unitAlternativesMatch(ast?.rules.find(r => r.name === 'CompareExpr'), ['AddExpr ES CmpOp ES AddExpr', 'AddExpr']) &&
  unitAlternativesMatch(ast?.rules.find(r => r.name === 'RangeExpr'), expectedRanges);
// ReservedRangeTotal proves both guards and the always-failing label for
// every input. The suffix from the actual grammar is unreachable, including
// its two nested choices; no recognizer or action hypothesis is assumed.
const reservedRangeFullyProved = singleUnitRuleMatches(
  ast?.rules.find(r => r.name === 'ReservedRange'),
  "!'...' &'..' (&{ False } '..')^reserved_range (ES AddExpr)? (ES (ReservedRange / RangeOp (ES AddExpr)?))*");
// ArgumentsComposition preserves the positional/keyword split, comment
// repetitions and the labelled ordering/closing guards of these exact rules.
function paramUnitRuleMatches(r, param, expected) {
  return r?.params.join(', ') === param && r.templateParams.length === 0 &&
    r.alts.length === 1 && r.alts[0].action?.trim() === '()' && r.alts[0].constructor === null &&
    describeItems(r.alts[0].items) === expected;
}
function paramAlternativesMatch(r, param, expected) {
  return r?.params.join(', ') === param && r.templateParams.length === 0 &&
    r.type.trim() === '()' && r.alts.length === expected.length &&
    r.alts.every((alt, index) => alt.action?.trim() === '()' && alt.constructor === null &&
      describeItems(alt.items) === expected[index]);
}
const symbolLitProved = stringSupported &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'SymbolLit'), "':' (StringLit / [a-zA-Z_] [a-zA-Z0-9_\\-]*)");
const symbolCommandRule = ast?.rules.find(r => r.name === 'SymbolCommand');
// The names are only literals: which ones is of the grammar, and a new built-in
// command does not change the shape (root ADR 0874).
const nameListProved = name => {
  const r = ast?.rules.find(r => r.name === name);
  return r?.params.length === 0 && r.templateParams.length === 0 && r.type.trim() === '()' &&
    r.alts.length === 1 && r.alts[0].action?.trim() === '()' && r.alts[0].constructor === null &&
    /^\('[a-z\-]+'( \/ '[a-z\-]+')*\)$/.test(describeItems(r.alts[0].items));
};
const symbolCommandProved = nameListProved('SymbolInlineName') && nameListProved('BuiltinInlineName') &&
  symbolCommandRule?.params.length === 0 && symbolCommandRule.templateParams.length === 0 &&
  symbolCommandRule.type.trim() === 'Bool' && symbolCommandRule.alts.length === 2 &&
  symbolCommandRule.alts.every(alt => alt.constructor === null) &&
  symbolCommandRule.alts[0].action?.trim() === 'True' &&
  describeItems(symbolCommandRule.alts[0].items) === '!(!(SymbolInlineName ![a-z0-9.\\-]) BuiltinInlineName ![a-z0-9.\\-])' &&
  symbolCommandRule.alts[1].action?.trim() === 'False' &&
  describeItems(symbolCommandRule.alts[1].items) === '';
const blockSymbolCommandRule = ast?.rules.find(r => r.name === 'BlockSymbolCommand');
const blockSymbolCommandProved = nameListProved('SymbolBlockName') && nameListProved('BuiltinBlockName') &&
  blockSymbolCommandRule?.params.length === 0 &&
  blockSymbolCommandRule.templateParams.length === 0 && blockSymbolCommandRule.type.trim() === 'Bool' &&
  blockSymbolCommandRule.alts.length === 2 && blockSymbolCommandRule.alts.every(alt => alt.constructor === null) &&
  blockSymbolCommandRule.alts[0].action?.trim() === 'True' &&
  describeItems(blockSymbolCommandRule.alts[0].items) === '!(!(SymbolBlockName ![a-z0-9.\\-]) BuiltinBlockName ![a-z0-9.\\-])' &&
  blockSymbolCommandRule.alts[1].action?.trim() === 'False' &&
  describeItems(blockSymbolCommandRule.alts[1].items) === '';
const positionalProved = wordFullyProved && symbolLitProved &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'Eq'), "'='") &&
  unitAlternativesMatch(ast?.rules.find(r => r.name === 'Splat'), ["'**['", "'*['"]) &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'SplatArgument'), 'Splat ExprBody (RBr)^close') &&
  paramUnitRuleMatches(ast?.rules.find(r => r.name === 'Argument'), 'allowSymbol, ind', 'ArgValue(allowSymbol, ind)') &&
  paramAlternativesMatch(ast?.rules.find(r => r.name === 'ArgValue'), 'allowSymbol, ind',
    ['&{ allowSymbol } SymbolLit', 'StringLit', 'ExprCtx', 'ReservedBracket', 'InlineCommand(ind)', 'Word']) &&
  paramAlternativesMatch(ast?.rules.find(r => r.name === 'PosArg'), 'allowSymbol, ind',
    ["&{ allowSymbol } Ws &SymbolLit Argument(True, ind)", "Sp !'%%' !(Word Eq) !'**[' SplatArgument", "Sp !'%%' !(Word Eq) !Splat Argument(False, ind)"]);
const argumentListProved = positionalProved && spUsesWs && lineLeavesProved &&
  unitAlternativesMatch(ast?.rules.find(r => r.name === 'ArgComment'), ['ProofComment', 'Comment']) &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'KeywordArgument'), 'Word Eq ArgValue(True, ind)') &&
  indentedAlternativesMatch(ast?.rules.find(r => r.name === 'KwArg'), ['KeywordArgument(ind)', "&'**[' SplatArgument"]) &&
  paramUnitRuleMatches(ast?.rules.find(r => r.name === 'Arguments'), 'allowSymbol, ind',
    '(Sp ArgComment)* (PosArg(allowSymbol, ind) (Sp ArgComment)*)* (Sp KwArg(ind) (Sp ArgComment)*)* (!PosArg(allowSymbol, ind))^arg_order');
const nestedCharProved = unitAlternativesMatch(ast?.rules.find(r => r.name === 'NestedChar'),
  [String.raw`'\\' .`, String.raw`!["\\\n] !'\r\n' .`]);
const codeCommandRule = ast?.rules.find(r => r.name === 'CodeCommand');
const codeCommandProved = codeCommandRule?.params.length === 0 && codeCommandRule.templateParams.length === 0 &&
  codeCommandRule.type.trim() === 'Bool' && codeCommandRule.alts.length === 2 &&
  codeCommandRule.alts.every(alt => alt.constructor === null) &&
  codeCommandRule.alts[0].action?.trim() === 'True' &&
  describeItems(codeCommandRule.alts[0].items) === "&('code' ![a-z0-9.\\-])" &&
  codeCommandRule.alts[1].action?.trim() === 'False' && describeItems(codeCommandRule.alts[1].items) === '';
const inlineCommandProved = codeCommandProved && argumentListProved && symbolCommandProved && proseSlotsProved &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'Ident'), lexicalRules.get('Ident')) &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'LBr'), "'['") &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'RBr'), "']'") &&
  indentedAlternativesMatch(ast?.rules.find(r => r.name === 'InlineCommand'), ['MathCommand(ind)', 'NamedCommand(ind)']) &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'NamedCommand'),
    'LBr !MathHead symbols:SymbolCommand code:CodeCommand Ident Arguments(symbols, delimiters ind) ProseSlots(if code then undelimited ind else ind)? (Sp RBr)^close');
// BlockComposition keeps the guarded paragraph/term sequences and the
// code fence's closing lookahead/repetition/label in their canonical order.
function indentedAlternativesMatch(r, expected) {
  return r?.params.length === 1 && r.params[0] === 'ind' && r.templateParams.length === 0 &&
    r.type.trim() === '()' && r.alts.length === expected.length &&
    r.alts.every((alt, index) => alt.action?.trim() === '()' && alt.constructor === null &&
      describeItems(alt.items) === expected[index]);
}
const headInlineBranches = ['Escape', 'ProofComment', 'Comment', 'ExprCtx', 'ReservedBracket',
  'InlineCommand(ind)', 'BadBracket', 'BadBreak', 'InlineText(ind)'];
const inlineBranches = ['Escape', 'HardBreak(ind)', ...headInlineBranches.slice(1), 'LineContinuation(ind)'];
const paragraphProved = indentFullyProved && lineLeavesProved && blockStartsProved && inlineCommandProved &&
  indentedAlternativesMatch(ast?.rules.find(r => r.name === 'Inline'), inlineBranches) &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'Paragraph'),
    String.raw`Ind(ind) ![ \t] !BlockStart(ind) Inline(ind)+ (Nl / !.)`);
const definitionTermProved = indentFullyProved && lineLeavesProved && inlineCommandProved &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'TermMark'), "'='") &&
  indentedAlternativesMatch(ast?.rules.find(r => r.name === 'HeadInline'), headInlineBranches) &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'DefTerm'),
    'Ind(ind) TermMark Ws HeadInline(deeper ind)+ (Nl / !.)');
const codeBlockProved = indentFullyProved && lineLeavesProved && argumentListProved && codeLineFullyProved &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'Fence'), "'```'") &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'Lang'), String.raw`[a-zA-Z0-9_+\-]+`) &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'CodeClose'), 'Ind(ind) Fence Sp (Nl / !.)') &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'CodeBlock'),
    'Ind(ind) Fence !(ProseLang Sp Nl) Lang? Arguments(False, delimiters ind) Sp Nl (!CodeClose(ind) CodeLine)* (CodeClose(ind))^code_close');
const quoteMarkProved = lineLeavesProved &&
  singleUnitRuleMatches(ast?.rules.find(r => r.name === 'QuoteMark'), "'>' &([ \\t] / Nl / !.)");
const quoteProved = quoteMarkProved && indentFullyProved && spUsesWs && lineLeavesProved &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'QuoteGap'), 'Ind(ind) QuoteMark Sp (Nl / !.)') &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'QuoteParagraph'), 'Ind(ind) QuoteMark Ws Inline(quoted ind)+ (Nl / !.)') &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'Quote'), '(QuoteGap(ind) / QuoteParagraph(ind))+');
const proseLangProved = singleUnitRuleMatches(ast?.rules.find(r => r.name === 'ProseLang'), "('quote' / 'prose') ![a-zA-Z0-9_+\\-]");
const proseBlockProved = proseLangProved && indentFullyProved && spUsesWs && lineLeavesProved &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'ProseParagraph'), 'Ind(ind) Sp Inline(prosed ind)+ (Nl / !.)') &&
  indentedUnitRuleMatches(ast?.rules.find(r => r.name === 'ProseBlock'),
    'Ind(ind) Fence ProseLang Sp Nl (BlankLines? !CodeClose(ind) ProseParagraph(ind))* BlankLines? (CodeClose(ind))^code_close');
// FormulaComposition, FormulaCapture and TextRunTotal prove these rules of
// root ADR 0784 to 0787 for every input, indentation and environment. A rule
// with a changed parameter, action, alternative or order is reported again.
const formulaShapes = new Map([
  ['InlineText', ['ind', '&{ not (dollars ind) } Text', '&{ dollars ind } (DollarPart(ind) / DollarText)']],
  ['MathCommand', ['ind', 'LBr &MathHead MathName (Sp MathAlt)? Sp Colon Sp MathBody(ind) (Sp RBr)^math_close']],
  ['MathHead', ['', "'math' ([ \\t]+ MathAlt)? Sp ':'"]],
  ['MathBody', ['ind', '(MathText / MathGroup(ind) / LineContinuation(ind))*']],
  ['MathGroup', ['ind', 'MathOpen MathBody(ind) MathClose']],
  ['MathText', ['', String.raw`('\\' [ \t] / ![ \t\[\]\n] !'\r\n' . / [ \t]+ !']')+`]],
  ['MathClose', ['', "Sp ']'"]],
  ['DollarMath', ['ind', 'Dollar Sp (DollarTeX / LineContinuation(ind))* Sp Dollar']],
  ['DollarTeX', ['', String.raw`('\\' '\\'? [ \t] / '\\' !Nl . / '\\' &Nl / ![ \t$\\\n] !'\r\n' . / [ \t]+ !'$')+`]],
  ['Deeper', ['ind', String.raw`!(&{ displays ind } DisplayStart) [ \t]`]],
  ['DisplayMath', ['ind', '&{ displays ind } Ind(ind) extra:Spaces DisplayBody(ind + extra)']],
  ['DisplayBody', ['ind', 'DisplayMark Sp Nl (!DisplayClose(ind) !BlankLine DisplayLine Nl)* DisplayClose(ind)',
    'DisplayMark DisplayTeX? DisplayEnd']],
  ['DisplayClose', ['ind', 'Ind(ind) DisplayEnd']],
  ['DisplayEnd', ['', 'DisplayMark Sp (Nl / !.)']],
  ['OpenDisplay', ['ind', '&{ displays ind } Ind(ind) Spaces DisplayEnd']],
  ['DisplayStart', ['', "' '* DisplayMark (DisplayTeX? DisplayMark)? Sp (Nl / !.)"]],
  ['DisplayLine', ['', '(!Nl .)+']],
  ['DisplayTeX', ['', "(!DisplayEnd !Nl (!'$$' . / '$' &DisplayEnd))+"]],
  ['SlotInline', ['ind', 'Escape', 'HardBreak(ind)', 'ProofComment', 'Comment', 'ExprCtx', 'ReservedBracket',
    'InlineCommand(ind)', 'BadBracket', 'BadBreak', '&{ not (dollars ind) } SlotText',
    '&{ dollars ind } (DollarPart(ind) / DollarSlotText)', 'LineContinuation(ind)']],
  ['LineTextArgument', ['ind', 'ExprCtx', 'ReservedBracket', 'InlineCommand(ind)', 'BadBracket', 'Escape',
    '&{ not (dollars ind) } LineTextWord', '&{ dollars ind } (DollarPart(ind) / DollarWord)']],
  ['CellInline', ['ind', 'Escape', 'Comment', 'ExprCtx', 'ReservedBracket', 'InlineCommand(ind)', 'BadBracket',
    'BadBreak', '&{ not (dollars ind) } CellText', '&{ dollars ind } (DollarPart(ind) / DollarCellText)']],
]);
const spacesRule = ast?.rules.find(r => r.name === 'Spaces');
const spacesProved = spacesRule?.params.length === 0 && spacesRule.templateParams.length === 0 &&
  spacesRule.type.trim() === 'Int' && spacesRule.alts.length === 2 &&
  spacesRule.alts.every(alt => alt.constructor === null) &&
  spacesRule.alts[0].action?.trim() === 'n + 1' && describeItems(spacesRule.alts[0].items) === "' ' n:Spaces" &&
  spacesRule.alts[1].action?.trim() === '0' && describeItems(spacesRule.alts[1].items) === "!' '";
function formulaProved(rule) {
  if (rule.name === 'Spaces') return spacesProved;
  const [params, ...alternatives] = formulaShapes.get(rule.name) ?? [];
  return params !== undefined && helpersProved && nlProved && spUsesWs && spacesProved &&
    rule.type.trim() === '()' && rule.templateParams.length === 0 && rule.params.join(', ') === params &&
    rule.alts.length === alternatives.length && rule.alts.every((alt, index) =>
      alt.action?.trim() === '()' && alt.constructor === null && describeItems(alt.items) === alternatives[index]);
}
if (!fragment && ast) {
  for (const rule of ast.rules) {
    if (formulaProved(rule)) continue;
    if (rule.name === 'BlockStart' && blockStartsProved) continue;
    if (paragraphProved && rule.name === 'Paragraph') continue;
    if (definitionTermProved && rule.name === 'DefTerm') continue;
    if (codeBlockProved && rule.name === 'CodeBlock') continue;
    if (quoteMarkProved && rule.name === 'QuoteMark') continue;
    if (quoteProved && (rule.name === 'Quote' || rule.name === 'QuoteGap' || rule.name === 'QuoteParagraph')) continue;
    if (proseLangProved && rule.name === 'ProseLang') continue;
    if (proseBlockProved && (rule.name === 'ProseBlock' || rule.name === 'ProseParagraph')) continue;
    if (positionalProved && (rule.name === 'PosArg' || rule.name === 'ArgValue' || rule.name === 'Argument')) continue;
    if (argumentListProved && (rule.name === 'Arguments' || rule.name === 'KeywordArgument')) continue;
    if (symbolLitProved && rule.name === 'SymbolLit') continue;
    if (symbolCommandProved && ['SymbolCommand', 'SymbolInlineName', 'BuiltinInlineName'].includes(rule.name)) continue;
    if (blockSymbolCommandProved && ['BlockSymbolCommand', 'SymbolBlockName', 'BuiltinBlockName'].includes(rule.name)) continue;
    if (inlineCommandProved && (rule.name === 'NamedCommand' || rule.name === 'CodeCommand')) continue;
    if (callProved && (rule.name === 'CallExpr' || rule.name === 'CallArgs' || rule.name === 'CallPosArgs' ||
        rule.name === 'CallPosArg' || rule.name === 'CallKwArgs' || rule.name === 'CallKwHead' || rule.name === 'CallKwArg')) continue;
    if (rangeProved && rule.name === 'RangeExpr') continue;
    if (reservedRangeFullyProved && rule.name === 'ReservedRange') continue;
    if (variableProved && rule.name === 'VarExpr') continue;
    if (proseSlotsProved && rule.name === 'ProseSlots') continue;
    if (continuationProved && rule.name === 'LineContinuation') continue;
    if (divLineProved && rule.name === 'DivLine') continue;
    if (lexicalRules.has(rule.name) && singleUnitRuleMatches(rule, lexicalRules.get(rule.name)) &&
        (rule.name !== 'ES' || (lineLeavesProved && expressionCommentsProved))) continue;
    if (delimiterProved && rule.name === 'Delim') continue;
    if (tableDelimiterProved && rule.name === 'TableDelimiter') continue;
    if (lineLeavesProved && rule.params.length === 0 && rule.templateParams.length === 0 &&
        rule.alts.every(alt => alt.action?.trim() === '()' && alt.constructor === null)) {
      if (rule.name === 'BlankLine' && blankLineProved) continue;
      if (rule.name === 'BlankLines' && blankLineProved && rule.alts.length === 1 &&
          describeItems(rule.alts[0].items) === 'BlankLine+') continue;
      if (rule.name === 'ParaEnd' && paraEndProved) continue;
      if (rule.name === 'SkippedExpr' && paraEndProved &&
          singleUnitRuleMatches(rule, "(!']' !ParaEnd .)*")) continue;
      if (rule.name === 'Rest' && paraEndProved &&
          singleUnitRuleMatches(rule, '(!ParaEnd .)*')) continue;
      if ((rule.name === 'Comment' || rule.name === 'ProofComment') && paraEndProved && rule.alts.length === 1) {
        const opening = rule.name === 'Comment' ? "'%%'" : "'%%='";
        if (describeItems(rule.alts[0].items) === opening + " (!'%%' !ParaEnd .)* ('%%')^comment_close") continue;
      }
      if (rule.name === 'EOL' && spUsesWs &&
          rule.alts.length === 1 && describeItems(rule.alts[0].items) === 'Sp (Nl / !.)') continue;
    }
    if (textRuns.has(rule.name) && singleUnitRuleMatches(rule, textRuns.get(rule.name))) continue;
    if (rule.name === 'ExprIdent' && rule.params.length === 0 && rule.templateParams.length === 0 &&
        rule.alts.length === 1 && rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null &&
        describeItems(rule.alts[0].items) === '[a-zA-Z_] [a-zA-Z0-9_]*') continue;
    if (rule.name === 'ListMark' && listMarkersProved && rule.params.length === 1 && rule.params[0] === 'ordered' &&
        rule.templateParams.length === 0 && rule.alts.length === 2 &&
        rule.alts.every(alt => alt.action?.trim() === '()' && alt.constructor === null) &&
        describeItems(rule.alts[0].items) === '&{ ordered == 0 } BulletMark' &&
        describeItems(rule.alts[1].items) === '&{ ordered == 1 } OrderedMark') continue;
    if (blockDispatch.has(rule.name) && rule.params.length === 1 && rule.params[0] === 'ind' &&
        rule.templateParams.length === 0 && rule.alts.length === 1 && rule.alts[0].action?.trim() === '()' &&
        rule.alts[0].constructor === null && describeItems(rule.alts[0].items) === blockDispatch.get(rule.name)) continue;
    // LeftRecursionTotal.generated_binary_growth checks the full generated rule, including the seed.
    if ((rule.name === 'AddExpr' || rule.name === 'MulExpr') && rule.params.length === 0 &&
        rule.templateParams.length === 0 && rule.alts.length === 2 &&
        rule.alts.every(alt => alt.action?.trim() === '()' && alt.constructor === null)) {
      const [op, operand] = rule.name === 'AddExpr' ? ['AddOp', 'MulExpr'] : ['MulOp', 'UnaryExpr'];
      if (describeItems(rule.alts[0].items) === [rule.name, 'ES', op, 'ES', operand].join(' ') &&
          describeItems(rule.alts[1].items) === operand) continue;
    }
    if ((rule.name === 'ExprCtx' || rule.name === 'SplatArgument') &&
        singleUnitRuleMatches(ast.rules.find(r => r.name === 'RBr'), "']'")) {
      const opening = rule.name === 'ExprCtx' ? 'ExprOpen' : 'Splat';
      if (singleUnitRuleMatches(rule, opening + ' ExprBody (RBr)^close')) continue;
    }
    if (rule.name === 'TableCellAndPipe' && indentedUnitRuleMatches(rule, 'Pipe TableCell(ind) &(Pipe)') &&
        singleUnitRuleMatches(ast.rules.find(r => r.name === 'Pipe'), "'|'")) continue;
    if (rule.name === 'KwArg' && rule.params.length === 1 && rule.params[0] === 'ind' && rule.templateParams.length === 0 &&
        rule.alts.length === 2 && rule.alts.every(alt => alt.action?.trim() === '()' && alt.constructor === null) &&
        describeItems(rule.alts[0].items) === 'KeywordArgument(ind)' &&
        describeItems(rule.alts[1].items) === "&'**[' SplatArgument") continue;
    if (rule.name === 'ArrayExpr' || rule.name === 'HashExpr') {
      const [left, element, right] = rule.name === 'ArrayExpr' ? ['LBr', 'Expr', 'RBr'] : ['LBrace', 'HashEntry', 'RBrace'];
      if (singleUnitRuleMatches(rule, left + ' ES (' + element + ' ES (Comma ES ' + element + ' ES)*)? ' + right)) continue;
    }
    if (rule.name === 'HashEntry' && singleUnitRuleMatches(rule, '(ExprIdent / StringLit) ES Colon ES Expr')) continue;
    if (rule.name === 'ExprBody' && singleUnitRuleMatches(rule, 'ES (Expr)^expr ES')) continue;
    if (rule.name === 'TableCell' && indentedUnitRuleMatches(rule, 'CellInline(ind)*')) continue;
    if (rule.name === 'SkippedArgs' && singleUnitRuleMatches(rule, '(PosArg(False, declared _env))+')) continue;
    if (rule.name === 'SkippedCallArgs' && singleUnitRuleMatches(rule, '(ES Comma ES (CallKwArg / Expr)?)+')) continue;
    if (rule.name === 'LineTextName' && singleUnitRuleMatches(rule, "('caption' / 'toc-title') ![a-z0-9.\\-]")) continue;
    if (rule.name === 'LineTextQuoted' && lineLeavesProved && stringSupported &&
        singleUnitRuleMatches(rule, '&{ not (nested _env) } StringLit &([ \\t] / Nl / !.)')) continue;
    if (rule.name === 'LineText' && spUsesWs && lineLeavesProved && stringSupported &&
        indentedUnitRuleMatches(rule, '(Ws (LineTextQuoted / LineTextPart(ind)+))+')) continue;
    if (rule.name === 'BlockProse' && spUsesWs && lineLeavesProved &&
        indentedAlternativesMatch(rule, ['Ws HeadInline(ind)*', '&(Sp (Nl / !.))'])) continue;
    if (rule.name === 'ProseSlot' && rule.params.length === 1 && rule.params[0] === 'ind' &&
        rule.templateParams.length === 0 && rule.alts.length === 1 && rule.alts[0].action?.trim() === '()' &&
        rule.alts[0].constructor === null && describeItems(rule.alts[0].items) === 'SlotInline(ind)*') continue;
    if ((rule.name === 'DefNew' || rule.name === 'CodeClose') && indentFullyProved &&
        lineLeavesProved && spUsesWs && rule.params.length === 1 && rule.params[0] === 'ind' &&
        rule.templateParams.length === 0 && rule.alts.length === 1 && rule.alts[0].action?.trim() === '()' &&
        rule.alts[0].constructor === null) {
      const [marker, literal] = rule.name === 'DefNew' ? ['NewDefMark', "'=:'"] : ['Fence', "'```'"];
      if (singleUnitRuleMatches(ast.rules.find(r => r.name === marker), literal) &&
          describeItems(rule.alts[0].items) === 'Ind(ind) ' + marker + ' Sp (Nl / !.)') continue;
    }
    // IndentedMarkerLine.separator_total proves the separator line for every input.
    if (rule.name === 'SeparatorLine' && indentFullyProved && lineLeavesProved && spUsesWs &&
        rule.params.length === 1 && rule.params[0] === 'ind' && rule.templateParams.length === 0 &&
        rule.alts.length === 1 && rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null &&
        describeItems(rule.alts[0].items) === "Ind(ind) '---' EOL" &&
        rule.alts[0].items[2].expr.tag === 'ref' && ast.rules.some(r => r.name === 'EOL' &&
          r.alts.length === 1 && describeItems(r.alts[0].items) === 'Sp (Nl / !.)')) continue;
    if (indentedLabels.has(rule.name) && rule.params.length === 1 && rule.params[0] === 'ind' &&
        rule.templateParams.length === 0 && rule.alts.length === 1 && rule.alts[0].action?.trim() === '()' &&
        rule.alts[0].constructor === null && describeItems(rule.alts[0].items) === indentedLabels.get(rule.name) &&
        indentFullyProved) continue;
    // ListCompositionTotal.generated_list proves both canonical wrappers for
    // arbitrary input/fuel, preserving recursive child results without assuming
    // success. Recursive ListItem semantics and AST actions stay separate.
    if ((rule.name === 'BulletList' || rule.name === 'OrderedList') &&
        rule.params.length === 1 && rule.params[0] === 'ind' &&
        rule.templateParams.length === 0 && rule.alts.length === 1 &&
        rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null) {
      const ordered = rule.name === 'OrderedList' ? '1' : '0';
      if (describeItems(rule.alts[0].items) ===
          `ListItem(ind, ${ordered}) (BlankLines? ListItem(ind, ${ordered}))*`) continue;
    }
    // DefinitionCompositionTotal checks these complete wrappers against the
    // generated AST for arbitrary input/indent/fuel, including child failures.
    const definitionShapes = new Map([
      ['DefList', "DefGroup(ind) (BlankLines? &(Ind(ind) '=' [ \\t]) DefGroup(ind))*"],
      ['DefGroup', 'DefTerm(ind)+ DefBody(ind) (BlankLines? DefNew(ind) DefBody(ind))*'],
      ['DefBody', '&(Ind(deeper ind) !Deeper(ind) !BlankLine .) Block(deeper ind) (BlankLines? &(Ind(deeper ind) !Deeper(ind) !BlankLine .) Block(deeper ind))*'],
    ]);
    if (definitionShapes.has(rule.name) && rule.params.length === 1 && rule.params[0] === 'ind' &&
        rule.templateParams.length === 0 && rule.alts.length === 1 &&
        rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null &&
        describeItems(rule.alts[0].items) === definitionShapes.get(rule.name)) continue;
    // BlockSequenceTotal proves the complete guarded repetition wrappers.
    const blockSequenceShapes = new Map([
      ['Blocks', 'Block(ind) (BlankLines? &(Ind(ind) !BlankLine .) Block(ind))*'],
      ['ItemTail', '(BlankLines? &(Ind(ind) !Deeper(ind) !BlankLine .) Block(ind))*'],
      ['DivBlocks', '(BlankLines? !(Ind(ind) DivLine) &(Ind(ind) !Deeper(ind) !BlankLine .) Block(ind))*'],
    ]);
    if (blockSequenceShapes.has(rule.name) && rule.params.length === 1 && rule.params[0] === 'ind' &&
        rule.templateParams.length === 0 && rule.alts.length === 1 &&
        rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null &&
        describeItems(rule.alts[0].items) === blockSequenceShapes.get(rule.name)) continue;
    // FileCompositionTotal preserves optional trivia, the nonempty guard,
    // and arbitrary child results of the exact generated File wrapper.
    if (rule.name === 'File' && rule.params.length === 0 && rule.templateParams.length === 0 &&
        rule.alts.length === 1 && rule.alts[0].action?.trim() === '()' &&
        rule.alts[0].constructor === null &&
        describeItems(rule.alts[0].items) === 'BlankLines? (&. Blocks(declared _env) BlankLines?)?') continue;
    // BodyDispatchTotal keeps the old indented-body recognizer and ordered
    // fenced/implicit body dispatch, without assuming successful children.
    if ((rule.name === 'CommandBody' || rule.name === 'GroupBody') && rule.type === '()' &&
        rule.params.length === 1 && rule.params[0] === 'ind' && rule.templateParams.length === 0 &&
        rule.alts.every(alt => alt.action?.trim() === '()' && alt.constructor === null)) {
      const expected = rule.name === 'CommandBody'
        ? ['&(Ind(deeper ind) !Deeper(ind) !BlankLine .) Blocks(deeper ind)']
        : ['Div(ind)', '&(Ind(ind) !BlockCommandStart !DivLine !Deeper(ind) !BlankLine) AttributedBlock(ind)'];
      if (rule.alts.length === expected.length &&
          rule.alts.every((alt, index) => describeItems(alt.items) === expected[index])) continue;
    }
    // BlockRemainderTotal checks the complete item/fence sequence, including
    // the parameterized inline run and both legal fence endings.
    const blockRemainderShapes = new Map([
      ['ListItem', 'Ind(ind) ListMark(ordered) Ws Inline(deeper ind)+ (Nl / !.) ItemTail(deeper ind)'],
      ['Div', 'Ind(ind) DivMark Sp (Nl / !.) DivBlocks(fenced ind) (BlankLines? Ind(ind) DivMark Sp (Nl / !.) / DivEnd(ind))'],
      ['DivEnd', '&(BlankLines? (!. / !(Ind(ind) !Deeper(ind))))'],
    ]);
    if (blockRemainderShapes.has(rule.name) && rule.type === '()' && rule.templateParams.length === 0 &&
        rule.alts.length === 1 && rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null) {
      const params = rule.name === 'ListItem' ? ['ind', 'ordered'] : ['ind'];
      if (rule.params.length === params.length && rule.params.every((param, index) => param === params[index]) &&
          describeItems(rule.alts[0].items) === blockRemainderShapes.get(rule.name)) continue;
    }
    // The recovery modules prove ordered dispatch, the outer body scan and
    // the actual nested bracket alternative without assuming child results.
    if (rule.name === 'SkippedReserved' && rule.params.length === 0 && rule.templateParams.length === 0 &&
        rule.alts.length === 4 && rule.alts.every(alt => alt.action?.trim() === '()' && alt.constructor === null)) {
      const shapes = ["'[!' ReservedBracketBody ']'", "'[!'", "'@!' (!Nl .)*", "'..'"];
      if (rule.alts.every((alt, index) => describeItems(alt.items) === shapes[index])) continue;
    }
    if (rule.name === 'ReservedBracketBody' && rule.params.length === 0 && rule.templateParams.length === 0 &&
        rule.alts.length === 1 && rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null &&
        describeItems(rule.alts[0].items) === "('\\\\' !Nl . / '%%' (!'%%' !Nl .)* '%%' / '[' ReservedBracketBody ']' / ![\\[\\]\\\\\\n] !'\\r\\n' .)*") continue;
    if (rule.name === 'TableRow' && rule.type === 'Int' && rule.params.length === 1 && rule.params[0] === 'ind' &&
        rule.templateParams.length === 0 && rule.alts.length === 1 && rule.alts[0].constructor === null &&
        rule.alts[0].action?.trim() === 'length cs' &&
        describeItems(rule.alts[0].items) === 'Ind(ind) cs:TableCellAndPipe(delimiters ind)+ Pipe Sp RowBreak?') continue;
    if (rule.name === 'BlockCommand' && rule.type === 'Bool' && rule.params.length === 1 && rule.params[0] === 'ind' &&
        rule.templateParams.length === 0 && rule.alts.length === 3 && rule.alts.every(alt => alt.constructor === null) &&
        rule.alts[0].action?.trim() === 'False' &&
        rule.alts[1].action?.trim() === 'maybe False (const True) b' &&
        rule.alts[2].action?.trim() === 'maybe False (const True) b' &&
        describeItems(rule.alts[0].items) === 'Ind(ind) At SetIdent Ws SetName Sp Eq ExprBody (Nl / !.)' &&
        describeItems(rule.alts[1].items) === 'Ind(ind) At &LineTextName Ident LineText(delimiters ind)? Sp (Nl / !.) b:CommandBody(ind)?' &&
        describeItems(rule.alts[2].items) === 'Ind(ind) At symbols:BlockSymbolCommand Ident Arguments(symbols, delimiters ind) (Sp Colon BlockProse(ind))? Sp (Nl / !.) b:CommandBody(ind)?') continue;
    if ((rule.name === 'Table' || rule.name === 'TableBodyRow') && rule.type === '()' &&
        rule.templateParams.length === 0 && rule.alts.length === 1 && rule.alts[0].constructor === null &&
        rule.alts[0].action?.trim() === '()') {
      const params = rule.name === 'Table' ? ['ind'] : ['ind', 'h'];
      const shape = rule.name === 'Table'
        ? 'h:TableRow(ind) Nl (TableDelimiter(ind))^table_delimiter TableBodyRow(ind, h)* (!(Nl Ind(ind) Pipe))^table_row (Nl / !.)'
        : 'Nl r:TableRow(ind) (&{ r == h })^table_cells';
      if (rule.params.length === params.length && rule.params.every((param, index) => param === params[index]) &&
          describeItems(rule.alts[0].items) === shape) continue;
    }
    // BlockGroupCompositionTotal connects the captured Bool collector and
    // the last-command guard; recursive children remain symbolic.
    if (rule.name === 'BlockGroup' && rule.type === '()' &&
        rule.params.length === 1 && rule.params[0] === 'ind' && rule.templateParams.length === 0 &&
        rule.alts.length === 1 && rule.alts[0].constructor === null && rule.alts[0].action?.trim() === '()' &&
        describeItems(rule.alts[0].items) === 'cs:BlockCommand(ind)+ (&{ or (take 1 (reverse cs)) } / GroupBody(ind) / !(Ind(ind) DivLine))') continue;
    if (rule.name === 'Ind' && indentFullyProved) continue;
    if (rule.name === 'StringLit' && stringSupported && stringEscapeFirst &&
        unitAlternativesMatch(rule, string.split(/ \/ (?=&\{ nested)/)) &&
        nestedCharProved) continue;
    if (rule.name === 'NestedChar' && nestedCharProved) continue;
    if (wordFullyProved && rule.name === 'Word') continue;
    if (mulOpFullyProved && rule.name === 'MulOp') continue;
    if (keywordFullyProved && rule.name === 'Keyword') continue;
    if (blockCommandStartFullyProved && rule.name === 'BlockCommandStart') continue;
    if (skipAllFullyProved && rule.name === 'SkipAll') continue;
    if (skipLineFullyProved && rule.name === 'SkipLine') continue;
    if (codeLineFullyProved && rule.name === 'CodeLine') continue;
    if (reservedBracketFullyProved && rule.name === 'ReservedBracket') continue;
    if (setIdentFullyProved && rule.name === 'SetIdent') continue;
    if (tooDeepFullyProved && rule.name === 'Heading' && rule.params.length === 1 &&
        rule.params[0] === 'ind' && rule.templateParams.length === 0 && rule.alts.length === 1 &&
        rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null &&
        describeItems(rule.alts[0].items) === 'Ind(ind) HashMark (TooDeep / Ws HeadInline(ind)* EOL)') continue;
    if (tooDeepFullyProved && rule.name === 'TooDeep') continue;
    if (nlProved && rule.name === 'Nl') continue;
    if (badBreakFullyProved && rule.name === 'RowBreak' &&
        singleUnitRuleMatches(rule, String.raw`&('\\' (Nl / !.)) BadBreak`)) continue;
    if (badBreakFullyProved && rule.name === 'BadBreak') continue;
    if (badBracketFullyProved && rule.name === 'BadBracket') continue;
    if (backslashFullyProved && rule.name === 'HardBreak' && rule.params.length === 1 &&
        rule.params[0] === 'ind' && rule.templateParams.length === 0 && rule.alts.length === 1 &&
        rule.alts[0].action?.trim() === '()' && rule.alts[0].constructor === null &&
        describeItems(rule.alts[0].items) === 'Backslash LineContinuation(ind) &.') continue;
    if (backslashFullyProved && rule.name === 'Backslash') continue;
    if (escapeFullyProved && rule.name === 'Escape') continue;
    if (literalNames.has(rule.name)) continue;
    if (classPlusNames.has(rule.name)) continue;
    if (optionalRefNames.has(rule.name)) continue;
    if (orderedLiteralNames.has(rule.name)) continue;
    if (orderedRefNames.has(rule.name)) continue;
    let index = 0;
    const report = (items, line) => {
      index++;
      errors.push(`unsupported ${rule.name} choice ${index} at ${input}:${line}: ${describeItems(items)}`);
    };
    for (const alt of rule.alts) {
      if (rule.name === 'RangeExpr' && rule.params.length === 0 && rule.templateParams.length === 0 &&
          alt === rule.alts[0] && alt.action?.trim() === '()' && alt.constructor === null &&
          describeItems(alt.items) === "&'...' (&{ False } '...')^range_end") continue;
      // ReferenceSequence.sequence proves propagation of success, failure and errors.
      // Direct left recursion uses seed growth in place of this sequence.
      if (rule.params.length === 0 && rule.templateParams.length === 0 &&
          alt.action?.trim() === '()' && alt.constructor === null && alt.items.length > 0 &&
          alt.items.every(item => item.bind === null && item.expr.tag === 'ref' && item.expr.args.length === 0) &&
          alt.items[0].expr.name !== rule.name) continue;
      // PrefixBoundaryTotal.separator_start_sequence gives the separator start
      // of root ADR 0398 for every input.
      if (rule.name === 'BlockStart' && spUsesWs && lineLeavesProved && alt === rule.alts[0] &&
          blockStartRule.params.length === 1 && rule.templateParams.length === 0 &&
          alt.action?.trim() === '()' && alt.constructor === null &&
          describeItems(alt.items) === "'---' Sp (Nl / !.)") continue;
      // PrefixBoundaryTotal.marker_sequence covers both forms for any literal and class.
      if (rule.name === 'BlockStart' && blockStartRule.params.length === 1 && rule.templateParams.length === 0 &&
          alt.action?.trim() === '()' && alt.constructor === null &&
          alt.items.every(item => item.bind === null) && alt.items[0]?.expr.tag === 'lit' &&
          (alt.items.length === 1 || (alt.items.length === 2 && alt.items[1].expr.tag === 'class'))) continue;
      if (rule.name === 'BlockStart' && lineLeavesProved && blockStartRule.params.length === 1 &&
          rule.templateParams.length === 0 && alt.action?.trim() === '()' && alt.constructor === null &&
          describeItems(alt.items) === "'>' ([ \\t] / Nl / !.)") continue;
      if (rule.name === 'SkippedReserved' && alt === rule.alts[2] &&
          rule.params.length === 0 && rule.templateParams.length === 0 &&
          describeItems(alt.items) === "'@!' (!Nl .)*" &&
          alt.action?.trim() === '()' && alt.constructor === null) continue;
      // generated_skipped_literal_shapes identifies these alternatives;
      // sequence_literal_total gives their result for every input suffix.
      if (rule.name === 'SkippedReserved' && rule.params.length === 0 &&
          rule.templateParams.length === 0 && alt.items.length === 1 &&
          alt.items[0].bind === null && alt.items[0].expr.tag === 'lit' &&
          ((alt === rule.alts[1] && alt.items[0].expr.written === "'[!'") ||
           (alt === rule.alts[3] && alt.items[0].expr.written === "'..'")) &&
          alt.action?.trim() === '()' && alt.constructor === null) continue;
      report(alt.items, alt.line);
    }
    for (const alt of rule.alts) {
      for (const item of alt.items) {
        nestedChoices(item.expr, items => report(items, items[0]?.line ?? item.line));
      }
    }
  }
}
for (const [name, rhs] of Object.entries(productions)) {
  if (!shapes[name].includes(rhs)) errors.push(`${name}: unsupported production ${JSON.stringify(rhs)}`);
}
if (errors.length) {
  console.error(errors.join('\n'));
  process.exit(1);
}

const sha = createHash('sha256').update(grammar).digest('hex');
const leanString = value => JSON.stringify(value).replaceAll('\\u2028', '\\u2028').replaceAll('\\u2029', '\\u2029');
const leanList = (values, emit) => `[${values.map(emit).join(', ')}]`;
const leanOpt = value => value === null ? 'none' : `some ${leanString(value)}`;
function leanExpr(expr) {
  const child = () => leanExpr(expr.expr);
  switch (expr.tag) {
    case 'lit': return `.lit ${leanString(expr.value)} ${leanString(expr.written)}`;
    case 'class': return `.charClass ${leanList(expr.ranges, ([lo, hi]) => `(${lo}, ${hi})`)} ${leanString(expr.written)}`;
    case 'any': return '.any';
    case 'ref': return `.ref ${leanString(expr.name)} ${leanList(expr.args, leanString)}`;
    case 'choice': return `.choice ${leanList(expr.alts, alt => leanList(alt, leanItem))}`;
    case 'star': return `.star (${child()})`;
    case 'plus': return `.plus (${child()})`;
    case 'opt': return `.opt (${child()})`;
    case 'and': return `.andPred (${child()})`;
    case 'not': return `.notPred (${child()})`;
    case 'capture': return `.capture (${child()})`;
    case 'label': return `.label (${child()}) ${leanString(expr.name)}`;
    case 'pred': return `.semanticPred ${expr.positive} ${leanString(expr.source)}`;
    case 'template': return `.template ${leanString(expr.name)} ${leanList(expr.children, leanExpr)} ${leanList(expr.args, leanString)}`;
    case 'discard': return `.discard (${child()})`;
    default: throw new Error(`unknown peg-hs expression ${expr.tag}`);
  }
}
function leanItem(item) {
  const child = leanExpr(item.expr);
  return item.bind === null ? child : `.bind (some ${leanString(item.bind)}) (${child})`;
}
const pegRules = ast.rules.map((rule, index) => `private def pegRule${index} : PegModel.Rule := { name := ${leanString(rule.name)}, line := ${rule.line}, params := ${leanList(rule.params, leanString)}, templateParams := ${leanList(rule.templateParams, leanString)}, resultType := ${leanString(rule.type)}, alts := ${leanList(rule.alts, alt => `{ line := ${alt.line}, items := ${leanList(alt.items, leanItem)}, action := ${leanOpt(alt.action)}, constructor := ${leanOpt(alt.constructor)} }`)} }`);
writeFileSync(output, [
  'import PegModel',
  'namespace Generated',
  `def sourceSha256 : String := ${leanString(sha)}`,
  `def stringLitEscapeFirst : Bool := ${stringEscapeFirst}`,
  `def wordForbidden : List Char := ${leanString(forbidden?.join('') ?? '').replace(/^/, '(').replace(/$/, ').toList')}`,
  `def literalProductions : List (String × String × String) := ${leanList(literalRules, rule => `(${leanString(rule.name)}, ${leanString(rule.alts[0].items[0].expr.value)}, ${leanString(rule.alts[0].items[0].expr.written)})`)}`,
  `def classPlusProductions : List (String × List (Nat × Nat) × String) := ${leanList(classPlusRules, rule => { const cls = rule.alts[0].items[0].expr.expr; return `(${leanString(rule.name)}, ${leanList(cls.ranges, ([lo, hi]) => `(${lo}, ${hi})`)}, ${leanString(cls.written)})`; })}`,
  `def optionalRefProductions : List (String × String) := ${leanList(optionalRefRules, rule => `(${leanString(rule.name)}, ${leanString(rule.alts[0].items[0].expr.expr.name)})`)}`,
  `def aliasProductions : List (String × String) := ${leanList(aliasRules, rule => `(${leanString(rule.name)}, ${leanString(rule.alts[0].items[0].expr.name)})`)}`,
  `def orderedLiteralProductions : List (String × List (String × String)) := ${leanList(orderedLiteralRules, rule => `(${leanString(rule.name)}, ${leanList(rule.alts, alt => `(${leanString(alt.items[0].expr.value)}, ${leanString(alt.items[0].expr.written)})`)})`)}`,
  'def sourceRules : List (String × String) := [',
  ...sourceRules.map(([name, rhs]) => `  (${leanString(name)}, ${leanString(rhs)}),`),
  ']',
  ...Object.entries(productions).map(([name, rhs]) => `def ${name[0].toLowerCase() + name.slice(1)}Production : String := ${leanString(rhs)}`),
  ...pegRules,
  `def pegRules : List PegModel.Rule := [${ast.rules.map((_, index) => `pegRule${index}`).join(', ')}]`,
  `def pegGrammar : PegModel.Grammar := { start := ${leanString(ast.start)}, tokens := ${leanList(ast.tokens, leanString)}, trivia := ${leanList(ast.trivia, leanString)}, inline := ${leanList(ast.inline, leanString)}, rules := pegRules }`,
  'end Generated',
  ''
].join('\n'));
