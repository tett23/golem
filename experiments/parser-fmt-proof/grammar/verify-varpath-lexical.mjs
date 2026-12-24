import assert from 'node:assert/strict';
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';

export function verifyVarPathLexical({here,work,lean,growthEnv}) {
  const source=name=>readFileSync(join(name==='Generated'?work:here,name+'.lean'),'utf8');
  const put=(dir,name,text)=>writeFileSync(join(dir,name+'.lean'),text);
  const sha=text=>createHash('sha256').update(text).digest('hex');
  const modules=['VarPathNameInvariant','VarPathLexicalInvariant','VarPathLexicalInvariantBoundary'];
  const staged=new Map(),order=[];
  const visit=name=>{
    if(staged.has(name))return;
    const text=source(name);staged.set(name,text);
    for(const match of text.matchAll(/^import (\w+)\s*$/gm))visit(match[1]);
    order.push(name);
  };
  for(const name of modules)visit(name);
  for(const excluded of ['VarPathAllNonempty','VarPathCanonical','VarPathLoweringShape'])assert.ok(!staged.has(excluded),excluded);
  const baseline=join(work,'varpath-lexical-baseline');mkdirSync(baseline);
  const compile=(name,{dir=baseline,output=false,reject=false,pattern=/type mismatch|unsolved goals|tactic .* failed/}={})=>{
    const result=spawnSync(lean,output?['-o',name+'.olean',name+'.lean']:[name+'.lean'],
      {...growthEnv,cwd:dir,env:{...growthEnv.env,LEAN_PATH:dir===baseline?baseline:dir+':'+baseline}});
    const text=(result.stdout??'')+(result.stderr??'');writeFileSync(join(dir,name+'.log'),text);
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
    assert.doesNotMatch(text,/unknown (?:package|module|identifier|constant)|invalid dotted identifier|unexpected token|failed to synthesize|maximum (?:number|recursion)|recursion depth|deep recursion|deterministic timeout/);
    if(reject){assert.notEqual(result.status,0,name);assert.match(text,pattern);}
    else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
  };
  for(const name of order){put(baseline,name,staged.get(name));compile(name,{output:true});}
  writeFileSync(join(baseline,'build-order.txt'),order.join('\n')+'\n');
  writeFileSync(join(baseline,'source-sha256.json'),JSON.stringify(Object.fromEntries(order.map(name=>[name,sha(staged.get(name))])),null,2)+'\n');
  const runtime=`import VarPathTraceModel
import ExpressionIdentTotal
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  let .ok (some (_,fields)) := VarPathTrace.capture 100 "cinder.value7]".toList
    | throw (IO.userError "unexpected capture failure")
  let names := VarPathTrace.names fields
  if names.isEmpty then throw (IO.userError "unexpected empty name list")
  unless names.all (fun name => !name.isEmpty) do
    throw (IO.userError "unexpected empty name payload")
  unless names.all (fun name => match name with
    | [] => false
    | head::tail => ExpressionIdentTotal.starts head && tail.all ExpressionIdentTotal.continues) do
    throw (IO.userError "nonempty variable name violates lexical conditions")
`;
  put(baseline,'Runtime',runtime);compile('Runtime');
  const original=staged.get('VarPathTraceModel');
  const needle='CstWrapper.project Generated.pegGrammar name (fuel+1) input []';
  assert.equal(original.split(needle).length,2);
  const proof=staged.get('VarPathNameInvariant'),leaf=staged.get('ExprIdentCaptureLexical');
  for(const [label,payload] of [['digit-prefix',"'0' :: chars"],['hyphen-suffix',"chars ++ ['-']"]]){
    const dir=join(work,'varpath-lexical-'+label);mkdirSync(dir);
    const replacement='(CstWrapper.project Generated.pegGrammar name (fuel+1) input []).map\n          (fun result => result.map fun (rest,fields) => (rest,\n            if name == "ExprIdent" then fields.map (fun field => match field with\n              | .token tag chars => .token tag ('+payload+')\n              | other => other) else fields))';
    put(dir,'VarPathTraceModel',original.replace(needle,replacement));compile('VarPathTraceModel',{dir,output:true});
    put(dir,'ExprIdentCaptureLexical',leaf);compile('ExprIdentCaptureLexical',{dir,output:true});
    assert.equal(sha(readFileSync(join(dir,'ExprIdentCaptureLexical.lean'),'utf8')),sha(leaf));
    put(dir,'VarPathNameInvariant',proof);
    assert.equal(sha(readFileSync(join(dir,'VarPathNameInvariant.lean'),'utf8')),sha(proof));
    compile('VarPathNameInvariant',{dir,reject:true});
    put(dir,'Runtime',runtime);compile('Runtime',{dir,reject:true,pattern:/nonempty variable name violates lexical conditions/});
    const first=label==='digit-prefix'?'0cinder':'cinder-',later=label==='digit-prefix'?'0value7':'value7-';
    put(dir,'Counterexample',`import VarPathTraceModel
import ExprIdentCaptureLexical
attribute [local instance] PegModel.undeclaredEnv
example : ExprIdentTrace.capture 100 "cinder]".toList = .ok (some ([']'],[.token "ExprIdent" "cinder".toList])) := by rfl
example : VarPathTrace.read 100 "cinder.value7]".toList = .ok (some ([']'],["${first}".toList,"${later}".toList])) := by rfl
example : (["${first}".toList,"${later}".toList]).all (fun name => !name.isEmpty) = true := by decide
example : (["${first}".toList,"${later}".toList]).all (fun name => match name with
  | [] => false
  | head::tail => ExpressionIdentTotal.starts head && tail.all ExpressionIdentTotal.continues) = false := by decide
`);compile('Counterexample',{dir});
    writeFileSync(join(dir,'proof-sha256.json'),JSON.stringify({baseline:sha(proof),mutantApplied:sha(readFileSync(join(dir,'VarPathNameInvariant.lean'),'utf8')),leaf:sha(leaf)},null,2)+'\n');
  }
  return {modules:modules.length,semanticMutants:2,runtimeWitnesses:2,closedControls:8,
    leafControls:2,freshDeps:order.length,boundaries:4,nonemptyPayloadControls:2};
}
