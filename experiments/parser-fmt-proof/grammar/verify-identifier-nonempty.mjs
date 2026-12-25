import assert from 'node:assert/strict';
import {copyFileSync,mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';

export function verifyIdentifierNonempty({here,work,lean,growthEnv}) {
  const source=name=>readFileSync(join(here,name+'.lean'),'utf8');
  const put=(dir,name,text)=>writeFileSync(join(dir,name+'.lean'),text);
  const compile=(name,{dir=work,output=false,reject=false,pattern=/type mismatch|unsolved goals|tactic .* failed/}={})=>{
    const result=spawnSync(lean,output?['-o',name+'.olean',name+'.lean']:[name+'.lean'],
      {...growthEnv,cwd:dir,env:{...growthEnv.env,LEAN_PATH:dir}});
    const text=(result.stdout??'')+(result.stderr??'');writeFileSync(join(dir,name+'.log'),text);
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
    assert.doesNotMatch(text,/unknown (?:package|module|identifier|constant)|invalid dotted identifier|unexpected token|failed to synthesize|maximum (?:number|recursion)|recursion depth|deep recursion|deterministic timeout/);
    if(reject){assert.notEqual(result.status,0,name);assert.match(text,pattern);}
    else {assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
  };
  const modules=['ExprIdentPayloadNonempty','ExprIdentPayloadNonemptyBoundary'];
  for(const name of modules){copyFileSync(join(here,name+'.lean'),join(work,name+'.lean'));compile(name,{output:true});}
  const range=(text,startMarker,endMarker)=>{
    assert.equal(text.split(startMarker).length,2,startMarker);
    assert.equal(text.split(endMarker).length,2,endMarker);
    const start=text.indexOf(startMarker),end=text.indexOf(endMarker);
    assert.ok(end>start);
    return {text:text.slice(start,end),startLine:text.slice(0,start).split('\n').length,endLine:text.slice(0,end).split('\n').length-1};
  };
  // Keep the generic theorem's complete type and proof, not the old Generated
  // AddExpr example which changes truth value under this grammar mutation.
  const generic=range(source('PegModelTest'),'theorem class_total ','def prefixClassExpected');
  assert.deepEqual([...generic.text.matchAll(/^(?:def|theorem|axiom|opaque) (\w+)/gm)].map(m=>m[1]),['class_total']);
  const wrapper=range(source('CstWrapper'),'namespace CstWrapper','theorem I1_generated_word_token');
  assert.deepEqual([...wrapper.text.matchAll(/^(?:inductive|def|theorem|axiom|opaque) (\w+)/gm)].map(m=>m[1]),
    ['Element','consumed','wrap','project','consumed_append','wrap_token','wrap_inline','wrap_node']);
  const testPrefix='import PegModel\nvariable [PegModel.ParseEnv]\nnamespace PegModelTest\n',testSuffix='end PegModelTest\n';
  const wrapperPrefix='import Generated\nimport PegModelTest\nvariable [PegModel.ParseEnv]\n',wrapperSuffix='end CstWrapper\n';
  const generated=readFileSync(join(work,'Generated.lean'),'utf8');
  const lines=generated.split('\n'),positions=lines.flatMap((line,index)=>line.includes('name := "ExprIdent"')?[index]:[]);
  assert.equal(positions.length,1);const index=positions[0];
  const needle='.charClass [(97, 122), (65, 90), (95, 95)] "[a-zA-Z_]"';
  assert.equal(lines[index].split(needle).length,2);lines[index]=lines[index].replace(needle,'.lit "" "\\\"\\\""');
  assert.equal(generated.split('\n').filter((line,index)=>line!==lines[index]).length,1);
  const mutated=lines.join('\n');
  const runtime=`import ExprIdentTrace
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  match ExprIdentTrace.capture 30 [']'] with
  | .ok (some (_,fields)) =>
    let [.token "ExprIdent" chars] := fields
      | throw (IO.userError "unexpected token shape")
    if chars.isEmpty then throw (IO.userError "accepted empty ExprIdent payload")
  | _ => pure ()
`;
  const baseline=`import ExprIdentTrace
attribute [local instance] PegModel.undeclaredEnv
example : PegModel.recognizeEnv Generated.pegGrammar [] 30 (.ref "ExprIdent" []) [']'] = .ok none := by rfl
example : ExprIdentTrace.capture 30 [']'] = .ok none := by rfl
`;
  const counter=`import ExprIdentTrace
attribute [local instance] PegModel.undeclaredEnv
example : Generated.pegGrammar.tokens.contains "ExprIdent" = true := by decide
example : Generated.pegGrammar.inline.contains "ExprIdent" = false := by decide
example : PegModel.recognizeEnv Generated.pegGrammar [] 30 (.ref "ExprIdent" []) [']'] = .ok (some [']']) := by rfl
example : ExprIdentTrace.capture 30 [']'] = .ok (some ([']'],[.token "ExprIdent" []])) := by rfl
example : CstWrapper.consumed [']'] [']'] = [] := by rfl
`;
  const order=['PegModel','Generated','PegModelTest','CstWrapper','ExprIdentTrace','ExprIdentLoweringShape','SuffixSafety'];
  const proof=source('ExprIdentPayloadNonempty');
  for(const mutant of [false,true]){
    const dir=join(work,'identifier-nonempty-'+(mutant?'empty-head':'baseline'));mkdirSync(dir);
    for(const name of order){
      let text=name==='Generated'?(mutant?mutated:generated):source(name);
      if(name==='PegModelTest')text=testPrefix+generic.text+testSuffix;
      if(name==='CstWrapper')text=wrapperPrefix+wrapper.text+wrapperSuffix;
      put(dir,name,text);
      if(name==='PegModelTest')assert.equal(readFileSync(join(dir,name+'.lean'),'utf8').slice(testPrefix.length,-testSuffix.length),generic.text);
      if(name==='CstWrapper')assert.equal(readFileSync(join(dir,name+'.lean'),'utf8').slice(wrapperPrefix.length,-wrapperSuffix.length),wrapper.text);
      compile(name,{dir,output:true});
    }
    put(dir,'ExprIdentPayloadNonempty',proof);
    assert.equal(readFileSync(join(dir,'ExprIdentPayloadNonempty.lean'),'utf8'),source('ExprIdentPayloadNonempty'));
    compile('ExprIdentPayloadNonempty',{dir,output:!mutant,reject:mutant});
    put(dir,'Runtime',runtime);compile('Runtime',{dir,reject:mutant,pattern:/accepted empty ExprIdent payload/});
    put(dir,'Counterexample',mutant?counter:baseline);compile('Counterexample',{dir});
  }
  return {modules:2,semanticMutants:1,runtimeWitnesses:1,boundaries:6,
    baselineClosedControls:2,mutantClosedControls:5,freshDependencyBuilds:14,
    genericExtractionRanges:{PegModelTest:[generic.startLine,generic.endLine],CstWrapper:[wrapper.startLine,wrapper.endLine]},
    omittedCanonicalProofs:['PegModelTest except class_total','CstWrapper generated-rule corollaries'],
    scope:'Generated ExprIdent head mutation with exact generic dependency extraction; token metadata and wrapper computations unchanged'};
}
