import assert from 'node:assert/strict';
import {copyFileSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {varCases,varRejected,varModelProgram,expectedVar} from './var-path-cases.mjs';
import { parseNative } from './native.mjs';

export function verifyVarPath({here,work,lean,growthEnv,original}){
  const compile=(name,output=false,reject=false,pattern=/type mismatch|unsolved goals|tactic 'rewrite' failed|tactic 'rfl' failed|tactic 'change' failed/,directory=work)=>{
    const result=spawnSync(lean,output?['-o',join(directory,name+'.olean'),join(directory,name+'.lean')]:[join(directory,name+'.lean')],
      {...growthEnv,cwd:directory,env:{...growthEnv.env,LEAN_PATH:directory+(directory===work&&growthEnv.env.LEAN_PATH?':'+growthEnv.env.LEAN_PATH:'')}});
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
    const text=result.stdout+result.stderr;
    if(reject){
      assert.notEqual(result.status,0,name);assert.match(text,pattern);
      assert.doesNotMatch(text,/maximum number of heartbeats|unknown package|unknown module|unknown identifier|unknown constant|invalid field|unexpected token|unterminated|failed to synthesize/);
    }else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
    return result.stdout;
  };
  const modules=['CommentTotal','ExpressionTriviaEmpty','ExpressionTriviaEmptyBoundary','VarPathTraceModel','VarPathTrace','VarPathTraceBoundary',
    'VarPathKeyword','VarPathKeywordBoundary','VarPathLexical','VarPathLexicalBoundary','VarPathCanonical','VarPathCanonicalBoundary'];
  for(const name of modules){copyFileSync(join(here,name+'.lean'),join(work,name+'.lean'));compile(name,!name.endsWith('Boundary'));}
  writeFileSync(join(work,'VarPathFixtures.lean'),varModelProgram());
  const rows=compile('VarPathFixtures').trim().split('\n').map(JSON.parse);
  assert.equal(rows.length,varCases.length);rows.forEach((row,i)=>assert.deepEqual(row,expectedVar(varCases[i])));
  const source=readFileSync(join(here,'VarPathTraceModel.lean'),'utf8');
  for(const [name,before,after,erasureRejected] of [
    ['Guard','| .notPred child =>\n      (recognizeEnv Generated.pegGrammar [] (fuel+1) (.notPred child) input).map\n        (Option.map fun rest => (rest,[]))','| .notPred _ => .ok (some (input,[]))',true],
    ['Order','(rest,front ++ fields)','(rest,fields ++ front)',false],
    ['Names','=> ExprIdentTrace.lower children','=> (ExprIdentTrace.lower children).reverse',false],
  ]){
    const changed=source.replace(before,after);assert.notEqual(changed,source,name);
    try{
      writeFileSync(join(work,'VarPathTraceModel.lean'),changed);compile('VarPathTraceModel',true);
      // A different field order still erases to the same recognizer.  Only the
      // guard mutation is expected to refute the all-input erasure theorem.
      compile('VarPathTrace',!erasureRejected,erasureRejected);
      if(erasureRejected) compile('VarPathKeyword',false,true);
      else {compile('VarPathKeyword',true);compile('VarPathCanonical',false,true);}
      compile('VarPathFixtures',false,true,/different variable path names|missing variable path names|unexpected variable path recognition/);
    }finally{
      writeFileSync(join(work,'VarPathTraceModel.lean'),source);compile('VarPathTraceModel',true);
      compile('VarPathTrace',true);compile('VarPathKeyword',true);compile('VarPathCanonical',true);
    }
  }
  const grammar=join(work,'VarPathNative.hpeg'),input=join(work,'VarPathNative.gm');
  const entry=text=>text.replace('%syntax\n','%syntax\n%entry VarPathProbe\n%token VarPathSuffix\n')+
    '\nVarPathProbe :: ()\nVarPathProbe <- VarExpr VarPathSuffix !. { () }\nVarPathSuffix :: ()\nVarPathSuffix <- .* { () }\n';
  const native=text=>{
    writeFileSync(input,text);const result=parseNative(['parse','--entry','VarPathProbe','--format','cst',grammar,input],
      {encoding:'utf8',env:{...process.env,XDG_CACHE_HOME:join(work,'var-path-native-cache')}});
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');return result;
  };
  writeFileSync(grammar,entry(original));
  for(const {text,names,suffix} of varCases){
    const result=native(text);assert.equal(result.status,0,result.stdout+result.stderr);
    const got=[...result.stdout.matchAll(/^\s+ExprIdent@\d+\.\.\d+ (.+)$/gm)].map(match=>JSON.parse(match[1]));
    assert.deepEqual(got,names);
    const remaining=result.stdout.match(/^\s+VarPathSuffix@\d+\.\.\d+ (.+)$/m);
    assert.ok(remaining,result.stdout);assert.equal(JSON.parse(remaining[1]),suffix);
  }
  for(const text of varRejected){const result=native(text);assert.equal(result.status,1,result.stdout+result.stderr);assert.match(result.stderr,/^1:1: (?:parse error|expected )/m);}
  const changed=original.replace('VarExpr <- !Keyword ExprIdent','VarExpr <- ExprIdent');assert.notEqual(changed,original);
  writeFileSync(grammar,entry(changed));
  const altered=native('true]');assert.equal(altered.status,0,altered.stdout+altered.stderr);
  assert.match(altered.stdout,/ExprIdent@\d+\.\.\d+ "true"/);
  return {modules:modules.length-1,fixtures:rows.length,nativeFixtures:varCases.length,semanticMutants:3,sourceMutants:1,
    runtimeWitnesses:3,scopeControls:varRejected.length,nativeMutationControls:1};
}
