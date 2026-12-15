(function(){
var S="/private/tmp/claude-501/s/414393320872/scratchpad/idpf2/";
var o=File(S+"incopy.tsv"); o.encoding="UTF-8"; o.lineFeed="Unix"; o.open("w");
function row(){o.writeln([].slice.call(arguments).join("\t"));}
row("app",app.name,app.version);
var names=["allPreflightRuleIDs","allPreflightRuleCategories","allPreflightObjectTypes","preflightRules","preflightProfiles","preflightProcesses","preflightOptions","preflightBookOptions"];
for(var i=0;i<names.length;i++){var n=names[i]; try{var v=app[n]; var s; if(v===undefined) s="undefined"; else if(v.constructor.name=="Array") s=v.length+": "+v.join(","); else if(v.length!==undefined) {var a=[]; for(var k=0;k<v.length;k++){try{a.push(v[k].name);}catch(e){}} s=v.length+": "+a.join(",");} else s=String(v); row("prop",n,s);}catch(e){row("prop",n,"ERR "+e.message+" ("+e.number+")");}}
var ap=app.reflect.properties; for(var i=0;i<ap.length;i++) if(/preflight/i.test(ap[i].name)) row("reflect",ap[i].name);
var am=app.reflect.methods; for(var i=0;i<am.length;i++) if(/preflight/i.test(am[i].name)) row("reflect-method",am[i].name);
try{row("translate",app.translateKeyString("$ID/kPreflightUIPaletteName"));}catch(e){row("translate","ERR "+e.message);}
try{var acts=app.menuActions.everyItem().getElements(); var c=0; for(var i=0;i<acts.length;i++){var n=acts[i].name; if(/プリフライト|パッケージ|分版|Preflight/.test(n)){row("menuAction",acts[i].id,acts[i].area,n); c++;}} row("menuActions-total",acts.length,"matched",c);}catch(e){row("menuActions","ERR "+e.message);}
o.close(); return "ok";})();
