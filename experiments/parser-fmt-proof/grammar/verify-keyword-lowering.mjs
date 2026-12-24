import assert from 'node:assert/strict';
import {copyFileSync,mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';

export function verifyKeywordLowering({here,work,lean,growthEnv}){
 const compile=(name,{directory=work,output=false,reject=false,pattern=/type mismatch|unsolved goals|tactic .* failed/}={})=>{
  const result=spawnSync(lean,output?['-o',join(directory,name+'.olean'),join(directory,name+'.lean')]:[join(directory,name+'.lean')],
   {...growthEnv,cwd:directory,env:{...growthEnv.env,LEAN_PATH:directory+':'+work}});
  assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
  const text=result.stdout+result.stderr;
  if(reject){assert.notEqual(result.status,0,name);assert.match(text,pattern);assert.doesNotMatch(text,/unknown package|unknown module|unknown identifier|unknown constant|invalid dotted identifier|unexpected token|failed to synthesize|maximum number of heartbeats/);}
  else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
  return result.stdout;
 };
 const modules=['KeywordLoweringShape','KeywordLoweringShapeBoundary'];
 for(const name of modules){copyFileSync(join(here,name+'.lean'),join(work,name+'.lean'));compile(name,{output:true});}
 const keyword=readFileSync(join(here,'KeywordTraceModel.lean'),'utf8');
 const original=readFileSync(join(here,'KeywordTrace.lean'),'utf8');
 const declarations=[...original.matchAll(/^(?:private )?(?:def|abbrev|inductive|theorem|#print|end)\b/gm)];
 const definitions=declarations.map((match,index)=>original.slice(match.index,declarations[index+1]?.index??original.length)).filter(text=>text.startsWith('def '));
 assert.equal(definitions.length,5);
 const pure='import KeywordTraceModel\nvariable [PegModel.ParseEnv]\nnamespace KeywordTrace\nopen PegModel CstWrapper\n'+definitions.join('')+'end KeywordTrace\n';
 const argument=readFileSync(join(here,'ArgumentTrace.lean'),'utf8');const end=argument.indexOf('theorem I1_quoted_capture');assert.ok(end>=0);
 const argumentPure=argument.slice(0,end)+'end ArgumentTrace\n';
 const proof=readFileSync(join(here,'KeywordLoweringShape.lean'),'utf8');
 const start=keyword.indexOf('def keyword');assert.ok(start>=0);
 const dropped=keyword.slice(0,start)+keyword.slice(start).replace('else bodyEnv grammar [("ind", ind)] "KeywordArgument" ["ind"]','else (bodyEnv grammar [("ind", ind)] "KeywordArgument" ["ind"]').replace('source) input','source) input).map (fun answer => answer.map fun (rest,_) => (rest,[]))');assert.notEqual(dropped,keyword);
 const nameEmpty=pure.replace('(rest,TokenLowering.arguments children)','(rest,(TokenLowering.arguments children).map fun (_,value) => ([],value))');assert.notEqual(nameEmpty,pure);
 const valueEmpty=pure.replace('(rest,TokenLowering.arguments children)','(rest,(TokenLowering.arguments children).map fun (name,_) => (name,QuotedKeywords.Value.word []))');assert.notEqual(valueEmpty,pure);
 const runtime=`import KeywordTrace
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  let got := KeywordTrace.keyword Generated.pegGrammar 0 512 "key=cinder]".toList
  let .ok (some (_, [.node "KeywordArgument" [.token "Word" name,.token "Eq" _,.token "Word" chars]])) := got
    | throw (IO.userError "missing keyword capture shape")
  let .ok (some (_,[(outName,QuotedKeywords.Value.word value)])) := KeywordTrace.lower got
    | throw (IO.userError "missing keyword AST singleton")
  unless name == outName do throw (IO.userError "different keyword AST name")
  unless chars == value do throw (IO.userError "different keyword AST value")
`;
 writeFileSync(join(work,'KeywordLoweringRuntime.lean'),runtime);compile('KeywordLoweringRuntime');
 for(const [name,modelSource,traceSource]of[['DropCapture',dropped,pure],['EmptyName',keyword,nameEmpty],['EmptyValue',keyword,valueEmpty]]){
  const directory=join(work,'keyword-lowering-'+name);mkdirSync(directory);
  writeFileSync(join(directory,'KeywordTraceModel.lean'),modelSource);compile('KeywordTraceModel',{directory,output:true});
  writeFileSync(join(directory,'KeywordTrace.lean'),traceSource);compile('KeywordTrace',{directory,output:true});
  copyFileSync(join(here,'ArgumentTraceModel.lean'),join(directory,'ArgumentTraceModel.lean'));compile('ArgumentTraceModel',{directory,output:true});
  writeFileSync(join(directory,'ArgumentTrace.lean'),argumentPure);compile('ArgumentTrace',{directory,output:true});
  for(const dep of ['KwArgTraceModel','ArgumentLoweringShape']){copyFileSync(join(here,dep+'.lean'),join(directory,dep+'.lean'));compile(dep,{directory,output:true});}
  writeFileSync(join(directory,'KeywordLoweringShape.lean'),proof);compile('KeywordLoweringShape',{directory,reject:true});
  writeFileSync(join(directory,'KeywordLoweringRuntime.lean'),runtime);compile('KeywordLoweringRuntime',{directory,reject:true,pattern:/missing keyword capture shape|missing keyword AST singleton|different keyword AST (name|value)/});
  if(name!=='DropCapture'){
   const position=proof.indexOf('private theorem lower_corresponds');assert.ok(position>=0);
   writeFileSync(join(directory,'KeywordLoweringShapeOnly.lean'),proof.slice(0,position)+'\nend KeywordLoweringShape\n');compile('KeywordLoweringShapeOnly',{directory});
  }
 }
 return {modules:modules.length,semanticMutants:3,runtimeWitnesses:3,shapeOnlyControls:2};
}
