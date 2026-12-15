(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"reflect.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.message;}}
function clean(s){return String(s).replace(/[\t\r\n]/g," ");}
function refl(label,o){ if(!o){row("reflect",label,"null");return;} var r=o.reflect; var p=r.properties,m=r.methods;
 for(var i=0;i<p.length;i++){var n=p[i].name; if(n=="__proto__")continue; row("reflect",label,"property",n,clean(safe(function(){return p[i].type;})),clean(safe(function(){return p[i].dataType;})),clean(safe(function(){var v=o[n]; if(v&&typeof v=="object"&&v.constructor&&v.constructor.name!="Array"&&v.constructor.name!="Enumerator") return "object:"+v.constructor.name; return v;})),clean(safe(function(){return p[i].description;})));}
 for(var i=0;i<m.length;i++){var a=[]; var args=m[i].arguments; for(var k=0;k<args.length;k++)a.push(args[k].name+":"+args[k].dataType); row("reflect",label,"method",m[i].name,clean(a.join(",")),clean(safe(function(){return m[i].dataType;})),"",clean(safe(function(){return m[i].description;})));}}
function enumer(n){ var E=$.global[n]; if(!E){row("enum",n,"missing");return;} var p=E.reflect.properties; for(var i=0;i<p.length;i++){var k=p[i].name; if(k=="__proto__"||k=="prototype"||k=="length"||k=="name"||k=="arity"||k=="arguments")continue; row("enum",n,k,String(E[k]));}}
var en=["PreflightRuleFlag","RuleDataType","PreflightScopeOptions","PreflightLayerOptions","PreflightProfileOptions"];
for(var i=0;i<en.length;i++)enumer(en[i]);
var basic=app.preflightProfiles.item(0);
refl("PreflightProfile",basic);
var rule=basic.preflightProfileRules.item(0); refl("PreflightProfileRule",rule);
refl("RuleDataObject",rule.ruleDataObjects.item(0));
refl("app.preflightOptions",app.preflightOptions);
refl("app",{reflect:{properties:[],methods:(function(){var ms=app.reflect.methods,r=[];for(var i=0;i<ms.length;i++)if(/preflight|package|flatten|separation|ink/i.test(ms[i].name))r.push(ms[i]);return r;})()}});
var ap=app.reflect.properties; for(var i=0;i<ap.length;i++) if(/preflight|package|flatten|separation|ink|pdfExport/i.test(ap[i].name)) row("appprop",ap[i].name,clean(safe(function(){return ap[i].dataType;})));
// document
var d=app.documents.add(false);
refl("document.preflightOptions",d.preflightOptions);
var dm=d.reflect.methods; for(var i=0;i<dm.length;i++) if(/preflight|package|flatten|separation|ink|export/i.test(dm[i].name)){var a=[];var args=dm[i].arguments;for(var k=0;k<args.length;k++)a.push(args[k].name+":"+args[k].dataType+(args[k].optional?"?":""));row("docmethod",dm[i].name,a.join(","),clean(safe(function(){return dm[i].description;})));}
var dp=d.reflect.properties; for(var i=0;i<dp.length;i++) if(/preflight|package|flatten|separation|ink|trap/i.test(dp[i].name)) row("docprop",dp[i].name,clean(safe(function(){return dp[i].dataType;})));
// overset frame + missing font
var tf=d.pages[0].textFrames.add({geometricBounds:[20,20,30,60],contents:"overset overset overset overset overset overset overset overset overset"});
var pp=app.preflightProcesses.add(d,basic); pp.waitForProcess(20);
refl("PreflightProcess",pp);
row("result",clean(safe(function(){return pp.processResults;})));
var ag=safe(function(){return pp.aggregatedResults;}); row("aggregated",clean(ag && ag.toSource?ag.toSource():ag));
row("saveReport",clean(safe(function(){pp.saveReport(File(out+"report.pdf"));return "ok";})));
row("saveReportTxt",clean(safe(function(){pp.saveReport(File(out+"report.txt"));return "ok";})));
pp.remove();
d.close(SaveOptions.NO);
log.close(); return "done";
})();
