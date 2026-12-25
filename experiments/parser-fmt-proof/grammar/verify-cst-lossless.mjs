import assert from 'node:assert/strict';
import {copyFileSync,mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {varCases,varRejected,varModelProgram} from './var-path-cases.mjs';
import { parseNative } from './native.mjs';

function checker({work,lean,growthEnv}){
  return (name,{output=false,reject=false,pattern=/unsolved goals|type mismatch|tactic .* failed/,directory=work,isolated=false}={})=>{
    const result=spawnSync(lean,output?['-o',join(directory,name+'.olean'),join(directory,name+'.lean')]:[join(directory,name+'.lean')],
      {...growthEnv,cwd:directory,env:{...growthEnv.env,LEAN_PATH:directory+(isolated?'':':'+work+(growthEnv.env.LEAN_PATH?':'+growthEnv.env.LEAN_PATH:''))}});
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
    const text=result.stdout+result.stderr;
    if(reject){assert.notEqual(result.status,0,name);assert.match(text,pattern);assert.doesNotMatch(text,/unknown package|unknown module|unknown identifier|unknown constant|unexpected token|failed to synthesize|maximum number of heartbeats/);}
    else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
    return result.stdout;
  };
}
function stage(here,directory,names){mkdirSync(directory,{recursive:true});for(const name of names)copyFileSync(join(here,name+'.lean'),join(directory,name+'.lean'));}
const suffixRuntime=`import PegModel
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  match PegModel.recognizeEnv (default : PegModel.Grammar) [] 1 (.lit "a" "'a'") "ab".toList with
  | .ok (some rest) => unless rest == ['b'] do throw (IO.userError "different literal suffix")
  | _ => throw (IO.userError "missing literal suffix")
`;
const renderRuntime=`import CstRenderModel
attribute [local instance] PegModel.undeclaredEnv
open CstWrapper
#eval show IO Unit from do
  let fields := [Element.node "VarExpr" [.token "ExprIdent" "cinder".toList,.token "Dot" ['.'],.token "ExprIdent" "value7".toList]]
  unless CstRender.render fields == "cinder.value7".toList do throw (IO.userError "different recursive CST rendering")
`;
const esRuntime=`import ExpressionTriviaTraceModel
import CstRender
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  match ExpressionTriviaTrace.capture 128 "%%a%%%%b%%]".toList with
  | .ok (some (rest,fields)) =>
    unless CstRender.render fields ++ rest == "%%a%%%%b%%]".toList do throw (IO.userError "different ES reconstruction")
  | _ => throw (IO.userError "missing ES reconstruction")
`;

export function verifyCstCore({here,work,lean,growthEnv}){
  const compile=checker({work,lean,growthEnv});
  const prerequisite=['CommentTotal','ExpressionTriviaEmpty'];
  const modules=['SuffixSafety','SuffixSafetyBoundary','CstRenderModel','CstRender','CstRenderBoundary',
    'ExpressionTriviaTraceModel','ExpressionTriviaTrace','ExpressionTriviaTraceBoundary',
    'CstTokenLossless','ExpressionTriviaLossless','ExpressionTriviaLosslessBoundary'];
  for(const name of [...prerequisite,...modules]){stage(here,work,[name]);compile(name,{output:!name.endsWith('Boundary')});}
  writeFileSync(join(work,'SuffixRuntime.lean'),suffixRuntime);compile('SuffixRuntime');
  const raw=readFileSync(join(here,'PegModel.lean'),'utf8'),at=raw.indexOf('def recognizeEnv ');assert.ok(at>0);
  const tail=raw.slice(at),needle='some (input.drop chars.length)';assert.equal(tail.split(needle).length,2);
  const changed=raw.slice(0,at)+tail.replace(needle,'some input.reverse');
  const suffixDirectory=join(work,'cst-lossless-suffix-mutant');stage(here,suffixDirectory,['SuffixSafety']);
  writeFileSync(join(suffixDirectory,'PegModel.lean'),changed);writeFileSync(join(suffixDirectory,'SuffixRuntime.lean'),suffixRuntime);
  compile('PegModel',{output:true,directory:suffixDirectory,isolated:true});
  compile('SuffixSafety',{reject:true,directory:suffixDirectory,isolated:true});
  compile('SuffixRuntime',{reject:true,pattern:/different literal suffix/,directory:suffixDirectory,isolated:true});

  const renderSource=readFileSync(join(here,'CstRenderModel.lean'),'utf8');
  writeFileSync(join(work,'CstRenderRuntime.lean'),renderRuntime);compile('CstRenderRuntime');
  for(const [name,before,after] of [
    ['DropToken','| .token _ chars => chars','| .token _ _ => []'],
    ['ReverseToken','| .token _ chars => chars','| .token _ chars => chars.reverse'],
    ['DropNode','| .node _ children => render children','| .node _ _ => []'],
  ]){
    const directory=join(work,'cst-lossless-render-'+name);stage(here,directory,['CstRender']);
    const text=renderSource.replace(before,after);assert.notEqual(text,renderSource,name);
    writeFileSync(join(directory,'CstRenderModel.lean'),text);writeFileSync(join(directory,'CstRenderRuntime.lean'),renderRuntime);
    compile('CstRenderModel',{output:true,directory});compile('CstRender',{reject:true,directory});
    compile('CstRenderRuntime',{reject:true,pattern:/different recursive CST rendering/,directory});
  }
  const esSource=readFileSync(join(here,'ExpressionTriviaTraceModel.lean'),'utf8');
  const esChanged=esSource.replace('(rest,front ++ fields)','(rest,fields ++ front)');assert.notEqual(esChanged,esSource);
  const esDirectory=join(work,'cst-lossless-es-mutant');stage(here,esDirectory,['ExpressionTriviaTrace','ExpressionTriviaLossless']);
  writeFileSync(join(esDirectory,'ExpressionTriviaTraceModel.lean'),esChanged);writeFileSync(join(esDirectory,'EsLosslessRuntime.lean'),esRuntime);
  compile('ExpressionTriviaTraceModel',{output:true,directory:esDirectory});compile('ExpressionTriviaTrace',{output:true,directory:esDirectory});
  compile('ExpressionTriviaLossless',{reject:true,directory:esDirectory});
  compile('EsLosslessRuntime',{reject:true,pattern:/different ES reconstruction/,directory:esDirectory});
  return {modules:modules.length,semanticMutants:5,runtimeWitnesses:5};
}

function cstFixtureProgram(){
  const vars=varCases.map(({text,suffix})=>`(${JSON.stringify(text)},${JSON.stringify(suffix)})`).join(',');
  const trivia=['', ' \t', '%%a%%', '%%a%%%%b%%', ' \t%%a%% %%=b%% ', '%%星%%'];
  return {trivia,program:`import Lean
import VarPathTraceModel
import ExpressionTriviaTraceModel
import CstRender
attribute [local instance] PegModel.undeclaredEnv
open CstWrapper
private def leaves : List Element → Except String (List (String × String))
  | [] => .ok []
  | .token name chars::rest => (leaves rest).map ((name,String.mk chars)::·)
  | _ => .error "non-token CST child"
#eval show IO Unit from do
  let vars : List (String × String) := [${vars}]
  for (text,suffix) in vars do
    match VarPathTrace.capture (text.length+128) text.toList with
    | .ok (some (rest,[.node "VarExpr" children])) =>
      match leaves children with
      | .ok tokens =>
        let rendered := String.mk (CstRender.render children)
        if rest != suffix.toList || (rendered++suffix) != text then throw (IO.userError "different VarExpr reconstruction")
        IO.println ((Lean.toJson (tokens.map fun (name,raw) => [name,raw])).compress)
      | _ => throw (IO.userError "different VarExpr CST shape")
    | _ => throw (IO.userError "missing VarExpr CST capture")
  let trivia : List String := [${trivia.map(JSON.stringify).join(',')}]
  for front in trivia do
    let text := front++"]"
    match ExpressionTriviaTrace.capture (text.length+128) text.toList with
    | .ok (some (rest,fields)) =>
      match leaves fields with
      | .ok tokens =>
        if rest != [']'] || String.mk (CstRender.render fields) != front then throw (IO.userError "different ES reconstruction")
        IO.println ((Lean.toJson (tokens.map fun (name,raw) => [name,raw])).compress)
      | _ => throw (IO.userError "different ES CST shape")
    | _ => throw (IO.userError "missing ES CST capture")
`};
}
export function verifyCstPath({here,work,lean,growthEnv,original}){
  const compile=checker({work,lean,growthEnv});
  const modules=['VarPathLossless','VarPathLosslessBoundary','VarPathRender','VarPathRenderBoundary'];
  for(const name of modules){stage(here,work,[name]);compile(name,{output:!name.endsWith('Boundary')});}
  const {trivia,program}=cstFixtureProgram();writeFileSync(join(work,'CstLosslessFixtures.lean'),program);
  const rows=compile('CstLosslessFixtures').trim().split('\n').map(JSON.parse);assert.equal(rows.length,varCases.length+trivia.length);
  const varModel=readFileSync(join(here,'VarPathTraceModel.lean'),'utf8');
  const changed=varModel.replace('ExpressionTriviaTrace.capture (fuel+1) input','CstWrapper.project Generated.pegGrammar "ES" (fuel+1) input []');assert.notEqual(changed,varModel);
  const directory=join(work,'cst-lossless-var-trivia-mutant');stage(here,directory,['VarPathLossless']);
  writeFileSync(join(directory,'VarPathTraceModel.lean'),changed);writeFileSync(join(directory,'CstLosslessFixtures.lean'),program);
  compile('VarPathTraceModel',{output:true,directory});
  // Keep the finite name/erasure controls, without importing stale proof objects.
  writeFileSync(join(directory,'VarNameErasureControls.lean'),varModelProgram());
  compile('VarNameErasureControls',{directory});
  compile('VarPathLossless',{reject:true,directory});
  compile('CstLosslessFixtures',{reject:true,pattern:/different VarExpr reconstruction/,directory});
  const grammar=join(work,'CstLosslessNative.hpeg'),input=join(work,'CstLosslessNative.gm');
  const native=(rule,text)=>{
    const source=original.replace('%syntax\n','%syntax\n%entry CstLosslessProbe\n%token CstLosslessRest\n')+
      `\nCstLosslessProbe :: ()\nCstLosslessProbe <- ${rule} CstLosslessRest !. { () }\nCstLosslessRest :: ()\nCstLosslessRest <- .* { () }\n`;
    writeFileSync(grammar,source);writeFileSync(input,text);
    const result=parseNative(['parse','--entry','CstLosslessProbe','--format','cst',grammar,input],
      {encoding:'utf8',env:{...process.env,XDG_CACHE_HOME:join(work,'cst-lossless-native-cache')}});
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(result.status,0,result.stdout+result.stderr);
    return [...result.stdout.matchAll(/^\s+(ExprIdent|Dot|Ws|Comment|ProofComment)@\d+\.\.\d+ (.+)$/gm)].map(match=>[match[1],JSON.parse(match[2])]);
  };
  [...varCases.map(({text})=>['VarExpr',text]),...trivia.map(front=>['ES',front+']'])].forEach(([rule,text],index)=>assert.deepEqual(rows[index],native(rule,text)));
  return {modules:modules.length,semanticMutants:1,runtimeWitnesses:1,projectionControls:varCases.length+varRejected.length,fixtures:rows.length,nativeFixtures:rows.length};
}
