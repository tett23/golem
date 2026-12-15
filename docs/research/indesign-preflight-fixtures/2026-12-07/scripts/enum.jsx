(function(){
var out=File($.fileName).parent.fsName+"/";
var log=File(out+"enum.tsv"); log.encoding="UTF-8"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.message;}}
function ser(v){ if(v===null||v===undefined) return String(v); if(v instanceof Array){var a=[];for(var i=0;i<v.length;i++)a.push(ser(v[i]));return "["+a.join(",")+"]";} if(typeof v==="object"&&v.constructor&&v.constructor.name==="RuleDataObject"){return "{"+v.name+":"+v.dataType+"="+ser(v.dataValue)+"}";} return String(v).replace(/[\t\r\n]/g," ");}
function dumpData(prefix,objs){ for(var i=0;i<objs.length;i++){var d=objs[i]; row(prefix,"data",d.name,String(d.dataType),ser(safe(function(){return d.dataValue;})));}}
function dumpRule(prefix,r){ row(prefix,"rule",r.id,r.name,String(r.flag),ser(safe(function(){return r.description;}))); dumpData(prefix+"\t"+r.id,r.ruleDataObjects.everyItem().getElements());}
row("version",app.version,safe(function(){return app.build;}),app.locale);
var cls=["PreflightProfile","PreflightProfileRule","RuleDataObject","PreflightProcess","PreflightOption","PreflightBookOption","PreflightRuleInstance"];
for(var c=0;c<cls.length;c++){ var r=safe(function(){return $.global[cls[c]].reflect;}); if(typeof r==="string"){row("reflect",cls[c],r);continue;}
 var p=r.properties,m=r.methods; for(var i=0;i<p.length;i++)row("reflect",cls[c],"property",p[i].name,safe(function(){return p[i].type;}),safe(function(){return p[i].description;}).toString().replace(/[\t\r\n]/g," "));
 for(var i=0;i<m.length;i++)row("reflect",cls[c],"method",m[i].name,"",safe(function(){return m[i].description;}).toString().replace(/[\t\r\n]/g," "));}
var po=app.preflightOptions; var props=po.reflect.properties; for(var i=0;i<props.length;i++){var n=props[i].name; if(n=="__proto__"||n=="parent"||n=="properties"||n=="isValid"||n=="eventListeners"||n=="events")continue; row("appPreflightOptions",n,ser(safe(function(){var v=po[n]; return (v&&v.name!==undefined)?("object:"+v.name):v;})));}
var profs=app.preflightProfiles.everyItem().getElements();
for(var i=0;i<profs.length;i++){var pr=profs[i]; row("profile",pr.name,pr.id,ser(safe(function(){return pr.description;})),pr.preflightProfileRules.length);
 var rules=pr.preflightProfileRules.everyItem().getElements(); for(var j=0;j<rules.length;j++)dumpRule("profile:"+pr.name,rules[j]);}
var ids=File(out+"ids.txt"); ids.encoding="UTF-8"; ids.open("r"); var cand=ids.read().split(/\s+/); ids.close();
var probe=app.preflightProfiles.add({name:"golem-probe-all"});
row("probe-initial-rules",probe.preflightProfileRules.length);
for(var k=0;k<cand.length;k++){var id=cand[k]; if(!id)continue; var res=safe(function(){var r=probe.preflightProfileRules.add(id); return r;});
 if(typeof res==="string"){row("probe",id,"add-failed",res);continue;}
 dumpRule("probe",res);}
row("export",ser(safe(function(){probe.exportPreflightProfile(File(out+"golem-probe-all.idpp"));return "ok";})));
// all enabled as error
var rules=probe.preflightProfileRules.everyItem().getElements(); for(var j=0;j<rules.length;j++){ safe(function(){rules[j].flag=PreflightRuleFlag.RETURN_AS_ERROR;}); }
row("export2",ser(safe(function(){probe.exportPreflightProfile(File(out+"golem-probe-all-error.idpp"));return "ok";})));
for(var i=0;i<profs.length;i++){ (function(pr){row("export-existing",pr.name,ser(safe(function(){pr.exportPreflightProfile(File(out+"existing-"+i+".idpp"));return "ok";})));})(profs[i]); }
var e=app.preflightProfiles.add({name:"golem-probe-empty"}); row("export-empty",ser(safe(function(){e.exportPreflightProfile(File(out+"golem-probe-empty.idpp"));return "ok";}))); e.remove();
probe.remove();
log.close();
return "done";
})();
