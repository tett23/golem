// The checks of .github/workflows/browser.yml in one browser (docs/adr/0234):
//
//   node run.mjs BROWSER html INPUTS
//       the checks of html-checks.mjs: INPUTS/horizontal, INPUTS/vertical,
//       INPUTS/pictures-horizontal, INPUTS/pictures-vertical and
//       INPUTS/figures are the HTML of build-fixtures.sh, INPUTS/ja.otf is
//       the font it gives to the check of the pictures, and
//       INPUTS/manual/html and INPUTS/manual-dev/html those of the manuals
//   node run.mjs BROWSER svg IMAGES FONTS
//       the check of svg-text.mjs: IMAGES is manual-dev/images (the
//       outlined figures and src/), FONTS the fonts of the manual. Chromium
//       is launched with the arguments of chromiumArgs (docs/adr/0239 I3);
//       Safari does not judge vertical text (docs/adr/0239 I2) and judges
//       horizontal text with the tolerance GENEROUS of svg-text.mjs
//
// BROWSER is chromium or safari (browsers.mjs). Each check prints ok or
// FAIL with its failures; the exit code is 1 when one failed. With
// BROWSER_VERSION_FILE, the browserVersion of the WebDriver session of
// Safari is written there as soon as the session is made. With
// GITHUB_STEP_SUMMARY, the check svg writes its measures there too.
import { access, appendFile, cp, mkdtemp, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, relative } from 'node:path';
import process from 'node:process';
import { chromiumArgs, openBrowser } from './browsers.mjs';
import * as html from './html-checks.mjs';
import { serve } from './serve.mjs';
import { HARNESS, SAFARI, svgText } from './svg-text.mjs';

// The family that golem gives to the latin font of [fonts.code] in the
// @font-face of style.css (scripts/browser/fixtures/horizontal/style.toml).
const CODE_FAMILY = 'golem-code-latin';

// The pages of the HTML target are .html, which serve.mjs gives as text/html
// so that the browser reads them as HTML (root ADR 0432). The artifacts of
// main the checks take can come from a golem before that ADR, whose pages are
// .xhtml; those pages are taken as they are.
const PAGE = /\.x?html$/;

async function pagesUnder(dir) {
  const out = [];
  for (const e of await readdir(dir, { withFileTypes: true, recursive: true })) {
    if (e.isFile() && PAGE.test(e.name)) out.push(join(e.parentPath, e.name));
  }
  return out.sort();
}

// The page NAME of the fixtures: NAME.html, or NAME.xhtml when there is no NAME.html.
async function pageOf(inputs, name) {
  try {
    await access(join(inputs, `${name}.html`));
    return `${name}.html`;
  } catch {
    return `${name}.xhtml`;
  }
}

async function report(name, failures) {
  console.log(`${failures.length === 0 ? 'ok' : 'FAIL'}: ${name}`);
  for (const f of failures) console.log(`  ${f}`);
  return failures.length === 0;
}

async function htmlChecks(page, inputs) {
  const server = await serve(inputs);
  const u = (p) => `${server.url}/${p}`;
  const horizontal = await pageOf(inputs, 'horizontal/book');
  const vertical = await pageOf(inputs, 'vertical/book');
  const figures = await pageOf(inputs, 'figures/figures');
  try {
    const results = [];
    results.push(await report('selection and copy (I1)', await html.selection(page, u(horizontal))));
    results.push(await report('pre and code', await html.preCode(page, u(horizontal), CODE_FAMILY)));
    results.push(await report('the vertical dash', await html.verticalDash(page, u(vertical), 'p.ps-dash')));
    results.push(await report('kenten', await html.kenten(page, u(horizontal))));
    results.push(await report('paragraph rules, horizontal', await html.paragraphRules(page, u(horizontal))));
    results.push(await report('paragraph rules, vertical', await html.paragraphRules(page, u(vertical))));
    results.push(await report('boxes of paragraphs, horizontal', await html.boxes(page, u(horizontal))));
    results.push(await report('boxes of paragraphs, vertical', await html.boxes(page, u(vertical))));
    for (const d of ['horizontal', 'vertical']) results.push(await report(`pictures in lines, ${d} (root ADR 0786 A3)`, await html.pictures(page, u(await pageOf(inputs, `pictures-${d}/book`)), u('ja.otf'))));
    results.push(await report('tRNS (I3)', await html.trns(page, u(figures))));
    const manuals = [];
    for (const m of ['manual/html', 'manual-dev/html']) for (const f of await pagesUnder(join(inputs, m))) manuals.push(u(relative(inputs, f).split('\\').join('/')));
    if (manuals.length === 0) results.push(await report('the manuals (I2)', ['no page of the manuals']));
    else results.push(await report(`the ${manuals.length} pages of the manuals (I2)`, await html.pages(page, manuals)));
    return results.every(Boolean);
  } finally {
    await server.close();
  }
}

async function svgCheck(page, images, fonts, options) {
  const vertical = options.vertical ?? true;
  const root = await mkdtemp(join(tmpdir(), 'golem-svg-'));
  try {
    await cp(images, join(root, 'images'), { recursive: true });
    await cp(fonts, join(root, 'fonts'), { recursive: true });
    const names = (await readdir(join(root, 'images', 'src'))).filter((f) => f.endsWith('.svg')).map((f) => f.slice(0, -4)).sort();
    const server = await serve(root, { pages: { '/images/src/__svg-text.html': HARNESS } });
    try {
      const { failures, measured, excluded } = await svgText(page, server.url, names, options);
      const fmt = (m) => `centre ${m.centre.toFixed(2)} px, size ${m.size.toFixed(2)} px, ink ${(m.ink * 100).toFixed(2)}%`;
      const lines = Object.entries(measured).map(([n, m]) => `${n}: ${fmt(m)}`);
      if (!vertical) lines.push(`vertical text not judged (docs/adr/0239 I2): ${excluded.count} text elements, ${fmt(excluded)}`);
      for (const l of lines) console.log(`  ${l}`);
      if (process.env.GITHUB_STEP_SUMMARY) {
        await appendFile(process.env.GITHUB_STEP_SUMMARY, `\n**The text of the outlined figures (I4), the largest differences**\n\n${lines.map((l) => `- ${l}`).join('\n')}\n`);
      }
      return report(`the text of the ${names.length} outlined figures (I4)`, names.length === 0 ? ['no figure'] : failures);
    } finally {
      await server.close();
    }
  } finally {
    await rm(root, { recursive: true, force: true });
  }
}

const [browser, check, ...args] = process.argv.slice(2);
const usage = () => {
  process.stderr.write('usage: node run.mjs chromium|safari html INPUTS | node run.mjs chromium|safari svg IMAGES FONTS\n');
  process.exit(2);
};
if (!['chromium', 'safari'].includes(browser)) usage();
if (!((check === 'html' && args.length === 1) || (check === 'svg' && args.length === 2))) usage();
const page = await openBrowser(browser, { args: browser === 'chromium' ? chromiumArgs(check) : [] });
let passed = false;
try {
  if (page.browserVersion && process.env.BROWSER_VERSION_FILE) await writeFile(process.env.BROWSER_VERSION_FILE, `${page.browserVersion}\n`);
  console.log(`${browser}${page.browserVersion ? ` ${page.browserVersion}` : ''}${browser === 'chromium' && chromiumArgs(check).length > 0 ? ` (${chromiumArgs(check).join(' ')})` : ''}`);
  await page.setWindowSize(1024, 768);
  passed = check === 'html' ? await htmlChecks(page, ...args) : await svgCheck(page, ...args, browser === 'safari' ? SAFARI : {});
} finally {
  await page.close();
}
process.exitCode = passed ? 0 : 1;
