(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"load.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.message+" ("+e.number+")";}}
var before=app.preflightProfiles.length;
var p=safe(function(){return app.loadPreflightProfile(File(out+"golem-probe-all.idpp"));});
if(typeof p=="string"||p==null||!p.isValid){row("load",String(p),app.preflightProfiles.length-before); var q=app.preflightProfiles.itemByName("golem-probe-all"); if(q.isValid){p=q; row("load-found",q.name,q.preflightProfileRules.length); var rs=p.preflightProfileRules.everyItem().getElements(), n=0; for(var i=0;i<rs.length;i++) n+=rs[i].ruleDataObjects.length; row("dataobjects",n); p.remove();}} else {row("load","ok",p.name,p.preflightProfileRules.length,app.preflightProfiles.length-before);
 var rs=p.preflightProfileRules.everyItem().getElements(), n=0; for(var i=0;i<rs.length;i++) n+=rs[i].ruleDataObjects.length; row("dataobjects",n); p.remove();}
// vendor idpp
var v=safe(function(){return app.loadPreflightProfile(File("/private/tmp/golem-indesign-research-2026-12-06.xpbDrh/indesign-ruby/vendors/sanbi-1.idpp"));});
row("vendor",String(v)); var vq=app.preflightProfiles.itemByName("Sanbi Preflight 4C_2021"); row("vendor-found",vq.isValid); if(vq.isValid){row("vendor-rules",vq.preflightProfileRules.length); vq.remove();}
// book preflight
var bk=safe(function(){return app.books.add(File(out+"probe-book.indb"));});
if(typeof bk=="string"){row("book",bk);} else {
 row("book","ok");
 var r=app.preflightBookOptions; var props=["preflightScope","preflightWhichLayers","preflightIncludeObjectsOnPasteboard","preflightIncludeNonprintingObjects","preflightProfilePolicy","preflightWorkingProfile"]; for(var i=0;i<props.length;i++) row("appBookOption",props[i],safe(function(){var x=r[props[i]]; return (x&&x.name!==undefined&&typeof x!="string")?x.name:String(x);}));
 row("bookOpt",safe(function(){var o=bk.preflightOptions; var s=[]; for(var i=0;i<props.length;i++){var x=o[props[i]]; s.push(props[i]+"="+((x&&x.name!==undefined&&typeof x!="string")?x.name:String(x)));} return s.join(" ; ");}));
 row("addContent",safe(function(){bk.bookContents.add(File(out+"probe.indd"));return "ok";}));
 row("bookPreflight",safe(function(){return String(bk.preflight(File(out+"book-report.txt"),false));}));
 row("bookPreflightPdf",safe(function(){return String(bk.preflight(File(out+"book-report.pdf"),false));}));
 row("bookContentStatus",safe(function(){return String(bk.bookContents[0].status);}));
 bk.close(SaveOptions.NO);
}
log.close(); return "done";
})();
