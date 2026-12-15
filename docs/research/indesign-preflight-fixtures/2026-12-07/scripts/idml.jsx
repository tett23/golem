(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"idml.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.message;}}
var ids=app.allPreflightRuleIDs;
var probe=app.preflightProfiles.add({name:"golem-probe-all",description:"golem probe: every rule"});
for(var i=0;i<ids.length;i++) probe.preflightProfileRules.add(ids[i]);
var d=app.documents.add(false);
row("embed",safe(function(){var p=d.embed(probe); return p.name+"|"+d.preflightProfiles.length;}));
row("embedBasic",safe(function(){var p=d.embed("[基本]"); return p.name+"|"+d.preflightProfiles.length;}));
row("idml",safe(function(){d.exportFile(ExportFormat.INDESIGN_MARKUP,File(out+"probe-all.idml"));return "ok";}));
d.close(SaveOptions.NO);
// report saving
var d2=app.documents.add(false);
d2.pages[0].textFrames.add({geometricBounds:[20,20,30,60],contents:"overset overset overset overset overset overset overset overset overset"});
var pp=app.preflightProcesses.add(d2,app.preflightProfiles.item("[基本]"));
row("wait",safe(function(){return pp.waitForProcess();}));
row("txt",safe(function(){pp.saveReport(File(out+"report-basic.txt"));return "ok";}));
row("pdf",safe(function(){pp.saveReport(File(out+"report-basic.pdf"));return "ok";}));
row("results",String(pp.processResults).replace(/[\r\n\t]/g," "));
row("aggregated",pp.aggregatedResults.toSource());
// scope string
d2.pages.add(); d2.preflightOptions.preflightScope="2";
row("scope",safe(function(){return String(d2.preflightOptions.preflightScope);}));
var pp2=app.preflightProcesses.add(d2,app.preflightProfiles.item("[基本]")); pp2.waitForProcess();
row("scope2-results",String(pp2.processResults).replace(/[\r\n\t]/g," "));
pp.remove(); pp2.remove();
d2.close(SaveOptions.NO);
probe.remove();
row("profiles-after",app.preflightProfiles.length);
log.close(); return "done";
})();
