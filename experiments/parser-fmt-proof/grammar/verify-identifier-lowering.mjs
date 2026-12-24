import assert from 'node:assert/strict';
import {copyFileSync,mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';

export function verifyIdentifierLowering({here,work,lean,growthEnv}){
 const source=name=>readFileSync(join(here,name+'.lean'),'utf8');
 const put=(dir,name,text)=>writeFileSync(join(dir,name+'.lean'),text);
 const compile=(name,{dir=work,output=false,reject=false,pattern=/type mismatch|unsolved goals|tactic .* failed/}={})=>{
  const result=spawnSync(lean,output?['-o',name+'.olean',name+'.lean']:[name+'.lean'],
   {...growthEnv,cwd:dir,env:{...growthEnv.env,LEAN_PATH:dir+':'+work}});
  const text=(result.stdout??'')+(result.stderr??'');writeFileSync(join(dir,name+'.log'),text);
  assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
  assert.doesNotMatch(text,/unknown (?:package|module|identifier|constant)|invalid dotted identifier|unexpected token|failed to synthesize|maximum (?:number|recursion)|recursion depth|deep recursion|deterministic timeout/);
  if(reject){assert.notEqual(result.status,0,name);assert.match(text,pattern);}
  else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
 };
 const modules=['ExprIdentLoweringShape','ExprIdentLoweringShapeBoundary',
  'ExprIdentConvertedNames','ExprIdentConvertedNamesBoundary',
  'TriviaIdentifierExclusion','TriviaIdentifierExclusionBoundary',
  'VarPathLoweringShape','VarPathLoweringShapeBoundary',
  'VarPathRecognitionLowering','VarPathRecognitionLoweringBoundary',
  'VarPathNonemptyNames','VarPathNonemptyNamesBoundary'];
 for(const name of modules){copyFileSync(join(here,name+'.lean'),join(work,name+'.lean'));compile(name,{output:true});}
 const once=(text,needle,replacement)=>{assert.equal(text.split(needle).length,2,needle);return text.replace(needle,replacement);};
 const originalIdent=source('ExprIdentTrace');
 const duplicate=once(originalIdent,'CstWrapper.project Generated.pegGrammar "ExprIdent" fuel input []',
  '(CstWrapper.project Generated.pegGrammar "ExprIdent" fuel input []).map (fun result => result.map fun (rest,fields) => (rest,fields ++ fields))');
 const singletonRuntime='import ExprIdentTrace\nattribute [local instance] PegModel.undeclaredEnv\n#eval show IO Unit from do\n  let .ok (some (_,fields)) := ExprIdentTrace.capture 30 "cinder]".toList\n    | throw (IO.userError "unexpected capture failure")\n  unless fields.length == 1 do throw (IO.userError "overcapture: expected singleton")\n';
 const convertedRuntime='import ExprIdentConvertedNames\nattribute [local instance] PegModel.undeclaredEnv\n#eval show IO Unit from do\n  let .ok (some (_,fields)) := ExprIdentTrace.capture 30 "cinder]".toList\n    | throw (IO.userError "capture unexpectedly failed")\n  unless ExprIdentConvertedNames.names fields == ["cinder".toList] do\n    throw (IO.userError "converted identifier payload differs")\n';
 const triviaRuntime='import ExpressionTriviaTraceModel\nattribute [local instance] PegModel.undeclaredEnv\n#eval show IO Unit from do\n  let .ok (some (_,fields)) := ExpressionTriviaTrace.capture 30 [\']\']\n    | throw (IO.userError "capture unexpectedly failed")\n  unless fields.all (fun field => match field with\n    | .token name _ => name == "Ws" || name == "Comment" || name == "ProofComment"\n    | _ => false) do throw (IO.userError "unexpected identifier or nested node in trivia")\n';
 const pathRuntime='import VarPathTraceModel\nattribute [local instance] PegModel.undeclaredEnv\n#eval show IO Unit from do\n  let .ok (some (_,names)) := VarPathTrace.read 100 "cinder.value7]".toList\n    | throw (IO.userError "capture failed")\n  unless names == ["cinder".toList,"value7".toList] do throw (IO.userError "name order reversed")\n';
 for(const [i,text]of [singletonRuntime,convertedRuntime,triviaRuntime,pathRuntime].entries()){
  put(work,'IdentifierBaseline'+i,text);compile('IdentifierBaseline'+i);
 }
 const directory=name=>{const dir=join(work,'identifier-lowering-'+name);mkdirSync(dir);return dir;};
 const preserve=(dir,name,text=source(name))=>{
  put(dir,name,text);assert.equal(readFileSync(join(dir,name+'.lean'),'utf8'),text);
 };
 {
  const dir=directory('duplicate');put(dir,'ExprIdentTrace',duplicate);compile('ExprIdentTrace',{dir,output:true});
  preserve(dir,'ExprIdentLoweringShape');compile('ExprIdentLoweringShape',{dir,reject:true});
  put(dir,'Runtime',singletonRuntime);compile('Runtime',{dir,reject:true,pattern:/overcapture: expected singleton/});
  put(dir,'Counterexample','import ExprIdentTrace\nattribute [local instance] PegModel.undeclaredEnv\nexample : ExprIdentTrace.capture 30 "cinder]".toList = .ok (some ([\']\'],[.token "ExprIdent" "cinder".toList,.token "ExprIdent" "cinder".toList])) := by rfl\nexample : ExprIdentTrace.read 30 "cinder]".toList = .ok (some ([\']\'],["cinder".toList,"cinder".toList])) := by rfl\n');compile('Counterexample',{dir});
 }
 {
  const original=source('ExprIdentConvertedNames'),marker='theorem I1_capture_names';
  assert.equal(original.split(marker).length,2);const index=original.indexOf(marker);
  const model=original.slice(0,index)+'end ExprIdentConvertedNames\n';
  const proof='import ExprIdentConvertedNames\nvariable [PegModel.ParseEnv]\nnamespace ExprIdentConvertedNames\nopen CstWrapper\nset_option autoImplicit false\n'+original.slice(index);
  for(const [name,text]of [['converted-baseline',model],['empty-payload',once(model,'then some chars else none','then some [] else none')]]){
   const dir=directory(name);put(dir,'ExprIdentConvertedNames',text);compile('ExprIdentConvertedNames',{dir,output:true});
   put(dir,'ExprIdentConvertedNamesProof',proof);assert.equal(readFileSync(join(dir,'ExprIdentConvertedNamesProof.lean'),'utf8').slice(proof.indexOf(marker)),original.slice(index));
   compile('ExprIdentConvertedNamesProof',{dir,reject:name!=='converted-baseline'});
   put(dir,'Runtime',convertedRuntime);compile('Runtime',{dir,reject:name!=='converted-baseline',pattern:/converted identifier payload differs/});
   if(name==='empty-payload'){
    put(dir,'Counterexample','import ExprIdentConvertedNames\nattribute [local instance] PegModel.undeclaredEnv\nexample : ExprIdentConvertedNames.names [.token "ExprIdent" "cinder".toList] = [[]] := by rfl\nexample : ExprIdentConvertedNames.names [.token "ExprIdent" "cinder".toList] ≠ ExprIdentTrace.lower [.token "ExprIdent" "cinder".toList] := by decide\n');compile('Counterexample',{dir});
   }
  }
 }
 for(const [name,extra,converted]of [
  ['ident','[.token "Ident" [\'x\']]','[[\'x\']]'],
  ['nested-ident','[.node "ES" [.token "Ident" [\'x\']]]','[]']]){
  const dir=directory(name);
  const changed=once(source('ExpressionTriviaTraceModel'),': Result := readExpr fuel (.ref "ES" []) input',
   ': Result :=\n  (readExpr fuel (.ref "ES" []) input).map (fun result => result.map fun (rest,fields) => (rest,fields ++ '+extra+'))');
  put(dir,'ExpressionTriviaTraceModel',changed);compile('ExpressionTriviaTraceModel',{dir,output:true});
  preserve(dir,'TriviaIdentifierExclusion');compile('TriviaIdentifierExclusion',{dir,reject:true});
  put(dir,'Runtime',triviaRuntime);compile('Runtime',{dir,reject:true,pattern:/unexpected identifier or nested node in trivia/});
  put(dir,'Counterexample','import ExpressionTriviaTraceModel\nimport ExprIdentConvertedNames\nattribute [local instance] PegModel.undeclaredEnv\nexample : ExpressionTriviaTrace.capture 30 [\']\'] = .ok (some ([\']\'],'+extra+')) := by rfl\nexample : ExprIdentTrace.lower '+extra+' = [] := by rfl\nexample : ExprIdentConvertedNames.names '+extra+' = '+converted+' := by rfl\nexample : ExprIdentConvertedNames.names [.token "Ident" [\'x\']] = [[\'x\']] := by rfl\n');compile('Counterexample',{dir});
 }
 {
  const dir=directory('reverse'),original=source('VarPathTraceModel');
  put(dir,'VarPathTraceModel',once(original,'| _ => []).join','| _ => []).join.reverse'));compile('VarPathTraceModel',{dir,output:true});
  const proof=source('VarPathLoweringShape'),marker='private theorem fields_names';
  assert.equal(proof.split(marker).length,2);
  put(dir,'VarPathCaptureShape',proof.slice(0,proof.indexOf(marker))+'\nend VarPathLoweringShape\n#check VarPathLoweringShape.I1_capture_shape\n');
  compile('VarPathCaptureShape',{dir,output:true});
  preserve(dir,'VarPathLoweringShape');compile('VarPathLoweringShape',{dir,reject:true});
  put(dir,'Runtime',pathRuntime);compile('Runtime',{dir,reject:true,pattern:/name order reversed/});
  put(dir,'Counterexample','import VarPathTraceModel\nattribute [local instance] PegModel.undeclaredEnv\nexample : VarPathTrace.capture 100 "cinder.value7]".toList = .ok (some ([\']\'],[.node "VarExpr" [.token "ExprIdent" "cinder".toList,.token "Dot" [\'.\'],.token "ExprIdent" "value7".toList]])) := by rfl\nexample : VarPathTrace.read 100 "cinder.value7]".toList = .ok (some ([\']\'],["value7".toList,"cinder".toList])) := by rfl\nexample : VarPathTrace.names [.node "VarExpr" [.token "ExprIdent" "cinder".toList,.token "Dot" [\'.\'],.token "ExprIdent" "value7".toList]] ≠ ["cinder".toList,"value7".toList] := by decide\n');compile('Counterexample',{dir});
 }
 {
  const dir=directory('drop-first');let model=source('VarPathTraceModel');
  model=once(model,'def capture :','def originalCapture :');
  const replacement='def capture (fuel : Nat) (input : List Char) : Result :=\n  (originalCapture fuel input).map (fun result => result.map fun (rest,fields) =>\n    (rest,fields.map fun field => match field with\n      | .node "VarExpr" (.token "ExprIdent" _ :: tail) => .node "VarExpr" tail\n      | other => other))\n\ndef names (';
  model=once(model,'def names (',replacement);
  put(dir,'VarPathTraceModel',model);compile('VarPathTraceModel',{dir,output:true});
  preserve(dir,'VarPathNonemptyNames');compile('VarPathNonemptyNames',{dir,reject:true});
  const runtime='import VarPathTraceModel\nattribute [local instance] PegModel.undeclaredEnv\n#eval show IO Unit from do\n  let .ok (some (_,fields)) := VarPathTrace.capture 100 "cinder]".toList\n    | throw (IO.userError "unexpected miss")\n  if (VarPathTrace.names fields).isEmpty then throw (IO.userError "empty names after successful capture")\n';
  put(work,'IdentifierNonemptyBaseline',runtime);compile('IdentifierNonemptyBaseline');
  put(dir,'Runtime',runtime);compile('Runtime',{dir,reject:true,pattern:/empty names after successful capture/});
  const counter='import VarPathTraceModel\nattribute [local instance] PegModel.undeclaredEnv\nexample : VarPathTrace.capture 100 "cinder]".toList = .ok (some ([\']\'],[.node "VarExpr" []])) := by rfl\nexample : VarPathTrace.read 100 "cinder]".toList = .ok (some ([\']\'],[])) := by rfl\nexample : VarPathTrace.read 100 "cinder.value7]".toList = .ok (some ([\']\'],["value7".toList])) := by rfl\n';
  put(dir,'Counterexample',counter);compile('Counterexample',{dir});
 }
 return {modules:modules.length,semanticMutants:6,runtimeWitnesses:6,closedWitnesses:18,
  baselineRuntimeControls:5,shapeOnlyControls:1,projectionScopeControls:3};
}
