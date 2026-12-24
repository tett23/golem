import assert from 'node:assert/strict';
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';

export function verifyVarPathNonempty({here,work,lean,growthEnv}) {
  const source=name=>readFileSync(join(name==='Generated'?work:here,name+'.lean'),'utf8');
  const put=(dir,name,text)=>writeFileSync(join(dir,name+'.lean'),text);
  const sha=text=>createHash('sha256').update(text).digest('hex');
  const coreModules=['VarPathAllNonempty','VarPathAllNonemptyBoundary'];
  const bridges=['VarPathNonemptyLowering','VarPathNonemptyLoweringBoundary'];
  const modules=[...coreModules,...bridges];
  const staged=new Map(),order=[];
  const visit=name=>{
    if(staged.has(name))return;
    const text=source(name);staged.set(name,text);
    for(const match of text.matchAll(/^import (\w+)\s*$/gm))visit(match[1]);
    order.push(name);
  };
  for(const name of coreModules)visit(name);
  assert.equal(order.length,27,'expected reviewed minimal closure');
  for(const excluded of ['VarPathLoweringShape','VarPathTrace','VarPathCanonical'])assert.ok(!staged.has(excluded),excluded);
  const coreFreshDeps=order.length;
  for(const name of bridges)visit(name);
  assert.equal(order.length,38,'expected reviewed bridge and both boundary closure');
  const baseline=join(work,'varpath-nonempty-baseline');mkdirSync(baseline);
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
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  let .ok (some (_,fields)) := VarPathTrace.capture 100 "cinder.value7]".toList
    | throw (IO.userError "unexpected capture failure")
  let names := VarPathTrace.names fields
  if names.isEmpty then throw (IO.userError "unexpected empty name list")
  unless names.all (fun name => !name.isEmpty) do
    throw (IO.userError "empty member payload despite nonempty names")
`;
  put(baseline,'Runtime',runtime);compile('Runtime');
  const dir=join(work,'varpath-nonempty-empty-reference');mkdirSync(dir);
  const original=staged.get('VarPathTraceModel');
  const needle='CstWrapper.project Generated.pegGrammar name (fuel+1) input []';
  assert.equal(original.split(needle).length,2);
  const replacement='(CstWrapper.project Generated.pegGrammar name (fuel+1) input []).map\n          (fun result => result.map fun (rest,fields) => (rest,\n            if name == "ExprIdent" then fields.map (fun field => match field with\n              | .token tag _ => .token tag []\n              | other => other) else fields))';
  put(dir,'VarPathTraceModel',original.replace(needle,replacement));compile('VarPathTraceModel',{dir,output:true});
  const leaf=staged.get('ExprIdentPayloadNonempty');put(dir,'ExprIdentPayloadNonempty',leaf);
  assert.equal(sha(readFileSync(join(dir,'ExprIdentPayloadNonempty.lean'),'utf8')),sha(leaf));
  compile('ExprIdentPayloadNonempty',{dir,output:true});
  const proof=staged.get('VarPathAllNonempty');put(dir,'VarPathAllNonempty',proof);
  assert.equal(sha(readFileSync(join(dir,'VarPathAllNonempty.lean'),'utf8')),sha(proof));
  compile('VarPathAllNonempty',{dir,reject:true});
  put(dir,'Runtime',runtime);compile('Runtime',{dir,reject:true,pattern:/empty member payload despite nonempty names/});
  put(dir,'Counterexample',`import VarPathTraceModel
import ExprIdentPayloadNonempty
attribute [local instance] PegModel.undeclaredEnv
example : ExprIdentTrace.capture 100 "cinder]".toList = .ok (some ([']'],[.token "ExprIdent" "cinder".toList])) := by rfl
example : VarPathTrace.capture 100 "cinder.value7]".toList = .ok (some ([']'],[.node "VarExpr" [.token "ExprIdent" [],.token "Dot" ['.'],.token "ExprIdent" []]])) := by rfl
example : VarPathTrace.read 100 "cinder.value7]".toList = .ok (some ([']'],[[],[]])) := by rfl
example : VarPathTrace.names [.node "VarExpr" [.token "ExprIdent" [],.token "Dot" ['.'],.token "ExprIdent" []]] ≠ [] := by decide
example : ¬ (∀ name ∈ VarPathTrace.names [.node "VarExpr" [.token "ExprIdent" [],.token "Dot" ['.'],.token "ExprIdent" []]], name ≠ []) := by
  intro claim
  exact claim [] (by decide) rfl
`);compile('Counterexample',{dir});
  writeFileSync(join(dir,'proof-sha256.json'),JSON.stringify({baseline:sha(proof),mutantApplied:sha(readFileSync(join(dir,'VarPathAllNonempty.lean'),'utf8')),leaf:sha(leaf)},null,2)+'\n');
  return {modules:modules.length,semanticMutants:1,runtimeWitnesses:1,closedControls:5,
    leafControls:1,freshDeps:order.length,coreFreshDeps,boundaries:8,nameListNonemptyControls:1};
}
