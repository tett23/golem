import assert from 'node:assert/strict';
import {copyFileSync,mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {identCases,identRejected,identModelProgram,expectedIdent} from './ident-capture-cases.mjs';
import { parseNative } from './native.mjs';

export function verifyIdentCapture({here,work,lean,growthEnv,original,generator}){
  const compile=(name,output=false,reject=false,pattern=/type mismatch|unsolved goals|tactic 'rewrite' failed|tactic 'rfl' failed/,directory=work)=>{
    const result=spawnSync(lean,output?['-o',join(directory,name+'.olean'),join(directory,name+'.lean')]:[join(directory,name+'.lean')],
      {...growthEnv,cwd:directory,env:{...growthEnv.env,LEAN_PATH:directory+(directory===work&&growthEnv.env.LEAN_PATH?':'+growthEnv.env.LEAN_PATH:'')}});
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
    const text=result.stdout+result.stderr;
    if(reject){
      assert.notEqual(result.status,0,name);assert.match(text,pattern);
      assert.doesNotMatch(text,/maximum number of heartbeats|unknown package|unknown module|unknown identifier|unknown constant|invalid field|unexpected token|unterminated|failed to synthesize/);
    }else{
      assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);
    }
    return result.stdout;
  };
  // The existing total recognizer was checked earlier without writing its .olean.
  copyFileSync(join(here,'ExpressionIdentTotal.lean'),join(work,'ExpressionIdentTotal.lean'));
  compile('ExpressionIdentTotal',true);
  for(const name of ['ExprIdentTrace','ExprIdentCapture','ExprIdentCaptureBoundary']){
    copyFileSync(join(here,name+'.lean'),join(work,name+'.lean'));
    compile(name,name!=='ExprIdentCaptureBoundary');
  }
  writeFileSync(join(work,'IdentCaptureFixtures.lean'),identModelProgram());
  const rows=compile('IdentCaptureFixtures').trim().split('\n').map(JSON.parse);
  assert.equal(rows.length,36);assert.equal(identCases.length,36);
  rows.forEach((row,index)=>assert.deepEqual(row,expectedIdent(identCases[index])));
  const source=readFileSync(join(here,'ExprIdentTrace.lean'),'utf8');
  for(const [name,before,after] of [
    ['WrongRule','"ExprIdent" fuel input','"Word" fuel input'],
    ['DropSpelling','=> some chars','=> some []'],
    ['ReverseSpelling','=> some chars','=> some (chars.reverse)'],
  ]){
    const changed=source.replace(before,after);assert.notEqual(changed,source,name);
    try{
      writeFileSync(join(work,'ExprIdentTrace.lean'),changed);compile('ExprIdentTrace',true);
      compile('ExprIdentCapture',false,true);
      compile('IdentCaptureFixtures',false,true,/different identifier lowering|missing identifier lowering|missing raw identifier capture/);
    }finally{
      writeFileSync(join(work,'ExprIdentTrace.lean'),source);compile('ExprIdentTrace',true);compile('ExprIdentCapture',true);
    }
  }
  const grammar=join(work,'IdentCaptureNative.hpeg'),input=join(work,'IdentCaptureNative.gm');
  const entry=text=>text.replace('%syntax\n','%syntax\n%entry IdentCaptureProbe\n%token IdentCaptureSuffix\n')+
    '\nIdentCaptureProbe :: ()\nIdentCaptureProbe <- ExprIdent IdentCaptureSuffix !. { () }\nIdentCaptureSuffix :: ()\nIdentCaptureSuffix <- .* { () }\n';
  const native=text=>{
    writeFileSync(input,text);const result=parseNative(['parse','--entry','IdentCaptureProbe','--format','cst',grammar,input],
      {encoding:'utf8',env:{...process.env,XDG_CACHE_HOME:join(work,'ident-capture-native-cache')}});
    assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');return result;
  };
  writeFileSync(grammar,entry(original));
  for(const {name,suffix} of identCases){
    const result=native(name+suffix);assert.equal(result.status,0,result.stdout+result.stderr);
    const match=result.stdout.match(/^\s+ExprIdent@\d+\.\.\d+ (.+)$/m);assert.ok(match,result.stdout);
    assert.equal(JSON.parse(match[1]),name);
  }
  for(const text of identRejected){
    const result=native(text);assert.equal(result.status,1,result.stdout+result.stderr);
    assert.match(result.stderr,/^1:1: (?:parse error|expected )/m);
  }
  // This is a token-boundary counterexample, not a VarExpr theorem.
  const continuous=native('cinder7z');assert.equal(continuous.status,0,continuous.stdout+continuous.stderr);
  assert.match(continuous.stdout,/ExprIdent@\d+\.\.\d+ "cinder7z"/);
  const changed=original.replace('%token ExprIdent\n','');assert.notEqual(changed,original);
  writeFileSync(grammar,entry(changed));
  const altered=native('cinder]');assert.equal(altered.status,0,altered.stdout+altered.stderr);
  assert.doesNotMatch(altered.stdout,/^\s+ExprIdent@\d+\.\.\d+ "/m);
  for(const [name,text] of [['canonical',original],['mutant',changed]]){
    const directory=join(work,'ident-capture-source-'+name);mkdirSync(directory,{recursive:true});
    copyFileSync(join(here,'PegModel.lean'),join(directory,'PegModel.lean'));
    const sourceFile=join(directory,'Golem.hpeg');writeFileSync(sourceFile,text);
    const emitted=spawnSync(process.execPath,[generator,'--fragment',sourceFile,join(directory,'Generated.lean')],{encoding:'utf8'});
    assert.equal(emitted.error,undefined);assert.equal(emitted.signal,null);assert.equal(emitted.status,0,emitted.stdout+emitted.stderr);
    assert.doesNotMatch(emitted.stderr,/^unsupported /m);
    compile('PegModel',true,false,undefined,directory);compile('Generated',true,false,undefined,directory);
    writeFileSync(join(directory,'IdentCaptureMetadata.lean'),'import Generated\nattribute [local instance] PegModel.undeclaredEnv\nexample : Generated.pegGrammar.tokens.contains "ExprIdent" = true := by decide\n');
    compile('IdentCaptureMetadata',false,name==='mutant',/tactic 'decide' proved that the proposition/,directory);
  }
  return {modules:3,fixtures:rows.length,nativeFixtures:identCases.length,semanticMutants:3,sourceMutants:1,
    runtimeWitnesses:3,scopeControls:identRejected.length+1,nativeMutationControls:1};
}
