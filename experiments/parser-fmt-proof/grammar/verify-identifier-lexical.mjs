import assert from 'node:assert/strict';
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';

export function verifyIdentifierLexical({here,work,lean,growthEnv}) {
  const source=name=>readFileSync(join(name==='Generated'?work:here,name+'.lean'),'utf8');
  const sha=text=>createHash('sha256').update(text).digest('hex');
  const put=(dir,name,text)=>writeFileSync(join(dir,name+'.lean'),text);
  const bodies=['CharacterClassStar','ExprIdentLexicalSuccess','ExprIdentCaptureLexical'];
  const targets=bodies.flatMap(name=>[name,name+'Boundary']);
  const staged=new Map(),order=[];
  function visit(name){
    if(staged.has(name))return;
    const text=source(name);staged.set(name,text);
    for(const match of text.matchAll(/^import (\w+)\s*$/gm))visit(match[1]);
    order.push(name);
  }
  targets.forEach(visit);
  assert.equal(order.length,18,'reviewed source-only closure');
  function run(dir,name,{output=false,reject=null}={}){
    const result=spawnSync(lean,output?['-o',name+'.olean',name+'.lean']:[name+'.lean'],
      {...growthEnv,cwd:dir,env:{...growthEnv.env,LEAN_PATH:dir}});
    const text=(result.stdout??'')+(result.stderr??'');
    writeFileSync(join(dir,name+'.log'),text);
    assert.equal(result.error,undefined);assert.equal(result.signal,null);
    assert.equal(typeof result.status,'number');
    assert.doesNotMatch(text,/unknown (?:identifier|module|package|constant)|invalid dotted identifier|unexpected token|failed to synthesize|maximum (?:number|recursion)|recursion depth|deep recursion|deterministic timeout/);
    if(reject){assert.notEqual(result.status,0,name);assert.match(text,reject);}
    else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
  }
  const baseline=join(work,'identifier-lexical-baseline');mkdirSync(baseline);
  for(const name of order){put(baseline,name,staged.get(name));run(baseline,name,{output:true});}
  writeFileSync(join(baseline,'build-order.json'),JSON.stringify(order,null,2)+'\n');
  writeFileSync(join(baseline,'source-sha256.json'),JSON.stringify(Object.fromEntries(order.map(n=>[n,sha(staged.get(n))])),null,2)+'\n');

  function extract(name,start,end,expected){
    const text=staged.get(name),a=text.indexOf(start),b=text.indexOf(end,a);
    assert.ok(a>=0&&b>a,name);assert.equal(text.split(start).length,2,name);
    const body=text.slice(a,b);
    const declarations=[...body.matchAll(/^(?:private )?(?:theorem|def|inductive) (\w+)/gm)].map(m=>m[1]);
    assert.deepEqual(declarations,expected,name);
    return {body,sourceModule:name,startLine:text.slice(0,a).split('\n').length,
      endLine:text.slice(0,b).split('\n').length-1,sha256:sha(body)};
  }
  const generic=extract('PegModelTest','theorem class_total ','def prefixClassExpected',['class_total']);
  const wrapper=extract('CstWrapper','namespace CstWrapper','theorem I1_generated_word_token',
    ['Element','consumed','wrap','project','consumed_append','wrap_token','wrap_inline','wrap_node']);
  const lexical=extract('ExpressionIdentTotal','private def leading','private def first',
    ['leading','continuing','starts','continues']);
  const focusSources={
    PegModel:staged.get('PegModel'),Generated:staged.get('Generated'),
    PegModelTest:'import PegModel\nvariable [PegModel.ParseEnv]\nnamespace PegModelTest\n'+generic.body+'end PegModelTest\n',
    CstWrapper:'import Generated\nimport PegModelTest\nvariable [PegModel.ParseEnv]\n'+wrapper.body+'end CstWrapper\n',
    ExpressionIdentTotal:'import Generated\nimport PegModelTest\nvariable [PegModel.ParseEnv]\nnamespace ExpressionIdentTotal\n'+lexical.body+'end ExpressionIdentTotal\n',
    CharacterClassStar:staged.get('CharacterClassStar')
  };
  const generated=focusSources.Generated;
  const lines=generated.split('\n').filter(line=>line.includes('name := "ExprIdent",'));
  assert.equal(lines.length,1,'unique actual ExprIdent rule');
  const rule=lines[0];assert.match(rule,/items := \[\.charClass .*\.star \(\.charClass/);
  const proof=staged.get('ExprIdentLexicalSuccess');
  const proofHashes=[];
  for(const mode of ['baseline','digit-head','hyphen-tail']){
    const dir=join(work,'identifier-lexical-focus-'+mode);mkdirSync(dir);
    for(const [name,text] of Object.entries(focusSources))put(dir,name,text);
    if(mode!=='baseline'){
      const needle=mode==='digit-head'?'[(97, 122), (65, 90), (95, 95)]':'[(97, 122), (65, 90), (48, 57), (95, 95)]';
      const replacement=mode==='digit-head'?'[(97, 122), (65, 90), (95, 95), (48, 57)]':'[(97, 122), (65, 90), (48, 57), (95, 95), (45, 45)]';
      assert.equal(rule.split(needle).length,2,'unique selected range');
      put(dir,'Generated',generated.replace(rule,rule.replace(needle,replacement)));
    }
    assert.equal(readFileSync(join(dir,'PegModelTest.lean'),'utf8'),focusSources.PegModelTest);
    assert.equal(readFileSync(join(dir,'CstWrapper.lean'),'utf8'),focusSources.CstWrapper);
    assert.equal(readFileSync(join(dir,'ExpressionIdentTotal.lean'),'utf8'),focusSources.ExpressionIdentTotal);
    for(const name of Object.keys(focusSources))run(dir,name,{output:true});
    put(dir,'ExprIdentLexicalSuccess',proof);
    assert.equal(readFileSync(join(dir,'ExprIdentLexicalSuccess.lean'),'utf8'),proof);
    run(dir,'ExprIdentLexicalSuccess',{output:mode==='baseline',reject:mode==='baseline'?null:/type mismatch|unsolved goals|tactic .* failed/});
    const input=mode==='hyphen-tail'?'a-]':'0]';
    put(dir,'Runtime',`import CstWrapper
import ExpressionIdentTotal
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  match PegModel.recognizeEnv Generated.pegGrammar [] 20 (.ref "ExprIdent" []) "${input}".toList with
  | .ok (some rest) =>
    let chars := CstWrapper.consumed "${input}".toList rest
    match chars with
    | [] => throw (IO.userError "unexpected empty payload")
    | c::cs => unless ExpressionIdentTotal.starts c && cs.all ExpressionIdentTotal.continues do
      throw (IO.userError "accepted lexically invalid nonempty payload")
  | _ => pure ()
`);
    run(dir,'Runtime',{reject:mode==='baseline'?null:/accepted lexically invalid nonempty payload/});
    if(mode!=='baseline'){
      const chars=mode==='digit-head'?'0':'a-';
      const bad=mode==='digit-head'?"ExpressionIdentTotal.starts '0' = false":"ExpressionIdentTotal.continues '-' = false";
      put(dir,'Counterexample',`import CstWrapper
import ExpressionIdentTotal
attribute [local instance] PegModel.undeclaredEnv
example : PegModel.recognizeEnv Generated.pegGrammar [] 20 (.ref "ExprIdent" []) "${input}".toList = .ok (some [']']) := by rfl
example : CstWrapper.consumed "${input}".toList [']'] = "${chars}".toList := by rfl
example : CstWrapper.consumed "${input}".toList [']'] ≠ [] := by decide
example : ${bad} := by decide
`);run(dir,'Counterexample');
    }
    proofHashes.push({mode,proofSha256:sha(readFileSync(join(dir,'ExprIdentLexicalSuccess.lean'),'utf8'))});
    writeFileSync(join(dir,'source-sha256.json'),JSON.stringify(Object.fromEntries([...Object.keys(focusSources),'ExprIdentLexicalSuccess'].map(n=>[n,sha(readFileSync(join(dir,n+'.lean'),'utf8'))])),null,2)+'\n');
  }
  writeFileSync(join(baseline,'extraction.json'),JSON.stringify([generic,wrapper,lexical].map(({body,...metadata})=>metadata),null,2)+'\n');
  writeFileSync(join(baseline,'proof-sha256.json'),JSON.stringify({bodies:Object.fromEntries(bodies.map(n=>[n,sha(staged.get(n))])),applied:proofHashes},null,2)+'\n');
  return {modules:targets.length,boundaries:10,freshDeps:order.length,semanticMutants:2,
    runtimeWitnesses:2,closedControls:8,starControls:3,focusedFreshBuilds:18,
    scope:'ExprIdent recognition/capture lexical conditions; two raw-theorem mutations, capture bridge is not a third independent rejection',
    omittedCanonicalProofs:'focused variants extract only original class_total, CstWrapper prefix and lexical definitions; old finite/canonical theorems are excluded from semantic rejection counts'};
}
