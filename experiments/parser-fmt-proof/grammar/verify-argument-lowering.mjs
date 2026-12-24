import assert from 'node:assert/strict';
import {copyFileSync,mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';

export function verifyArgumentLowering({here,work,lean,growthEnv}){
 const compile=(name,{directory=work,output=false,reject=false,pattern=/type mismatch|unsolved goals|tactic .* failed/}={})=>{
  const result=spawnSync(lean,output?['-o',join(directory,name+'.olean'),join(directory,name+'.lean')]:[join(directory,name+'.lean')],
   {...growthEnv,cwd:directory,env:{...growthEnv.env,LEAN_PATH:directory+':'+work}});
  assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
  const text=result.stdout+result.stderr;
  if(reject){assert.notEqual(result.status,0,name);assert.match(text,pattern);assert.doesNotMatch(text,/unknown package|unknown module|unknown identifier|unknown constant|unexpected token|failed to synthesize|maximum number of heartbeats/);}
  else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
  return result.stdout;
 };
 const modules=['ArgumentLoweringShape','ArgumentLoweringCorrespondence','ArgumentLoweringShapeBoundary'];
 for(const name of modules){copyFileSync(join(here,name+'.lean'),join(work,name+'.lean'));compile(name,{output:true});}
 const original=readFileSync(join(here,'ArgumentTrace.lean'),'utf8');
 const end=original.indexOf('\ntheorem I1_quoted_capture');assert.ok(end>=0);
 const pure=original.slice(0,end)+'\nend ArgumentTrace\n';
 const model=readFileSync(join(here,'ArgumentTraceModel.lean'),'utf8');
 const shape=readFileSync(join(here,'ArgumentLoweringShape.lean'),'utf8');
 const dropped=model.replace('else KeywordTrace.bodyEnv grammar env "Argument" args','else (KeywordTrace.bodyEnv grammar env "Argument" args').replace('source) input','source) input).map (fun answer => answer.map fun (rest,_) => (rest,[]))');assert.notEqual(dropped,model);
 const lowerDrop=pure.replace('(rest,arguments children)','(rest,[])');assert.notEqual(lowerDrop,pure);
 const valueEmpty=pure.replace('(rest,arguments children)','(rest,[Argument.positional (.word [])])');assert.notEqual(valueEmpty,pure);
 const runtime=`import ArgumentTrace
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  let result := ArgumentTrace.read Generated.pegGrammar 0 512 "cinder]".toList
  let .ok (some (_, [.node "Argument" [.token "Word" chars]])) := result
    | throw (IO.userError "missing positional capture shape")
  unless chars == "cinder".toList do throw (IO.userError "wrong positional captured characters")
  let .ok (some (_, [.positional (.word value)])) := ArgumentTrace.lower result
    | throw (IO.userError "missing positional AST singleton")
  unless value == chars do throw (IO.userError "different positional AST value")
`;
 writeFileSync(join(work,'ArgumentLoweringRuntime.lean'),runtime);compile('ArgumentLoweringRuntime');
 for(const [name,modelSource,traceSource] of [['DropFields',dropped,pure],['DropLower',model,lowerDrop],['EmptyValue',model,valueEmpty]]){
  const directory=join(work,'argument-lowering-'+name);mkdirSync(directory);
  writeFileSync(join(directory,'ArgumentTraceModel.lean'),modelSource);compile('ArgumentTraceModel',{directory,output:true});
  writeFileSync(join(directory,'ArgumentTrace.lean'),traceSource);compile('ArgumentTrace',{directory,output:true});
  if(name==='EmptyValue'){
   const begin=shape.indexOf('  rcases I1_capture_shape',shape.indexOf('theorem I1_lower_singleton'));
   const finish=shape.indexOf('#print axioms',begin);assert.ok(begin>=0&&finish>begin);
   // Preserve the weaker theorem's statement; a singleton alone does not fix its value.
   writeFileSync(join(directory,'ArgumentLoweringShape.lean'),shape.slice(0,begin)+'  refine ⟨.word [],?_⟩\n  rw [hit]\n  rfl\n'+shape.slice(finish));
   compile('ArgumentLoweringShape',{directory,output:true});
   copyFileSync(join(here,'ArgumentLoweringCorrespondence.lean'),join(directory,'ArgumentLoweringCorrespondence.lean'));
   compile('ArgumentLoweringCorrespondence',{directory,reject:true});
  }else{
   writeFileSync(join(directory,'ArgumentLoweringShape.lean'),shape);compile('ArgumentLoweringShape',{directory,reject:true});
  }
  writeFileSync(join(directory,'ArgumentLoweringRuntime.lean'),runtime);
  compile('ArgumentLoweringRuntime',{directory,reject:true,pattern:/missing positional capture shape|missing positional AST singleton|different positional AST value/});
 }
 return {modules:modules.length,semanticMutants:3,runtimeWitnesses:3,singletonScopeControls:1};
}
