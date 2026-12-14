(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"report.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.message;}}
var p=app.preflightProfiles.itemByName("golem-probe-all"); if(p.isValid){p.remove(); row("cleanup-profile","removed");}
var docs=app.documents.everyItem().getElements(); for(var i=0;i<docs.length;i++){ if(!docs[i].saved && docs[i].windows.length==0){row("cleanup-doc",docs[i].name); docs[i].close(SaveOptions.NO);} }
var basic=app.preflightProfiles.item(0);
var d=app.documents.add(false);
row("embed-basic",safe(function(){d.embed(basic);return "ok";})); var dup=basic.duplicate(); row("dup",dup.name,dup.description.replace(/[\r\n]/g," ")); row("embed-dup",safe(function(){d.embed(dup);return "ok";}));
row("idml",safe(function(){d.exportFile(ExportFormat.INDESIGN_MARKUP,File(out+"basic.idml"));return "ok";}));
d.close(SaveOptions.NO);
var d2=app.documents.add(false);
d2.pages[0].textFrames.add({geometricBounds:[20,20,30,60],contents:"overset overset overset overset overset overset overset overset overset"});
var pp=app.preflightProcesses.add(d2,basic);
row("wait",safe(function(){return pp.waitForProcess();}));
row("txt",safe(function(){pp.saveReport(File(out+"report-basic.txt"));return "ok";}));
row("pdf",safe(function(){pp.saveReport(File(out+"report-basic.pdf"));return "ok";}));
row("results",String(pp.processResults).replace(/[\r\n\t]/g," "));
row("aggregated",pp.aggregatedResults.toSource());
pp.remove();
d2.pages.add(); d2.pages[1].textFrames.add({geometricBounds:[20,20,30,60],contents:"overset overset overset overset overset overset overset overset overset"});
d2.preflightOptions.preflightScope="2";
row("scope",safe(function(){return String(d2.preflightOptions.preflightScope);}));
var pp2=app.preflightProcesses.add(d2,basic); pp2.waitForProcess();
row("scope2-results",String(pp2.processResults).replace(/[\r\n\t]/g," "));
row("scope2-aggregated",pp2.aggregatedResults.toSource());
pp2.remove();
d2.preflightOptions.preflightScope=PreflightScopeOptions.PREFLIGHT_ALL_PAGES;
var pp3=app.preflightProcesses.add(d2,basic); pp3.waitForProcess();
row("all-results",String(pp3.processResults).replace(/[\r\n\t]/g," "));
pp3.remove();
d2.close(SaveOptions.NO);
dup.remove(); row("profiles-after",app.preflightProfiles.length, app.documents.length);
log.close(); return "done";
})();
