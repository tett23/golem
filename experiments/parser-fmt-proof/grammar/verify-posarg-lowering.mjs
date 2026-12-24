import assert from 'node:assert/strict';
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';

export function verifyPosArgLowering({here,work,lean,growthEnv}) {
  const source=name=>readFileSync(join(name==='Generated'?work:here,name+'.lean'),'utf8');
  const put=(dir,name,text)=>writeFileSync(join(dir,name+'.lean'),text);
  const sha=text=>createHash('sha256').update(text).digest('hex');
  const targets=['PosArgLoweringCorrespondence','PosArgLoweringCorrespondenceBoundary'];
  const staged=new Map(),order=[];
  function visit(name){
    if(staged.has(name))return;
    const text=source(name);staged.set(name,text);
    for(const match of text.matchAll(/^import (\w+)\s*$/gm))visit(match[1]);
    order.push(name);
  }
  targets.forEach(visit);assert.equal(order.length,26,'reviewed source-only closure');
  const baseline=join(work,'posarg-lowering-baseline');mkdirSync(baseline);
  function run(dir,name,{output=false,reject=null}={}){
    const result=spawnSync(lean,output?['-o',name+'.olean',name+'.lean']:[name+'.lean'],
      {...growthEnv,cwd:dir,env:{...growthEnv.env,LEAN_PATH:dir===baseline?baseline:dir+':'+baseline}});
    const text=(result.stdout??'')+(result.stderr??'');writeFileSync(join(dir,name+'.log'),text);
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
    assert.doesNotMatch(text,/unknown (?:identifier|module|package|constant)|invalid dotted identifier|unexpected token|failed to synthesize|maximum (?:number|recursion)|recursion depth|deep recursion|deterministic timeout/);
    if(reject){assert.notEqual(result.status,0,name);assert.match(text,reject);}
    else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
  }
  for(const name of order){put(baseline,name,staged.get(name));run(baseline,name,{output:true});}
  writeFileSync(join(baseline,'build-order.json'),JSON.stringify(order,null,2)+'\n');
  writeFileSync(join(baseline,'source-sha256.json'),JSON.stringify(Object.fromEntries(order.map(n=>[n,sha(staged.get(n))])),null,2)+'\n');
  const proof=staged.get('PosArgLoweringCorrespondence');
  const replaceOnce=(text,needle,replacement)=>{
    assert.equal(text.split(needle).length,2,'unique reviewed source change');return text.replace(needle,replacement);
  };
  // Recover the saved initial theorem without reading a private prototype path.
  let initial=replaceOnce(proof,
    '    ArgumentTrace.read Generated.pegGrammar ind (fuel-2) input = .ok (some (rest,fields)) ∧\n    ((∃ chars,',
    '    (∃ chars,');
  initial=replaceOnce(initial,'(KeywordLowering.unquote chars))])))) := by','(KeywordLowering.unquote chars))]))) := by');
  initial=replaceOnce(initial,'  refine ⟨child,?_⟩\n','');
  assert.equal(sha(initial),'ab13e073942ec6c64d9a6f2a080d0c8e34233801a4e8ad78a28953b92ace158a','saved initial source');
  const publicType=text=>{
    const start=text.indexOf('theorem I1_capture_lower'),end=text.indexOf(' := by',start);
    assert.ok(start>=0&&end>start);return text.slice(start,end);
  };
  writeFileSync(join(baseline,'initial-source.txt'),initial);
  writeFileSync(join(baseline,'type-change.json'),JSON.stringify({initial:publicType(initial),strengthened:publicType(proof)},null,2)+'\n');
  const runtime=`import PosArgTrace
import ArgumentLoweringCorrespondence
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  let input := "abcde]".toList
  let result := PosArgTrace.read Generated.pegGrammar 0 100 input
  match result with
  | .ok (some _) =>
    unless reprStr result == reprStr (ArgumentTrace.read Generated.pegGrammar 0 98 input) do
      throw (IO.userError "PosArg child result differs at original input and fuel")
  | _ => throw (IO.userError "unexpected PosArg non-success")
`;
  put(baseline,'Runtime',runtime);run(baseline,'Runtime');
  const model=staged.get('PosArgTrace'),applied=[];
  for(const mode of ['guard-drop','wrong-wrapper']){
    const dir=join(work,'posarg-lowering-'+mode);mkdirSync(dir);
    const changed=mode==='guard-drop'
      ?replaceOnce(model,'| .notPred predicate,input =>\n    (recognizeEnv grammar env fuel (.notPred predicate) input).map\n      (fun result => result.map fun rest => (rest,[]))','| .notPred predicate,input =>\n    (recognizeEnv grammar env fuel (.notPred predicate) input).map\n      (fun result => result.map fun rest => (rest.drop 1,[]))')
      :replaceOnce(model,'KeywordTrace.finish grammar "PosArg" input','KeywordTrace.finish grammar "Argument" input');
    put(dir,'PosArgTrace',changed);run(dir,'PosArgTrace',{output:true});
    for(const name of ['ArgumentTrace','ArgumentLoweringCorrespondence']){
      put(dir,name,staged.get(name));assert.equal(readFileSync(join(dir,name+'.lean'),'utf8'),staged.get(name));
      run(dir,name,{output:true});
    }
    put(dir,'PosArgLoweringCorrespondence',proof);
    assert.equal(readFileSync(join(dir,'PosArgLoweringCorrespondence.lean'),'utf8'),proof);
    run(dir,'PosArgLoweringCorrespondence',{reject:/type mismatch|unsolved goals|tactic .* failed/});
    put(dir,'Runtime',runtime);run(dir,'Runtime',{reject:/PosArg child result differs at original input and fuel/});
    const fields=mode==='guard-drop'?'[.node "Argument" [.token "Word" "de".toList]]':'[.node "Argument" [.node "Argument" [.token "Word" "abcde".toList]]]';
    put(dir,'Counterexample',`import PosArgTrace
import ArgumentLoweringCorrespondence
attribute [local instance] PegModel.undeclaredEnv
example : PosArgTrace.read Generated.pegGrammar 0 100 "abcde]".toList = .ok (some ([']'],${fields})) := by rfl
example : ArgumentTrace.read Generated.pegGrammar 0 98 "abcde]".toList = .ok (some ([']'],[.node "Argument" [.token "Word" "abcde".toList]])) := by rfl
example : PosArgTrace.read Generated.pegGrammar 0 100 "abcde]".toList ≠ ArgumentTrace.read Generated.pegGrammar 0 98 "abcde]".toList := by intro h; cases h
`);run(dir,'Counterexample');
    applied.push({mode,sha256:sha(readFileSync(join(dir,'PosArgLoweringCorrespondence.lean'),'utf8'))});
    writeFileSync(join(dir,'source-sha256.json'),JSON.stringify(Object.fromEntries(['PosArgTrace','ArgumentTrace','ArgumentLoweringCorrespondence','PosArgLoweringCorrespondence'].map(n=>[n,sha(readFileSync(join(dir,n+'.lean'),'utf8'))])),null,2)+'\n');
  }
  writeFileSync(join(baseline,'proof-correspondence.json'),JSON.stringify({initial:sha(initial),strengthened:sha(proof),applied},null,2)+'\n');
  return {modules:targets.length,boundaries:5,semanticMutants:2,runtimeWitnesses:2,
    closedControls:6,argumentControls:4,freshDeps:order.length,
    scope:'Computed PosArg success entails same-input/rest Argument success at fuel-2 and exact Word/String positional value. Splat/ExprArg/CommandArg successful capture and Haskell G01101/G01018 diagnostics remain outside this result. Old Argument proof failures and infrastructure failures are not semantic rejection evidence.'};
}
