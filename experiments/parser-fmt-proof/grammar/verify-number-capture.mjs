import assert from 'node:assert/strict';
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';

export function verifyNumberCapture({here,work,lean,growthEnv}) {
  const source=name=>readFileSync(join(name==='Generated'?work:here,name+'.lean'),'utf8');
  const put=(dir,name,text)=>writeFileSync(join(dir,name+'.lean'),text);
  const sha=text=>createHash('sha256').update(text).digest('hex');
  const targets=['NumberCaptureShape','NumberCaptureShapeBoundary'];
  const sources=new Map(),order=[];
  const visit=name=>{
    if(sources.has(name))return;
    const text=source(name);sources.set(name,text);
    for(const match of text.matchAll(/^import (\w+)\s*$/gm))visit(match[1]);
    order.push(name);
  };
  targets.forEach(visit);
  assert.equal(order.length,14,'reviewed full source closure, including two new modules');
  const baseline=join(work,'number-capture-baseline');mkdirSync(baseline);
  const compile=(dir,name,{output=false,reject=null,firstErrorRange=null}={})=>{
    const result=spawnSync(lean,output?['-o',name+'.olean',name+'.lean']:[name+'.lean'],
      {...growthEnv,cwd:dir,env:{...growthEnv.env,LEAN_PATH:dir===baseline?baseline:dir+':'+baseline}});
    const text=(result.stdout??'')+(result.stderr??'');writeFileSync(join(dir,name+'.log'),text);
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
    assert.doesNotMatch(text,/unknown (?:identifier|module|package|constant)|invalid dotted identifier|unexpected token|failed to synthesize|maximum (?:number|recursion)|recursion depth|deep recursion|deterministic timeout/);
    if(reject){
      assert.notEqual(result.status,0,name);assert.match(text,reject);
      if(firstErrorRange){
        const error=text.match(/NumberCaptureShape\.lean:(\d+):\d+: error:/);
        assert.ok(error,'new proof must supply the first semantic error');
        assert.ok(Number(error[1])>=firstErrorRange[0]&&Number(error[1])<firstErrorRange[1],text);
      }
    }else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
  };
  for(const name of order){put(baseline,name,sources.get(name));compile(baseline,name,{output:true});}
  writeFileSync(join(baseline,'build-order.json'),JSON.stringify(order,null,2)+'\n');
  writeFileSync(join(baseline,'source-sha256.json'),JSON.stringify(Object.fromEntries(order.map(n=>[n,sha(sources.get(n))])),null,2)+'\n');
  const cases=[
    {input:'7]',rest:']',chars:'7',children:'[]'},
    {input:'0.10e-2]',rest:']',chars:'0.10e-2',children:'[]'},
    {input:'12e+]',rest:'e+]',chars:'12',children:'[]'},
    {input:'9e3!',rest:'!',chars:'9e3',children:'[.node "sentinel" [.token "Word" "ignored".toList]]'},
  ];
  const chars=text=>JSON.stringify(text)+'.toList';
  const project=c=>`CstWrapper.project Generated.pegGrammar "Number" 100 ${chars(c.input)} ${c.children}`;
  const raw=c=>`PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref "Number" []) ${chars(c.input)}`;
  const runtime='import CstWrapper\nattribute [local instance] PegModel.undeclaredEnv\n#eval show IO Unit from do\n'+cases.map(c=>`  do
    let input := ${chars(c.input)}
    let expectedRest := ${chars(c.rest)}
    let .ok (some rawRest) := ${raw(c)}
      | throw (IO.userError "unexpected Number recognition failure")
    unless rawRest == expectedRest do
      throw (IO.userError "unexpected Number recognition change")
    let .ok (some (rest,fields)) := ${project(c)}
      | throw (IO.userError "unexpected Number capture failure")
    unless rest == expectedRest && reprStr fields == reprStr [CstWrapper.Element.token "Number" (CstWrapper.consumed input rest)] do
      throw (IO.userError "Number capture changed original spelling")
`).join('');
  put(baseline,'Runtime',runtime);compile(baseline,'Runtime');
  const originalClosed='import CstWrapper\nattribute [local instance] PegModel.undeclaredEnv\n'+cases.map(c=>`example : ${project(c)} = .ok (some (${chars(c.rest)},[.token "Number" ${chars(c.chars)}])) := by rfl\n`).join('');
  put(baseline,'OriginalControls',originalClosed);compile(baseline,'OriginalControls');
  const fullWrapper=sources.get('CstWrapper');
  const cutoff=fullWrapper.indexOf('theorem I1_generated_word_token ');
  assert.ok(cutoff>0);assert.equal(fullWrapper.split('theorem I1_generated_word_token ').length,2);
  const prefix=fullWrapper.slice(0,cutoff);
  assert.deepEqual([...prefix.matchAll(/^(?:private )?(?:theorem|def|inductive) (\w+)/gm)].map(m=>m[1]),
    ['Element','consumed','wrap','project','consumed_append','wrap_token','wrap_inline','wrap_node']);
  const original=prefix+'end CstWrapper\n';
  const focused=join(work,'number-capture-wrapper-baseline');mkdirSync(focused);
  put(focused,'CstWrapper',original);compile(focused,'CstWrapper',{output:true});
  put(focused,'NumberCaptureShape',sources.get('NumberCaptureShape'));compile(focused,'NumberCaptureShape',{output:true});
  put(focused,'Runtime',runtime);compile(focused,'Runtime');
  writeFileSync(join(work,'number-capture-wrapper-extraction.json'),JSON.stringify({sourceSha256:sha(fullWrapper),prefixSha256:sha(prefix),startLine:1,endLine:fullWrapper.slice(0,cutoff).split('\n').length-1,
    declarations:['Element','consumed','wrap','project','consumed_append','wrap_token','wrap_inline','wrap_node'],excluded:'Old Word/StringLit/Eq canonical theorems are excluded only from mutation focus; all compile in original full baseline.'},null,2)+'\n');
  const needle='| .ok (some rest) => .ok (some (rest,wrap grammar name input rest children))';
  assert.equal(original.split(needle).length,2,'unique project success branch');
  const replacement='| .ok (some rest) => .ok (some (rest,if name == "Number" then [.token name ((consumed input rest).drop 1)] else wrap grammar name input rest children))';
  const mutant=original.replace(needle,replacement);
  const projectStart=original.indexOf('def project '),projectEnd=original.indexOf('theorem consumed_append ');
  assert.ok(projectStart>=0&&projectEnd>projectStart);
  assert.equal(mutant.slice(0,projectStart),original.slice(0,projectStart));
  assert.equal(mutant.slice(mutant.indexOf('theorem consumed_append ')),original.slice(projectEnd),'all original wrapper proofs remain exact');
  const dir=join(work,'number-capture-drop-payload-head');mkdirSync(dir);
  put(dir,'CstWrapper',mutant);compile(dir,'CstWrapper',{output:true});
  const proof=sources.get('NumberCaptureShape');
  const shapeLine=proof.slice(0,proof.indexOf('theorem I1_capture_shape ')).split('\n').length;
  const dependentLine=proof.slice(0,proof.indexOf('theorem I1_capture_nonempty ')).split('\n').length;
  assert.ok(shapeLine>1&&dependentLine>shapeLine);
  put(dir,'NumberCaptureShape',proof);
  assert.equal(readFileSync(join(dir,'NumberCaptureShape.lean'),'utf8'),proof);
  compile(dir,'NumberCaptureShape',{reject:/type mismatch|unsolved goals|tactic .* failed/,firstErrorRange:[shapeLine,dependentLine]});
  put(dir,'Runtime',runtime);compile(dir,'Runtime',{reject:/Number capture changed original spelling/});
  const closed='import CstWrapper\nattribute [local instance] PegModel.undeclaredEnv\n'+cases.map(c=>`example : ${raw(c)} = .ok (some ${chars(c.rest)}) := by rfl
example : ${project(c)} = .ok (some (${chars(c.rest)},[.token "Number" (${chars(c.chars)}.drop 1)])) := by rfl
example : ${chars(c.chars)}.drop 1 ≠ ${chars(c.chars)} := by decide
`).join('');
  put(dir,'Counterexample',closed);compile(dir,'Counterexample');
  writeFileSync(join(dir,'source-sha256.json'),JSON.stringify({CstWrapper:sha(mutant),NumberCaptureShape:sha(proof),Generated:sha(sources.get('Generated')),PegModel:sha(sources.get('PegModel'))},null,2)+'\n');
  writeFileSync(join(work,'number-capture-proof-correspondence.json'),JSON.stringify({original:sha(proof),fullBaseline:sha(readFileSync(join(baseline,'NumberCaptureShape.lean'),'utf8')),prefixBaseline:sha(readFileSync(join(focused,'NumberCaptureShape.lean'),'utf8')),originalPrefix:sha(prefix),applied:sha(readFileSync(join(dir,'NumberCaptureShape.lean'),'utf8')),boundary:sha(sources.get('NumberCaptureShapeBoundary')),unchangedWrapperProofSuffix:sha(original.slice(projectEnd)),firstErrorMustBeWithin:[shapeLine,dependentLine],modelPatch:{needle,replacement}},null,2)+'\n');
  return {modules:2,boundaries:3,semanticMutants:1,runtimeWitnesses:1,closedControls:16,
    originalControls:4,recognizerControls:4,freshDeps:order.length,freshDependencyBuilds:order.length-targets.length,mutantModelBuilds:1,focusedBaselineBuilds:2,prefixGenericTheorems:4,
    excludedCanonicalControls:['I1_generated_word_token','I1_generated_quoted_token','I1_generated_eq_token','I1_generated_argvalue_inline','I1_generated_keyword_node'],
    scope:'Full original source closure rebuilt; only Number project payload changes in a private CstWrapper copy. Exact wrapper prefix baseline and all four original generic wrapper proofs compile before the new shape theorem rejects; old canonical wrapper proofs are excluded from mutation focus, not counted as rejection. Dependent nonempty failure is not an additional mutant. Numeric values, full lexical decomposition, Haskell and diagnostics are not proved.'};
}
