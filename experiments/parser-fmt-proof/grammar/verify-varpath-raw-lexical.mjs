import assert from 'node:assert/strict';
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';

export function verifyVarPathRawLexical({here,work,lean,growthEnv}) {
  const source=name=>readFileSync(join(name==='Generated'?work:here,name+'.lean'),'utf8');
  const put=(dir,name,text)=>writeFileSync(join(dir,name+'.lean'),text);
  const modules=['VarPathRawLexicalLowering','VarPathRawLexicalLoweringBoundary'];
  const staged=new Map(),order=[];
  const visit=name=>{
    if(staged.has(name))return;
    const text=source(name);staged.set(name,text);
    for(const match of text.matchAll(/^import (\w+)\s*$/gm))visit(match[1]);
    order.push(name);
  };
  for(const name of modules)visit(name);
  assert.equal(order.length,41,'expected reviewed raw lexical bridge closure');
  const baseline=join(work,'varpath-raw-lexical-baseline');mkdirSync(baseline);
  const compile=(name,output=false)=>{
    const result=spawnSync(lean,output?['-o',name+'.olean',name+'.lean']:[name+'.lean'],
      {...growthEnv,cwd:baseline,env:{...growthEnv.env,LEAN_PATH:baseline}});
    const text=(result.stdout??'')+(result.stderr??'');writeFileSync(join(baseline,name+'.log'),text);
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(result.status,0,text);
    assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'|unknown (?:package|module|identifier|constant)/);
  };
  for(const name of order){put(baseline,name,staged.get(name));compile(name,true);}
  writeFileSync(join(baseline,'build-order.txt'),order.join('\n')+'\n');
  writeFileSync(join(baseline,'source-sha256.json'),JSON.stringify(Object.fromEntries(order.map(name=>[name,createHash('sha256').update(staged.get(name)).digest('hex')])),null,2)+'\n');
  put(baseline,'Runtime',`import VarPathRawLexicalLowering
import ExpressionIdentTotal
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  for text in ["cinder7]","_.A7]星","A.nilBox._7]"] do
    let input := text.toList
    let .ok (some rawRest) := PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref "VarExpr" []) input
      | throw (IO.userError "missing raw variable path")
    let .ok (some (captureRest,fields)) := VarPathTrace.capture 100 input
      | throw (IO.userError "missing variable path capture")
    unless rawRest == captureRest do throw (IO.userError "different variable path remaining input")
    let [.node "VarExpr" children] := fields
      | throw (IO.userError "different variable path node")
    let names := ExprIdentConvertedNames.names children
    unless names == VarPathTrace.names fields do throw (IO.userError "different lowered variable names")
    unless names.all (fun name => match name with
      | [] => false
      | head::tail => ExpressionIdentTotal.starts head && tail.all ExpressionIdentTotal.continues) do
      throw (IO.userError "different raw variable path lexical conditions")
`);compile('Runtime');
  return {modules:modules.length,semanticMutants:0,freshDeps:order.length,boundaries:3,runtimeCases:3};
}
