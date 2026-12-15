//@include "common.jsxinc"
(function(){
LOG=openw("flags.tsv");
var uil=app.scriptPreferences.userInteractionLevel; row("pref-before","userInteractionLevel",uil);
app.scriptPreferences.userInteractionLevel=UserInteractionLevels.NEVER_INTERACT;
var d=null,prof=null;
try{
 d=app.documents.add(false); d.documentPreferences.pagesPerDocument=2;
 d.pages[0].textFrames.add({geometricBounds:[50,50,60,100],contents:"overset overset overset overset overset overset"});
 d.pages[1].rectangles.add({geometricBounds:[50,50,90,90],fillColor:d.swatches.itemByName("Registration")});
 var rr=d.pages[1].rectangles.add({geometricBounds:[100,50,140,90]}); var tmp=File(S+"out/gone.png"); File(S+"../idpf/red20.png").exists? File(S+"../idpf/red20.png").copy(tmp):null;
 prof=mkprof("golem-probe-flags",["ADBE_OversetText","ADBE_Registration","ADBE_BlankPages"]);
 prof.preflightProfileRules.itemByName("ADBE_Registration").flag=PreflightRuleFlag.RETURN_AS_WARNING;
 prof.preflightProfileRules.itemByName("ADBE_BlankPages").flag=PreflightRuleFlag.RETURN_AS_INFORMATIONAL;
 step("flags-readback",function(){var s=[]; for(var i=0;i<prof.preflightProfileRules.length;i++) s.push(prof.preflightProfileRules[i].name+"="+prof.preflightProfileRules[i].flag); return s.join(", ");});
 step("results-with-flags",function(){return runp(d,prof).join(" ;; ");});
 step("embed",function(){d.embed(prof); return d.preflightProfiles.length;});
 step("idml",function(){var f=File(S+"out/flags.idml"); d.exportFile(ExportFormat.INDESIGN_MARKUP,f); return f.exists;});
 // package cancel-on-error: doc has overset ([基本] error). Save first.
 d.save(File(S+"out/pkg-cancel.indd"));
 function pkg(label,ignore){return step("package-"+label,function(){var fo=Folder(S+"out/pkg-"+label); if(!fo.exists) fo.create(); var r=d.packageForPrint(fo,true,true,false,true,true,ignore,true,false,false,"",false,"",true); var files=fo.getFiles(); var s=[]; for(var i=0;i<files.length;i++) s.push(files[i].name); return "ret="+r+" files="+s.join(",");});}
 step("working-profile",function(){return d.preflightOptions.preflightWorkingProfile.name||d.preflightOptions.preflightWorkingProfile;});
 pkg("ignore-false",false);
 pkg("ignore-true",true);
}catch(e){row("fatal",e.message+" ("+e.number+") line "+e.line);}
finally{
 if(d&&d.isValid) d.close(SaveOptions.NO);
 if(prof&&prof.isValid) prof.remove();
 app.scriptPreferences.userInteractionLevel=uil; row("pref-after","userInteractionLevel",app.scriptPreferences.userInteractionLevel);
 row("final","profiles",app.preflightProfiles.length,"docs",app.documents.length); LOG.close();
}
return "done";})();
