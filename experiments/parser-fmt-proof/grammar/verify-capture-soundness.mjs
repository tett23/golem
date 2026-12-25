import assert from 'node:assert/strict';
import {copyFileSync,mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';

// Closed witnesses distinguish overacceptance from character/AST reconstruction.
const witnesses = {
  "overaccept": "import ArgumentTrace\nimport CstRenderModel\nattribute [local instance] PegModel.undeclaredEnv\ndef fields : List CstWrapper.Element := [.node \"Argument\" [.token \"Word\" []]]\ntheorem fake_success : ArgumentTrace.read Generated.pegGrammar 0 100 [']'] =\n    .ok (some ([']'],fields)) := by rfl\ntheorem actual_miss : PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref \"Argument\" [\"False\",\"0\"]) [']'] =\n    .ok none := by rfl\nexample : PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref \"Argument\" [\"False\",\"0\"]) [']'] ≠\n    .ok (some [']']) := by rw [actual_miss]; intro h; cases h\nexample : CstRender.render fields ++ [']'] = [']'] := by rfl\nexample : fields = [.node \"Argument\" [.token \"Word\" []]] ∧\n    ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar 0 100 [']']) =\n      .ok (some ([']'],[ArgumentTrace.Argument.positional (.word [])])) := by constructor <;> rfl\n#eval ArgumentTrace.read Generated.pegGrammar 0 100 [']']\n#eval PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref \"Argument\" [\"False\",\"0\"]) [']']\n#eval ArgumentTrace.lower (ArgumentTrace.read Generated.pegGrammar 0 100 [']'])\n",
  "restore-rest": "import ArgumentTrace\nattribute [local instance] PegModel.undeclaredEnv\ntheorem changed : ArgumentTrace.read Generated.pegGrammar 0 100 \"cinder]\".toList =\n    .ok (some (\"cinder]\".toList,[.node \"Argument\" [.token \"Word\" \"cinder\".toList]])) := by rfl\ntheorem actual : PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref \"Argument\" [\"False\",\"0\"]) \"cinder]\".toList =\n    .ok (some [']']) := by rfl\nexample : PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref \"Argument\" [\"False\",\"0\"]) \"cinder]\".toList ≠\n    .ok (some \"cinder]\".toList) := by\n  rw [actual]\n  intro equal\n  have rest := Option.some.inj (Except.ok.inj equal)\n  have first := congrArg List.head? rest\n  change some ']' = some 'c' at first\n  exact (by decide : (some ']' : Option Char) ≠ some 'c') first\n#eval ArgumentTrace.read Generated.pegGrammar 0 100 \"cinder]\".toList\n#eval PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref \"Argument\" [\"False\",\"0\"]) \"cinder]\".toList\n",
  "keyword-overaccept": "import CaptureSoundness\nimport KwArgTraceModel\nimport PosArgTrace\nattribute [local instance] PegModel.undeclaredEnv\ntheorem original_result : KeywordTrace.originalEntry Generated.pegGrammar 0 20 [']'] = .ok none := by rfl\ntheorem fake_success : KeywordTrace.keyword Generated.pegGrammar 0 20 [']'] = .ok (some ([']'],[.node \"KeywordArgument\" [.token \"Word\" [],.token \"Eq\" [],.token \"Word\" []]])) := by rfl\ntheorem actual_miss : PegModel.recognizeEnv Generated.pegGrammar [] 20 (.ref \"KeywordArgument\" [\"0\"]) [']'] = .ok none := by rfl\nexample : PegModel.recognizeEnv Generated.pegGrammar [] 20 (.ref \"KeywordArgument\" [\"0\"]) [']'] ≠ .ok (some [']']) := by\n  rw [actual_miss]; intro h; cases h\n#eval KeywordTrace.originalEntry Generated.pegGrammar 0 20 [']']\n#eval KeywordTrace.keyword Generated.pegGrammar 0 20 [']']\n#eval PegModel.recognizeEnv Generated.pegGrammar [] 20 (.ref \"KeywordArgument\" [\"0\"]) [']']\n",
  "kwarg-overaccept": "import CaptureSoundness\nimport KwArgTraceModel\nimport PosArgTrace\nattribute [local instance] PegModel.undeclaredEnv\ntheorem original_result : KwArgTrace.originalEntry Generated.pegGrammar 0 20 [']'] = .error \"unmodeled non-reference expression\" := by rfl\ntheorem fake_success : KwArgTrace.read Generated.pegGrammar 0 20 [']'] = .ok (some ([']'],[.node \"KeywordArgument\" [.token \"Word\" [],.token \"Eq\" [],.token \"Word\" []]])) := by rfl\ntheorem actual_miss : PegModel.recognizeEnv Generated.pegGrammar [] 20 (.ref \"KwArg\" [\"0\"]) [']'] = .ok none := by rfl\nexample : PegModel.recognizeEnv Generated.pegGrammar [] 20 (.ref \"KwArg\" [\"0\"]) [']'] ≠ .ok (some [']']) := by\n  rw [actual_miss]; intro h; cases h\n#eval KwArgTrace.originalEntry Generated.pegGrammar 0 20 [']']\n#eval KwArgTrace.read Generated.pegGrammar 0 20 [']']\n#eval PegModel.recognizeEnv Generated.pegGrammar [] 20 (.ref \"KwArg\" [\"0\"]) [']']\n",
  "posarg-overaccept": "import CaptureSoundness\nimport KwArgTraceModel\nimport PosArgTrace\nattribute [local instance] PegModel.undeclaredEnv\ntheorem original_result : PosArgTrace.originalEntry Generated.pegGrammar 0 20 [']'] = .ok none := by rfl\ntheorem fake_success : PosArgTrace.read Generated.pegGrammar 0 20 [']'] = .ok (some ([']'],[.node \"Argument\" [.token \"Word\" []]])) := by rfl\ntheorem actual_miss : PegModel.recognizeEnv Generated.pegGrammar [] 20 (.ref \"PosArg\" [\"False\",\"0\"]) [']'] = .ok none := by rfl\nexample : PegModel.recognizeEnv Generated.pegGrammar [] 20 (.ref \"PosArg\" [\"False\",\"0\"]) [']'] ≠ .ok (some [']']) := by\n  rw [actual_miss]; intro h; cases h\n#eval PosArgTrace.originalEntry Generated.pegGrammar 0 20 [']']\n#eval PosArgTrace.read Generated.pegGrammar 0 20 [']']\n#eval PegModel.recognizeEnv Generated.pegGrammar [] 20 (.ref \"PosArg\" [\"False\",\"0\"]) [']']\n"
};

export function verifyCaptureSoundness({here,work,lean,growthEnv}) {
 const read = name => readFileSync(join(here,name+'.lean'),'utf8');
 const compile=(name,{directory=work,reject=false,runtime=false,output=false}={})=>{
  const result=spawnSync(lean,output?['-o',name+'.olean',name+'.lean']:[name+'.lean'],
   {...growthEnv,cwd:directory,env:{...growthEnv.env,LEAN_PATH:directory+':'+work}});
  const text=(result.stdout??'')+(result.stderr??'');
  writeFileSync(join(directory,name+'.log'),text);
  assert.equal(result.error,undefined);assert.equal(result.signal,null);assert.equal(typeof result.status,'number');
  assert.doesNotMatch(text,/unknown package|unknown module|unknown identifier|unknown constant|invalid dotted identifier|unexpected token|failed to synthesize|maximum (?:number|recursion)|deep recursion|recursion depth|deterministic timeout/);
  if(reject){assert.notEqual(result.status,0,name);assert.match(text,runtime?/capture rest disagrees with actual recognition/:/type mismatch|unsolved goals|tactic .* failed/);}
  else {assert.equal(result.status,0,text);assert.doesNotMatch(text,/sorryAx|declaration uses 'sorry'/);}
 };
 const put=(directory,name,source)=>writeFileSync(join(directory,name+'.lean'),source);
 const modules=['CaptureSoundness','CaptureSoundnessBoundary','CaptureSoundnessExtended','CaptureSoundnessExtendedBoundary'];
 for(const name of [...modules,'CstRenderModel']){copyFileSync(join(here,name+'.lean'),join(work,name+'.lean'));compile(name,{output:true});}
 const originalKeyword=read('KeywordTrace');
 const declarations=[...originalKeyword.matchAll(/^(?:private )?(?:def|abbrev|inductive|theorem|#print|end)\b/gm)];
 const definitions=declarations.map((match,index)=>originalKeyword.slice(match.index,declarations[index+1]?.index??originalKeyword.length)).filter(source=>source.startsWith('def '));
 assert.equal(definitions.length,5);
 const keywordPure='import KeywordTraceModel\nvariable [PegModel.ParseEnv]\nnamespace KeywordTrace\nopen PegModel CstWrapper\n'+definitions.join('')+'end KeywordTrace\n';
 const argument=read('ArgumentTrace');
 const marker='theorem I1_quoted_capture';assert.equal(argument.split(marker).length,2);
 const argumentPure=argument.slice(0,argument.indexOf(marker))+'end ArgumentTrace\n';
 assert.equal(argumentPure.slice(0,-'end ArgumentTrace\n'.length),argument.slice(0,argument.indexOf(marker)));
 for(const definition of definitions)assert.ok(keywordPure.includes(definition));
 const sources={KeywordTraceModel:read('KeywordTraceModel'),KeywordTrace:keywordPure,
  ArgumentTraceModel:read('ArgumentTraceModel'),ArgumentTrace:argumentPure,
  KwArgTraceModel:read('KwArgTraceModel'),PosArgTrace:read('PosArgTrace'),UnboundSequenceTotal:read('UnboundSequenceTotal')};
 const once=(source,from,to)=>{assert.equal(source.split(from).length,2,from);return source.replace(from,to);};
 const mutate=(source,namespace,entry,body)=>{
  source=once(source,'def '+entry+' (','def originalEntry (');
  source=once(source,'end '+namespace,'');
  return source+'\ndef '+entry+' (grammar : Grammar) (ind fuel : Nat) (input : List Char) : KeywordTrace.Result :=\n'+body+'\nend '+namespace+'\n';
 };
 const fakeArgument='[.node "Argument" [.token "Word" []]]';
 const fakeKeyword='[.node "KeywordArgument" [.token "Word" [],.token "Eq" [],.token "Word" []]]';
 const overaccept=(fake,error=false)=>'  match originalEntry grammar ind fuel input with\n  | .ok none => .ok (some (input,'+fake+'))\n'+(error?'  | .error "unmodeled non-reference expression" => .ok (some (input,'+fake+'))\n':'')+'  | result => result';
 const variants=[
  ['baseline'],
  ['overaccept','ArgumentTraceModel','ArgumentTrace','read',overaccept(fakeArgument)],
  ['restore-rest','ArgumentTraceModel','ArgumentTrace','read','  (originalEntry grammar ind fuel input).map (fun result => result.map fun (_,fields) => (input,fields))'],
  ['keyword-overaccept','KeywordTraceModel','KeywordTrace','keyword',overaccept(fakeKeyword)],
  ['kwarg-overaccept','KwArgTraceModel','KwArgTrace','read',overaccept(fakeKeyword,true)],
  ['posarg-overaccept','PosArgTrace','PosArgTrace','read',overaccept(fakeArgument)]];
 const runtime=(entry,ref,args,input)=>'import KeywordTrace\nimport ArgumentTrace\nimport KwArgTraceModel\nimport PosArgTrace\nattribute [local instance] PegModel.undeclaredEnv\n#eval show IO Unit from do\n  let input := '+JSON.stringify(input)+'.toList\n  let result := '+entry+' Generated.pegGrammar 0 100 input\n  match result with\n  | .ok (some (rest,_)) =>\n    let same := match PegModel.recognizeEnv Generated.pegGrammar [] 100 (.ref "'+ref+'" '+args+') input with\n      | .ok (some actual) => actual == rest\n      | _ => false\n    unless same do\n      throw (IO.userError "capture rest disagrees with actual recognition")\n  | _ => pure ()\n';
 const cases=[['ArgumentTrace.read','Argument','["False","0"]',']'],['ArgumentTrace.read','Argument','["False","0"]','cinder]'],['KeywordTrace.keyword','KeywordArgument','["0"]',']'],['KwArgTrace.read','KwArg','["0"]',']'],['PosArgTrace.read','PosArg','["False","0"]',']']];
 for(const [index,variant] of variants.entries()){
  const [name,model,namespace,entry,body]=variant;
  const directory=join(work,'capture-soundness-'+name);mkdirSync(directory);
  for(const [module,source]of Object.entries(sources)){
   put(directory,module,module===model?mutate(source,namespace,entry,body):source);
   compile(module,{directory,output:true});
  }
  for(const proof of ['CaptureSoundness','CaptureSoundnessExtended']){
   put(directory,proof,read(proof));assert.equal(readFileSync(join(directory,proof+'.lean'),'utf8'),read(proof));
  }
  const initialMutation=index===1||index===2;
  compile('CaptureSoundness',{directory,output:!initialMutation,reject:initialMutation});
  if(!initialMutation)compile('CaptureSoundnessExtended',{directory,output:index===0,reject:index!==0});
  if(index===0){
   for(const [i,test] of cases.entries()){put(directory,'Runtime'+i,runtime(...test));compile('Runtime'+i,{directory});}
  }else{
   put(directory,'Counterexample',witnesses[name]);compile('Counterexample',{directory});
   put(directory,'Runtime',runtime(...cases[index-1]));compile('Runtime',{directory,reject:true,runtime:true});
  }
 }
 return {modules:modules.length,semanticMutants:5,runtimeWitnesses:5,closedWitnesses:20,
  extendedArgumentControls:3,baselineRuntimeControls:5,characterAndAstControls:2,nonTokenScopeControls:2};
}
