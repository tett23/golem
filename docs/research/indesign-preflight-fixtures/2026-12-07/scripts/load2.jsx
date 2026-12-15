(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"load2.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.message+" ("+e.number+")";}}
var before=app.preflightProfiles.length;
row("load",String(safe(function(){return app.loadPreflightProfile(File(out+"golem-probe-all.idpp"));})),app.preflightProfiles.length-before);
var q=app.preflightProfiles.itemByName("golem-probe-all"); if(q.isValid){var rs=q.preflightProfileRules.everyItem().getElements(), n=0, f={}; for(var i=0;i<rs.length;i++){n+=rs[i].ruleDataObjects.length;} row("loaded",q.preflightProfileRules.length,n); q.remove();}
var d=app.documents.add(false);
var pp=app.preflightProcesses.add(d,app.preflightProfiles.item(0)); pp.waitForProcess(30);
row("save-string",safe(function(){pp.saveReport(out+"report-str.txt");return "ok";}));
row("save-file-txt",safe(function(){pp.saveReport(new File(out+"report-file.txt"));return "ok";}));
$.sleep(3000);
row("exists",File(out+"report-str.txt").exists,File(out+"report-file.txt").exists);
pp.remove(); d.close(SaveOptions.NO);
log.close(); return "done";
})();
