import assert from 'node:assert/strict';
import {copyFileSync,mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {argumentLosslessCases,argumentLosslessProgram} from './argument-lossless-cases.mjs';
import { parseNative } from './native.mjs';

export function verifyArgumentLossless({here,work,lean,growthEnv,original}){
  const compile=(name,{directory=work,output=false,reject=false,pattern=/type mismatch|unsolved goals|tactic .* failed/}={})=>{
    const result=spawnSync(lean,output?['-o',join(directory,name+'.olean'),join(directory,name+'.lean')]:[join(directory,name+'.lean')],
      {...growthEnv,cwd:directory,env:{...growthEnv.env,LEAN_PATH:directory+':'+work}});
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
    const text=result.stdout+result.stderr;
    if(reject){assert.notEqual(result.status,0,name);assert.match(text,pattern);assert.doesNotMatch(text,/unknown package|unknown module|unknown identifier|unknown constant|unexpected token|failed to synthesize|maximum number of heartbeats/);}
    else{assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
    return result.stdout;
  };
  const modules=['TraceReaderLossless','ArgumentLossless','ArgumentLosslessBoundary'];
  for(const name of modules){copyFileSync(join(here,name+'.lean'),join(work,name+'.lean'));compile(name,{output:true});}
  const keyword=readFileSync(join(here,'KeywordTraceModel.lean'),'utf8');
  const argument=readFileSync(join(here,'ArgumentTraceModel.lean'),'utf8');
  const runtime=`import ArgumentTraceModel
import CstRender
attribute [local instance] PegModel.undeclaredEnv
#eval show IO Unit from do
  match ArgumentTrace.read Generated.pegGrammar 0 100 "cinder]".toList with
  | .ok (some (rest,fields)) => unless CstRender.render fields ++ rest == "cinder]".toList do throw (IO.userError "different argument reconstruction")
  | _ => throw (IO.userError "missing argument reconstruction")
`;
  writeFileSync(join(work,'ArgumentLosslessRuntime.lean'),runtime);compile('ArgumentLosslessRuntime');
  const reversed=keyword.replace('wrap grammar name input rest []','[Element.token name (consumed input rest).reverse]');assert.notEqual(reversed,keyword);
  const dropped=argument.replace('else KeywordTrace.bodyEnv grammar env "Argument" args','else (KeywordTrace.bodyEnv grammar env "Argument" args')
    .replace('else KeywordTrace.leaf grammar scope (fuel-2) name childArgs source) input','else KeywordTrace.leaf grammar scope (fuel-2) name childArgs source) input).map (Option.map fun (rest,_) => (rest,[]))');assert.notEqual(dropped,argument);
  for(const [name,keywordModel,argumentModel] of [['ReverseLeaf',reversed,argument],['DropArgumentFields',keyword,dropped]]){
    const directory=join(work,'argument-lossless-'+name);mkdirSync(directory);
    writeFileSync(join(directory,'KeywordTraceModel.lean'),keywordModel);compile('KeywordTraceModel',{directory,output:true});
    writeFileSync(join(directory,'ArgumentTraceModel.lean'),argumentModel);compile('ArgumentTraceModel',{directory,output:true});
    copyFileSync(join(here,'TraceReaderLossless.lean'),join(directory,'TraceReaderLossless.lean'));compile('TraceReaderLossless',{directory,output:true});
    copyFileSync(join(here,'ArgumentLossless.lean'),join(directory,'ArgumentLossless.lean'));compile('ArgumentLossless',{directory,reject:true});
    writeFileSync(join(directory,'ArgumentLosslessRuntime.lean'),runtime);compile('ArgumentLosslessRuntime',{directory,reject:true,pattern:/different argument reconstruction/});
  }
  writeFileSync(join(work,'ArgumentLosslessFixtures.lean'),argumentLosslessProgram());
  const rows=compile('ArgumentLosslessFixtures').trim().split('\n').map(JSON.parse);assert.equal(rows.length,argumentLosslessCases.length*2);
  const grammar=join(work,'ArgumentLosslessNative.hpeg'),input=join(work,'ArgumentLosslessNative.gm');
  writeFileSync(grammar,original.replace('%syntax\n','%syntax\n%entry ArgumentProbe\n%entry ArgValueProbe\n%token LosslessSuffix\n')+
    '\nArgumentProbe :: ()\nArgumentProbe <- Argument(False, 0) LosslessSuffix !. { () }\nArgValueProbe :: ()\nArgValueProbe <- ArgValue(False, 0) LosslessSuffix !. { () }\nLosslessSuffix :: ()\nLosslessSuffix <- .* { () }\n');
  let successes=0,scopeControls=0;
  for(const row of rows){
    writeFileSync(input,row.text);
    const result=parseNative(['parse','--entry',row.rule+'Probe','--format','cst',grammar,input],
      {encoding:'utf8',env:{...process.env,XDG_CACHE_HOME:join(work,'argument-lossless-native-cache')}});
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(result.status,0,result.stdout+result.stderr);
    const tokens=[...result.stdout.matchAll(/^\s+(\w+)@\d+\.\.\d+ (".*")$/gm)].map(match=>[match[1],JSON.parse(match[2])]);
    assert.equal(tokens.at(-1)?.[0],'LosslessSuffix');const rest=tokens.pop()[1];
    assert.equal(tokens.map(token=>token[1]).join('')+rest,row.text);
    if(row.error){assert.equal(row.error,'unmodeled non-token capture');assert.match(result.stdout,/ExprCtx@|InlineCommand@/);scopeControls++;}
    else{assert.deepEqual(tokens,row.tokens);assert.equal(rest,row.rest);assert.equal(row.rendered,row.text);successes++;}
  }
  assert.equal(successes,12);assert.equal(scopeControls,4);
  return {modules:modules.length,semanticMutants:2,runtimeWitnesses:2,fixtures:successes,nativeFixtures:successes,scopeControls};
}
