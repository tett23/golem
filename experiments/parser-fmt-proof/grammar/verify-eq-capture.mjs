import assert from 'node:assert/strict';
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';

export function verifyEqCapture({here,work,lean,growthEnv}) {
  const read=name=>readFileSync(join(name==='Generated'?work:here,name+'.lean'),'utf8');
  const put=(dir,name,text)=>writeFileSync(join(dir,name+'.lean'),text);
  const sha=text=>createHash('sha256').update(text).digest('hex');
  function extract(sourceModule,start,end,names){
    const text=read(sourceModule),a=text.indexOf(start),b=text.indexOf(end,a);
    assert.ok(a>=0&&b>a);assert.equal(text.split(start).length,2);
    const body=text.slice(a,b);
    assert.deepEqual([...body.matchAll(/^(?:private )?(?:theorem|def|inductive) (\w+)/gm)].map(m=>m[1]),names);
    return {body,sourceModule,sourceSha256:sha(text),sha256:sha(body),
      startLine:text.slice(0,a).split('\n').length,endLine:text.slice(0,b).split('\n').length-1};
  }
  const literal=extract('PegModelTest','theorem literal_total ','theorem not_literal_total ',['literal_total']);
  const wrapper=extract('CstWrapper','namespace CstWrapper','theorem I1_generated_word_token',
    ['Element','consumed','wrap','project','consumed_append','wrap_token','wrap_inline','wrap_node']);
  const sources={PegModel:read('PegModel'),Generated:read('Generated'),
    PegModelTest:'import PegModel\nvariable [PegModel.ParseEnv]\nnamespace PegModelTest\n'+literal.body+'end PegModelTest\n',
    CstWrapper:'import Generated\nimport PegModelTest\nvariable [PegModel.ParseEnv]\n'+wrapper.body+'end CstWrapper\n'};
  const proof=read('EqCaptureShape'),boundary=read('EqCaptureShapeBoundary');
  const rules=sources.Generated.split('\n').filter(line=>line.includes('name := "Eq",'));
  assert.equal(rules.length,1);const rule=rules[0],needle='.lit "=" "\'=\'"';
  assert.equal(rule.split(needle).length,2,'unique actual Eq literal');
  function run(dir,name,{output=false,reject=null}={}){
    const result=spawnSync(lean,output?['-o',name+'.olean',name+'.lean']:[name+'.lean'],
      {...growthEnv,cwd:dir,env:{...growthEnv.env,LEAN_PATH:dir}});
    const text=(result.stdout??'')+(result.stderr??'');writeFileSync(join(dir,name+'.log'),text);
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
    assert.doesNotMatch(text,/unknown (?:identifier|module|package|constant)|invalid dotted identifier|unexpected token|failed to synthesize|maximum (?:number|recursion)|recursion depth|deep recursion|deterministic timeout/);
    if(reject){assert.notEqual(result.status,0,name);assert.match(text,reject);}
    else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
  }
  const runtime=`import CstWrapper
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  for text in ["=λ]",":λ]"] do
    let input := text.toList
    match CstWrapper.project Generated.pegGrammar "Eq" 10 input [] with
    | .ok (some (rest,fields)) =>
      unless input == '='::rest && reprStr fields == reprStr [CstWrapper.Element.token "Eq" ['=']] do
        throw (IO.userError "accepted non-equals Eq")
    | .ok none => pure ()
    | .error _ => throw (IO.userError "unexpected Eq error")
`;
  const applied=[];
  for(const mode of ['baseline','colon']){
    const dir=join(work,'eq-capture-'+mode);mkdirSync(dir);
    for(const [name,text] of Object.entries(sources))put(dir,name,text);
    if(mode==='colon')put(dir,'Generated',sources.Generated.replace(rule,rule.replace(needle,'.lit ":" "\':\'"')));
    assert.equal(readFileSync(join(dir,'PegModelTest.lean'),'utf8'),sources.PegModelTest);
    assert.equal(readFileSync(join(dir,'CstWrapper.lean'),'utf8'),sources.CstWrapper);
    for(const name of Object.keys(sources))run(dir,name,{output:true});
    put(dir,'EqCaptureShape',proof);assert.equal(readFileSync(join(dir,'EqCaptureShape.lean'),'utf8'),proof);
    run(dir,'EqCaptureShape',{output:mode==='baseline',reject:mode==='colon'?/type mismatch|unsolved goals|tactic .* failed/:null});
    if(mode==='baseline'){
      put(dir,'EqCaptureShapeBoundary',boundary);run(dir,'EqCaptureShapeBoundary',{output:true});
      put(dir,'Inspect',`import EqCaptureShape
attribute [local instance] PegModel.undeclaredEnv
#print EqCaptureShape.I1_capture
#print axioms EqCaptureShape.I1_capture
`);run(dir,'Inspect');
    }
    put(dir,'Runtime',runtime);run(dir,'Runtime',{reject:mode==='colon'?/accepted non-equals Eq/:null});
    if(mode==='colon'){
      put(dir,'Counterexample',`import CstWrapper
attribute [local instance] PegModel.undeclaredEnv
example : PegModel.recognizeEnv Generated.pegGrammar [] 3 (.ref "Eq" []) ":λ]".toList = .ok (some "λ]".toList) := by rfl
example : CstWrapper.project Generated.pegGrammar "Eq" 3 ":λ]".toList [] = .ok (some ("λ]".toList,[.token "Eq" [':']])) := by rfl
example : CstWrapper.project Generated.pegGrammar "Eq" 3 "=λ]".toList [] = .ok none := by rfl
example : ":λ]".toList ≠ '='::"λ]".toList := by decide
`);run(dir,'Counterexample');
    }
    applied.push({mode,proofSha256:sha(readFileSync(join(dir,'EqCaptureShape.lean'),'utf8'))});
    writeFileSync(join(dir,'source-sha256.json'),JSON.stringify(Object.fromEntries([...Object.keys(sources),'EqCaptureShape'].map(n=>[n,sha(readFileSync(join(dir,n+'.lean'),'utf8'))])),null,2)+'\n');
  }
  writeFileSync(join(work,'eq-capture-extraction.json'),JSON.stringify([literal,wrapper].map(({body,...rest})=>rest),null,2)+'\n');
  writeFileSync(join(work,'eq-capture-proof-sha256.json'),JSON.stringify({original:sha(proof),boundary:sha(boundary),applied},null,2)+'\n');
  return {modules:2,boundaries:4,semanticMutants:1,runtimeWitnesses:1,closedControls:4,
    freshDependencyBuilds:8,
    scope:'Actual Eq project success only; focused dependencies rebuild original literal_total and CstWrapper prefix exactly. Old finite/canonical proof failures are excluded. Whole AST, Haskell correspondence and diagnostics remain unproved.'};
}
