//@include "common.jsxinc"
(function(){
LOG=openw("report2.tsv");
var uil=app.scriptPreferences.userInteractionLevel; row("pref-before","userInteractionLevel",uil);
app.scriptPreferences.userInteractionLevel=UserInteractionLevels.NEVER_INTERACT;
var d=null,t=null,prof=null,bk=null,docs=[];
var SCR="/Applications/Adobe InDesign 2027/Scripts/Preflight/";
try{
 // template structure
 t=app.open(File(SCR+"PreflightReport.indt"),false);
 step("indt-pages",function(){return t.pages.length+" pages; size="+t.documentPreferences.pageWidth+"x"+t.documentPreferences.pageHeight;});
 step("indt-frames",function(){var s=[]; for(var i=0;i<t.textFrames.length;i++){var f=t.textFrames[i]; s.push(i+": tables="+f.tables.length+(f.tables.length?" rows="+f.tables[0].rows.length+" cols="+f.tables[0].columns.length:"")+" text="+f.parentStory.contents.substr(0,80));} return s.join(" ;; ");});
 step("indt-pstyles",function(){var s=[]; for(var i=0;i<t.paragraphStyles.length;i++) s.push(t.paragraphStyles[i].name); return s.join(", ");});
 step("indt-vars",function(){var s=[]; for(var i=0;i<t.textVariables.length;i++){var v=t.textVariables[i]; var c=""; try{c=v.variableOptions.contents;}catch(e){} s.push(v.name+"="+c);} return s.join(", ");});
 step("indt-swatches",function(){var s=[]; for(var i=0;i<t.swatches.length;i++) s.push(t.swatches[i].name); return s.join(", ");});
 step("indt-masters",function(){var s=[]; for(var i=0;i<t.masterSpreads.length;i++) s.push(t.masterSpreads[i].name+"("+t.masterSpreads[i].textFrames.length+" tf)"); return s.join(", ");});
 t.close(SaveOptions.NO); t=null;
 // sample doc with overset + registration
 d=app.documents.add(false); d.documentPreferences.pagesPerDocument=2;
 d.pages[0].textFrames.add({geometricBounds:[50,50,60,100],contents:"overset overset overset overset overset overset"});
 d.pages[1].rectangles.add({geometricBounds:[50,50,90,90],fillColor:d.swatches.itemByName("Registration")});
 prof=mkprof("golem-probe-report",["ADBE_OversetText","ADBE_Registration"]);
 var pp=app.preflightProcesses.add(d,prof); pp.waitForProcess(30); var ag=pp.aggregatedResults; pp.remove();
 row("entries",ag[2].length);
 function exp(ext){return step("export-"+ext,function(){var of=File(S+"out/report-direct."+ext); if(of.exists) of.remove();
   var args=[["action","export"],["document_name",d.name],["is_book",false],["profile_name",prof.name],["output_file",of],["script_folder",Folder(SCR)],["entries",ag[2]],["open_after_create",false],["font_name","KozMinPr6N-Regular"]];
   var r=app.doScript(File(SCR+"ExportPreflightReport.jsx"),ScriptLanguage.JAVASCRIPT,args);
   return "ret="+r+" exists="+of.exists+" size="+(of.exists?of.length:0);});}
 exp("txt"); exp("pdf");
 step("get_prefs",function(){var r=app.doScript(File(SCR+"ExportPreflightReport.jsx"),ScriptLanguage.JAVASCRIPT,[["action","get_prefs"]]); var s=[]; for(var i=0;i<r.length;i++){ if(r[i][0]=="file_types"){ for(var k=0;k<r[i][1].length;k++) s.push(r[i][1][k][0]+":"+r[i][1][k][1]); } else s.push(r[i][0]+"="+r[i][1]); } return s.join(" | ");});
 d.close(SaveOptions.NO); d=null;
 // book preflight with closed docs
 for(var i=0;i<2;i++){var x=app.documents.add(false); x.pages[0].textFrames.add({geometricBounds:[50,50,60,100],contents:"overset overset overset overset overset overset overset"}); var f=File(S+"out/book-ch"+(i+1)+".indd"); x.save(f); x.close(); docs.push(f);}
 var bf=File(S+"out/probe.indb"); if(bf.exists) bf.remove();
 bk=app.books.add(bf); for(var i=0;i<docs.length;i++) bk.bookContents.add(docs[i]); bk.save();
 row("open-docs-before-book-preflight",app.documents.length);
 step("book-options",function(){var o=app.preflightBookOptions; var s=[]; var pr=o.reflect.properties; for(var i=0;i<pr.length;i++){try{s.push(pr[i].name+"="+o[pr[i].name]);}catch(e){}} return s.join(" | ");});
 function bookp(ext){return step("book-preflight-"+ext,function(){var of=File(S+"out/book-report."+ext); if(of.exists) of.remove(); var r=bk.preflight(of,false); $.sleep(500); return "ret="+r+" exists="+of.exists+" size="+(of.exists?of.length:0)+" docsOpen="+app.documents.length;});}
 bookp("txt"); bookp("pdf");
 step("book-contents-status",function(){var s=[]; for(var i=0;i<bk.bookContents.length;i++) s.push(bk.bookContents[i].name+"="+bk.bookContents[i].status); return s.join(", ");});
}catch(e){row("fatal",e.message+" ("+e.number+") line "+e.line);}
finally{
 if(t&&t.isValid) t.close(SaveOptions.NO);
 if(d&&d.isValid) d.close(SaveOptions.NO);
 if(bk&&bk.isValid) bk.close(SaveOptions.NO);
 if(prof&&prof.isValid) prof.remove();
 app.scriptPreferences.userInteractionLevel=uil; row("pref-after","userInteractionLevel",app.scriptPreferences.userInteractionLevel);
 row("final","profiles",app.preflightProfiles.length,"docs",app.documents.length,"books",app.books.length); LOG.close();
}
return "done";})();
