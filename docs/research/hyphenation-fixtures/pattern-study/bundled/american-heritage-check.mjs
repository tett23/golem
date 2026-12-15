import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { loadExperiment, left, right } from './american-context.mjs';
import { applyPatterns, loadPatterns, positions } from '../matcher.mjs';

const [upstream, input, out, moby, mobyWords, two, twoWords, three, threeWords] = process.argv.slice(2);
if (!threeWords) throw new Error('usage: american-heritage-check.mjs UPSTREAM INPUT OUTPUT MOBY_TABLE MOBY_WORDS TWO_TABLE TWO_WORDS THREE_TABLE THREE_WORDS');
const { pat, exc, sets } = loadExperiment(upstream, input);
const table = (path) => loadPatterns(readFileSync(path, 'utf8'));
const models = {upstream: [pat, exc], moby: [table(moby)], two: [table(two)], three: [table(three)]};
const training = Object.fromEntries(Object.entries({moby: mobyWords, two: twoWords, three: threeWords})
  .map(([name, file]) => [name, new Set(readFileSync(file, 'utf8').trim().split(/\r?\n/u).map((word) => word.replaceAll('-', '')))]));
const usgs = new Set(readFileSync(new URL('./usgs-typography.tsv', import.meta.url),'utf8')
  .trim().split('\n').slice(1).map(row=>row.split('\t')[0]));
const rows = readFileSync(new URL('./american-heritage-headwords.tsv', import.meta.url),'utf8').trim().split('\n').map(line=>{
  const [word,head,www] = line.split('\t');
  const parts = head.split('·');
  if(parts.join('')!==word || usgs.has(word)) throw Error(line);
  const full = positions(parts);
  const gold = full.filter(p=>p>=left && p<=word.length-right);
  return {word,url:'https://'+(www?'www.':'')+'ahdictionary.com/word/search.html?q='+word,full,gold,
    corpora:Object.keys(sets).filter(s=>sets[s].has(word)),
    trained:Object.keys(training).filter(k=>training[k].has(word)), predictions:Object.fromEntries(
      Object.entries(models).map(([name,[model,exceptions]])=>[name,applyPatterns(model,word,left,right,exceptions)])
    )};
});
function score(group) {
  return Object.fromEntries(Object.keys(models).map(name=>{
    let fp=0,fn=0,exact=0;
    for(const {gold,predictions} of group) {
      const predicted=predictions[name];
      const extra=predicted.filter(p=>!gold.includes(p)).length;
      const missed=gold.filter(p=>!predicted.includes(p)).length;
      fp+=extra;fn+=missed;exact+=Number(extra+missed===0);
    }
    return [name,{words:group.length,fp,fn,exact}];
  }));
}
const unseen = rows.filter(r=>r.trained.length===0);
const absent = rows.filter(r=>r.corpora.length===0);
const results={all:score(rows),unseen:score(unseen),absent:score(absent),overlap:Object.fromEntries(Object.keys(training).map(n=>[n,rows.filter(r=>r.trained.includes(n)).length])),unseenWords:unseen.map(r=>r.word),absentWords:absent.map(r=>r.word),rows};
writeFileSync(join(out,'results.json'),JSON.stringify(results,null,2)+'\n');
console.log(JSON.stringify({...results,rows:undefined}));
