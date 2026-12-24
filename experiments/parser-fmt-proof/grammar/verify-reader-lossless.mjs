import assert from 'node:assert/strict';
import {copyFileSync,mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {keywordLosslessProgram,posargLosslessProgram} from './reader-lossless-cases.mjs';
import { parseNative } from './native.mjs';

export function verifyReaderLossless({here,work,lean,growthEnv,original}){
 const compile=(name,{directory=work,output=false,reject=false,pattern=/type mismatch|unsolved goals|tactic .* failed/}={})=>{
  const result=spawnSync(lean,output?['-o',join(directory,name+'.olean'),join(directory,name+'.lean')]:[join(directory,name+'.lean')],
   {...growthEnv,cwd:directory,env:{...growthEnv.env,LEAN_PATH:directory+':'+work}});
  assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
  const text=result.stdout+result.stderr;
  if(reject){assert.notEqual(result.status,0,name);assert.match(text,pattern);assert.doesNotMatch(text,/unknown package|unknown module|unknown identifier|unknown constant|unexpected token|failed to synthesize|maximum number of heartbeats/);}
  else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
  return result.stdout;
 };
 const modules=['KeywordLossless','KeywordLosslessBoundary','PosArgLossless','PosArgLosslessBoundary'];
 for(const name of modules){copyFileSync(join(here,name+'.lean'),join(work,name+'.lean'));compile(name,{output:true});}
 const keyword=readFileSync(join(here,'KeywordTraceModel.lean'),'utf8');
 const kwarg=readFileSync(join(here,'KwArgTraceModel.lean'),'utf8');
 const posarg=readFileSync(join(here,'PosArgTrace.lean'),'utf8');
 const start=keyword.indexOf('def keyword');assert.ok(start>=0);
 const dropped=keyword.slice(0,start)+keyword.slice(start).replace('else bodyEnv grammar [("ind", ind)] "KeywordArgument" ["ind"]','else (bodyEnv grammar [("ind", ind)] "KeywordArgument" ["ind"]').replace('source) input','source) input).map (fun answer => answer.map fun (rest,_) => (rest,[]))');
 const rested=kwarg.replace('else KeywordTrace.bodyEnv grammar [("ind", ind)] "KwArg"','else (KeywordTrace.bodyEnv grammar [("ind", ind)] "KwArg"').replace('source) input','source) input).map (fun answer => answer.map fun (_,fields) => (input,fields))');
 const runtime=(reader,text)=>`import KeywordTraceModel\nimport KwArgTraceModel\nimport PosArgTrace\nimport CstRender\nattribute [local instance] PegModel.undeclaredEnv\n#eval show IO Unit from do\n  match ${reader} Generated.pegGrammar 0 512 ${JSON.stringify(text)}.toList with\n  | .ok (some (rest,fields)) => unless CstRender.render fields ++ rest == ${JSON.stringify(text)}.toList do throw (IO.userError "different reader reconstruction")\n  | _ => throw (IO.userError "missing reader reconstruction")\n`;
 const variants=[
  ['DropKeyword',keyword,dropped,'KeywordTraceModel','KeywordLossless','KeywordTrace.keyword','key=cinder]'],
  ['KeepKwArgInput',kwarg,rested,'KwArgTraceModel','KeywordLossless','KwArgTrace.read','key=cinder]'],
  ['ConsumeGuard',posarg,posarg.replaceAll('(rest,[])','(rest.drop 1,[])'),'PosArgTrace','PosArgLossless','PosArgTrace.read','cinder]'],
  ['DropPosArgFields',posarg,posarg.replaceAll('(rest,first++last)','(rest,[])'),'PosArgTrace','PosArgLossless','PosArgTrace.read','cinder]'],
 ];
 for(const [name,before,changed,model,target,reader,text] of variants){
  assert.notEqual(changed,before,name);const directory=join(work,'reader-lossless-'+name);mkdirSync(directory);
  writeFileSync(join(directory,model+'.lean'),changed);compile(model,{directory,output:true});
  if(model==='KeywordTraceModel'){
   for(const dep of ['ArgumentTraceModel','KwArgTraceModel','TraceReaderLossless','ArgumentLossless','PosArgTrace']){
    copyFileSync(join(here,dep+'.lean'),join(directory,dep+'.lean'));compile(dep,{directory,output:true});
   }
  }
  copyFileSync(join(here,target+'.lean'),join(directory,target+'.lean'));compile(target,{directory,reject:true});
  writeFileSync(join(directory,'ReaderLosslessRuntime.lean'),runtime(reader,text));compile('ReaderLosslessRuntime',{directory,reject:true,pattern:/different reader reconstruction/});
 }
 // Removing the guards preserves character reconstruction but changes acceptance.
 const directory=join(work,'reader-lossless-guard-removal');mkdirSync(directory);
 const noGuard=posarg.replace('(recognizeEnv grammar env fuel (.notPred predicate) input).map\n      (fun result => result.map fun rest => (rest,[]))','.ok (some (input,[]))');
 assert.notEqual(noGuard,posarg);writeFileSync(join(directory,'PosArgTrace.lean'),noGuard);compile('PosArgTrace',{directory,output:true});
 const proof=readFileSync(join(here,'PosArgLossless.lean'),'utf8');
 const branch=proof.lastIndexOf('  case notPred child =>');const next=proof.indexOf('\ntheorem sequenceEnv_lossless',branch);assert.ok(branch>=0&&next>branch);
 // The redundant proof branch disappears with the guard; all theorem statements remain unchanged.
 writeFileSync(join(directory,'PosArgLossless.lean'),proof.slice(0,branch)+proof.slice(next));compile('PosArgLossless',{directory,output:true});
 const guardProgram=expected=>`import PosArgTrace\nattribute [local instance] PegModel.undeclaredEnv\n#eval show IO Unit from do\n  for text in ["key=cinder]","%%comment%%]"] do\n    match PosArgTrace.read Generated.pegGrammar 0 512 text.toList with\n    | ${expected} => pure ()\n    | _ => throw (IO.userError "different guard acceptance")\n`;
 writeFileSync(join(work,'ReaderGuardBaseline.lean'),guardProgram('.ok none'));compile('ReaderGuardBaseline');
 writeFileSync(join(directory,'ReaderGuardRemoved.lean'),guardProgram('.ok (some _)'));compile('ReaderGuardRemoved',{directory});
 const results=[];
 for(const [name,program] of [['KeywordLosslessFixtures',keywordLosslessProgram],['PosArgLosslessFixtures',posargLosslessProgram]]){
  writeFileSync(join(work,name+'.lean'),program);results.push(...compile(name).trim().split('\n').map(JSON.parse));
 }
 assert.equal(results.length,27);
 const grammar=join(work,'ReaderLosslessNative.hpeg'),input=join(work,'ReaderLosslessNative.gm');
 const rules=['KeywordArgument','KwArg','PosArg'];
 writeFileSync(grammar,original.replace('%syntax\n','%syntax\n'+rules.map(rule=>'%entry '+rule+'Probe\n').join('')+'%token LosslessSuffix\n')+
  '\n'+rules.map(rule=>`${rule}Probe :: ()\n${rule}Probe <- ${rule === 'PosArg' ? 'PosArg(False, 0)' : `${rule}(0)`} LosslessSuffix !. { () }\n`).join('')+'LosslessSuffix :: ()\nLosslessSuffix <- .* { () }\n');
 let fixtures=0,scopeControls=0,guardMisses=0;
 for(const row of results){
  writeFileSync(input,row.text);const result=parseNative(['parse','--entry',row.rule+'Probe','--format','cst',grammar,input],
   {encoding:'utf8',env:{...process.env,XDG_CACHE_HOME:join(work,'reader-lossless-native-cache')}});
  assert.equal(result.error,undefined);assert.equal(result.signal,null);
  if(row.miss){assert.notEqual(result.status,0);assert.match(result.stdout+result.stderr,/parse error|expected |unexpected|failed/i);guardMisses++;continue;}
  assert.equal(result.status,0,result.stdout+result.stderr);
  const tokens=[...result.stdout.matchAll(/^\s+(\w+)@\d+\.\.\d+ (".*")$/gm)].map(match=>[match[1],JSON.parse(match[2])]);
  assert.equal(tokens.at(-1)?.[0],'LosslessSuffix');const rest=tokens.pop()[1];assert.equal(tokens.map(token=>token[1]).join('')+rest,row.text);
  if(row.error){assert.ok(['unmodeled non-token capture','unmodeled non-reference expression'].includes(row.error));assert.match(result.stdout,/ExprCtx@|InlineCommand@|SplatArgument@/);scopeControls++;}
  else{assert.deepEqual(tokens,row.tokens);assert.equal(rest,row.rest);assert.equal(row.rendered,row.text);fixtures++;}
 }
 assert.equal(fixtures,16);assert.equal(scopeControls,8);assert.equal(guardMisses,3);
 return {modules:modules.length,semanticMutants:4,runtimeWitnesses:4,fixtures,scopeControls,guardMisses,guardRemovalControls:2};
}
