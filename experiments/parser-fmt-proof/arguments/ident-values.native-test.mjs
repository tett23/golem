import assert from 'node:assert/strict';
import {mkdtempSync,readFileSync,rmSync,writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {spawnSync} from 'node:child_process';
import {compileArgumentProbe,run} from './ast-probe.mjs';
import {saveProjectFailure} from '../save-project-failure.mjs';
import {identNames} from '../grammar/ident-capture-cases.mjs';
import {varCases} from '../grammar/var-path-cases.mjs';

const here=fileURLToPath(new URL('.',import.meta.url));
test('root ADR 0351: identifier tokens match native variable ASTs and ordinary fmt',async t=>{
  const compiled=mkdtempSync(join(tmpdir(),'golem-ident-native-'));
  try{
    const probe=compileArgumentProbe(compiled,join(here,'NativeExprIdent.hs'));
    // These ten variable examples are distinct from the wider ExprIdent domain:
    // reserved keyword spellings are recognized by ExprIdent but not by VarExpr.
    for(const name of identNames.slice(0,10))await t.test('root ADR 0351: native identifier '+name,()=>{
      const work=mkdtempSync(join(tmpdir(),'golem-ident-value-'));
      const source='[= '+name+']\n',file=join(work,'a.gm');
      try{
        const expected={cst:[name],ast:[name],rendered:name};writeFileSync(file,source);
        assert.deepEqual(JSON.parse(run(probe,[file])),expected);
        run(process.env.GOLEM??'golem',['fmt',file],{cwd:work});
        assert.deepEqual(JSON.parse(run(probe,[file])),expected);
        const once=readFileSync(file);run(process.env.GOLEM??'golem',['fmt',file],{cwd:work});
        assert.deepEqual(readFileSync(file),once);
      }catch(error){
        saveProjectFailure('arguments',work,source,error,'ident-'+name,'ident-values.native-test.mjs');throw error;
      }finally{rmSync(work,{recursive:true,force:true});}
    });
    // The first ten VarExpr cases below are complete names/paths, not a claim
    // that the wider prefix recognizer accepts whole expressions identically.
    const paths=varCases.filter(item=>item.suffix==='').concat(varCases.slice(24,26).map(item=>({...item,text:item.text.replace('%%=right%% ','')})));
    for(const [index,{text,names,suffix}] of paths.entries())await t.test('root ADR 0351: native variable path '+index,()=>{
      const work=mkdtempSync(join(tmpdir(),'golem-var-path-value-'));
      const source='[= '+text.slice(0,text.length-suffix.length)+']\n',file=join(work,'a.gm');
      try{
        const expected={cst:names,ast:names,rendered:text.slice(0,text.length-suffix.length)};writeFileSync(file,source);
        assert.deepEqual(JSON.parse(run(probe,[file])),expected);
        run(process.env.GOLEM??'golem',['fmt',file],{cwd:work});
        assert.deepEqual(JSON.parse(run(probe,[file])),expected);
        const once=readFileSync(file);run(process.env.GOLEM??'golem',['fmt',file],{cwd:work});
        assert.deepEqual(readFileSync(file),once);
      }catch(error){
        saveProjectFailure('arguments',work,source,error,'var-path-'+index,'ident-values.native-test.mjs');throw error;
      }finally{rmSync(work,{recursive:true,force:true});}
    });
    await t.test('root ADR 0351: proof comment remains outside diagnostic-free VarExpr lowering',()=>{
      const work=mkdtempSync(join(tmpdir(),'golem-var-path-proof-comment-'));
      const source='[= cinder %%left%% . %%=right%% value7]\n';
      try{
        const file=join(work,'a.gm');writeFileSync(file,source);
        for(const [command,args] of [[probe,[file]],[process.env.GOLEM??'golem',['fmt',file]]]){
          const result=spawnSync(command,args,{encoding:'utf8',cwd:work});
          assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.notEqual(result.status,0);
          assert.match(result.stdout+result.stderr,/G01101/);
        }
      }catch(error){
        saveProjectFailure('arguments',work,source,error,'var-path-proof-comment','ident-values.native-test.mjs');throw error;
      }finally{rmSync(work,{recursive:true,force:true});}
    });
  }finally{rmSync(compiled,{recursive:true,force:true});}
});
