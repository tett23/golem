import assert from 'node:assert/strict';
import {mkdtempSync,readFileSync,rmSync,writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {compileArgumentProbe,run} from './ast-probe.mjs';
import {saveProjectFailure} from '../save-project-failure.mjs';
import {identNames} from '../grammar/ident-capture-cases.mjs';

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
        const expected={cst:[name],ast:[name]};writeFileSync(file,source);
        assert.deepEqual(JSON.parse(run(probe,[file])),expected);
        run(process.env.GOLEM??'golem',['fmt',file],{cwd:work});
        assert.deepEqual(JSON.parse(run(probe,[file])),expected);
        const once=readFileSync(file);run(process.env.GOLEM??'golem',['fmt',file],{cwd:work});
        assert.deepEqual(readFileSync(file),once);
      }catch(error){
        saveProjectFailure('arguments',work,source,error,'ident-'+name,'ident-values.native-test.mjs');throw error;
      }finally{rmSync(work,{recursive:true,force:true});}
    });
  }finally{rmSync(compiled,{recursive:true,force:true});}
});
