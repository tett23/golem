//@include "common.jsxinc"
(function(){
LOG=openw("windowed.tsv");
var spell0=app.spellPreferences.dynamicSpellCheck; row("pref-before","dynamicSpellCheck",spell0);
row("processes-before",app.preflightProcesses.length);
var d=app.documents.add(true);
try{
 d.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS; d.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
 d.documentPreferences.facingPages=false; d.documentPreferences.pagesPerDocument=2;
 var lw=d.layoutWindows[0]; var props=lw.reflect.properties;
 for(var i=0;i<props.length;i++){var n=props[i].name; if(n=="parent"||n=="activePage"||n=="activeSpread") continue; var v; try{v=lw[n]; if(v&&v.constructor&&v.constructor.name=="Array") v="["+v.join(",")+"]"; else v=String(v);}catch(e){v="ERR "+e.number;} row("lw",n,v);}
 step("lw-overprintPreview-set",function(){var b=lw.overprintPreview; lw.overprintPreview=true; var a=lw.overprintPreview; lw.overprintPreview=b; return b+"->"+a+"->"+lw.overprintPreview;});
 step("lw-proofing",function(){return lw.proofingType+"|"+lw.proofingProfile;});
 var dprops=d.reflect.properties; for(var i=0;i<dprops.length;i++){var n=dprops[i].name; if(/preflight|separ|overprint|proof|ink|trap|flatten/i.test(n)) row("doc-prop",n);}
 var po=d.preflightOptions; var pprops=po.reflect.properties; for(var i=0;i<pprops.length;i++){var n=pprops[i].name; var v; try{v=String(po[n]);}catch(e){v="ERR "+e.number;} row("doc-po",n,v);}
 // scope fixtures with registration
 var reg=d.swatches.itemByName("Registration");
 function rect(pg,b,props){var r=pg.rectangles.add({geometricBounds:b,fillColor:reg}); for(var k in props) r[k]=props[k]; return r;}
 rect(d.pages[0],[50,50,90,90],{name:"p1"});
 rect(d.pages[1],[50,50,90,90],{name:"p2"});
 rect(d.pages[0],[50,-200,90,-160],{name:"pasteboard"});
 rect(d.pages[0],[100,50,140,90],{name:"nonprinting",nonprinting:true});
 var lh=d.layers.add({name:"hidden"}); var r1=rect(d.pages[0],[150,50,190,90],{name:"hiddenlayer"}); r1.itemLayer=lh; lh.visible=false;
 var lnp=d.layers.add({name:"nonprintlayer"}); var r2=rect(d.pages[0],[200,50,240,90],{name:"nonprintlayer"}); r2.itemLayer=lnp; lnp.printable=false;
 var prof=mkprof("golem-probe-scope2",["ADBE_Registration"]);
 function trial(label,setter){ step("scope-"+label,function(){ if(setter) setter(); var rb="scope="+po.preflightScope+" layers="+po.preflightWhichLayers+" pb="+po.preflightIncludeObjectsOnPasteboard+" np="+po.preflightIncludeNonprintingObjects; var res=runp(d,prof); var n3=0; for(var i=0;i<res.length;i++) if(res[i].charAt(0)=="3") n3++; return rb+" || n3="+n3+" || "+res.join(" ;; ");}); }
 trial("default");
 trial("pages-1",function(){po.preflightScope="1";});
 trial("pages-2",function(){po.preflightScope="2";});
 trial("pages-all",function(){po.preflightScope=PreflightScopeOptions.PREFLIGHT_ALL_PAGES;});
 trial("pasteboard",function(){po.preflightIncludeObjectsOnPasteboard=true;});
 trial("nonprinting",function(){po.preflightIncludeNonprintingObjects=true;});
 trial("all-layers",function(){po.preflightWhichLayers=PreflightLayerOptions.PREFLIGHT_ALL_LAYERS;});
 // live preflight: embed profile and look at app.preflightProcesses
 step("embed",function(){d.embed(prof); return d.preflightProfiles.length;});
 step("working-profile-doc",function(){po.preflightWorkingProfile=d.preflightProfiles[0]; return String(po.preflightWorkingProfile.name);});
 po.preflightScope="1"; po.preflightIncludeObjectsOnPasteboard=false; po.preflightIncludeNonprintingObjects=false; po.preflightWhichLayers=PreflightLayerOptions.PREFLIGHT_VISIBLE_PRINTABLE_LAYERS;
 step("live-processes",function(){var s=[]; var ps=app.preflightProcesses; for(var i=0;i<ps.length;i++){var p=ps[i]; var t=""; try{t=p.targetObject.name;}catch(e){t="?";} var pr=""; try{pr=p.appliedProfile.name;}catch(e){} s.push(i+":"+t+"/"+pr+"/"+p.description);} return ps.length+" || "+s.join(" ;; ");});
 step("live-results",function(){var ps=app.preflightProcesses; var s=[]; for(var i=0;i<ps.length;i++){var p=ps[i]; try{if(p.targetObject!=d && p.targetObject.name!=d.name) continue;}catch(e){continue;} p.waitForProcess(30); var e=p.aggregatedResults[2]; for(var k=0;k<e.length;k++) s.push(e[k][0]+":"+e[k][1]+(e[k][2]?"@p"+e[k][2]:""));} return s.join(" ;; ");});
}finally{
 d.close(SaveOptions.NO);
 var p=app.preflightProfiles.itemByName("golem-probe-scope2"); if(p.isValid) p.remove();
 app.spellPreferences.dynamicSpellCheck=spell0; row("pref-after","dynamicSpellCheck",app.spellPreferences.dynamicSpellCheck);
 row("profiles-after",app.preflightProfiles.length);
 LOG.close();
}
return "done";
})();
