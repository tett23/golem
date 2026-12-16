//@include "common.jsxinc"
(function(){
LOG=openw("placed-setup.tsv");
var IN=S+"in/";
var uil=app.scriptPreferences.userInteractionLevel; row("pref-before","userInteractionLevel",uil);
app.scriptPreferences.userInteractionLevel=UserInteractionLevels.NEVER_INTERACT;
var d=null, prof=null;
try{
 var ep=app.epsImportPreferences; var pr=ep.reflect.properties; for(var i=0;i<pr.length;i++){var n=pr[i].name; try{row("epsprefs",n,String(ep[n]));}catch(e){}}
 var ap=app.reflect.properties; for(var i=0;i<ap.length;i++) if(/math/i.test(ap[i].name)) row("app-math-prop",ap[i].name);
 d=app.documents.add(false);
 var dp=d.reflect.properties; for(var i=0;i<dp.length;i++) if(/math/i.test(dp[i].name)) row("doc-math-prop",dp[i].name);
 var tp=TextFrame.reflect? null:null;
 d.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS; d.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
 d.documentPreferences.facingPages=false; d.documentPreferences.pagesPerDocument=14;
 function pg(n){return d.pages[n-1];}
 function frame(n,b){return pg(n).rectangles.add({geometricBounds:b||[100,100,400,400]});}
 // p1 white overprint
 var white=d.colors.add({name:"golem-white",model:ColorModel.PROCESS,space:ColorSpace.CMYK,colorValue:[0,0,0,0]});
 step("p1-white-fill-op",function(){var r=pg(1).rectangles.add({geometricBounds:[50,50,100,100],fillColor:white}); r.overprintFill=true; return r.overprintFill;});
 step("p1-white-stroke-op",function(){var r=pg(1).rectangles.add({geometricBounds:[120,50,170,100],strokeColor:white,strokeWeight:2}); r.overprintStroke=true; return r.overprintStroke;});
 step("p1-white-text-op",function(){var t=pg(1).textFrames.add({geometricBounds:[200,50,260,300],contents:"white overprint text"}); var c=t.parentStory.characters.everyItem(); c.fillColor=white; c.overprintFill=true; return t.parentStory.characters[0].overprintFill;});
 step("p1-paper-op",function(){var r=pg(1).rectangles.add({geometricBounds:[300,50,350,100],fillColor:d.swatches.itemByName("Paper")}); r.overprintFill=true; return r.overprintFill;});
 // p2 missing font via tagged text
 step("p2-tagged-missing-font",function(){var t=pg(2).textFrames.add({geometricBounds:[50,50,200,400]}); t.place(File(IN+"missingfont.txt")); var f=t.parentStory.characters[0].appliedFont; return t.parentStory.contents+" | font="+(f.name||f)+" | status="+(f.status||"");});
 step("p2-doc-fonts",function(){var s=[]; for(var i=0;i<d.fonts.length;i++) s.push(d.fonts[i].name+"="+d.fonts[i].status); return s.join(", ");});
 // p3 image colour management
 step("p3-cmyk-jpeg",function(){var r=frame(3,[50,50,200,200]); r.place(File(IN+"c1.jpg")); var g=r.graphics[0]; return g.space+" | profile="+g.profile+" | policy="+g.profilePolicy;});
 step("p3-rgb-override",function(){var r=frame(3,[250,50,400,200]); r.place(File(IN+"rgb.jpg")); var g=r.graphics[0]; var b=g.profile; g.profile="Adobe RGB (1998)"; return b+" -> "+g.profile;});
 // p4 layered pdf
 step("p4-layer-pdf",function(){var r=frame(4,[50,50,500,500]); r.place(File(IN+"24-visible-and-hidden-objects.pdf")); var g=r.graphics[0]; var gl=g.graphicLayerOptions.graphicLayers; var s=[]; for(var i=0;i<gl.length;i++) s.push(gl[i].name+"="+gl[i].currentVisibility+"/orig "+gl[i].originalVisibility); if(gl.length>0){gl[0].currentVisibility=!gl[0].currentVisibility;} var g2=d.pages[3].rectangles[0].graphics[0].graphicLayerOptions.graphicLayers; var s2=[]; for(var i=0;i<g2.length;i++) s2.push(g2[i].name+"="+g2[i].currentVisibility); return s.join(", ")+" => "+s2.join(", ");});
 // p5 unresolved live caption
 step("p5-live-caption",function(){var v=d.textVariables.add({name:"golem-cap",variableType:VariableTypes.LIVE_CAPTION_TYPE}); var t=pg(5).textFrames.add({geometricBounds:[50,50,100,300],contents:"cap: "}); t.parentStory.insertionPoints[-1].textVariableInstances.add({associatedTextVariable:v}); return t.parentStory.contents;});
 // p6 OPI eps
 step("p6-opi-eps",function(){var r=frame(6,[50,50,150,150]); r.place(File(IN+"opi.eps")); var g=r.graphics[0]; var s=g.constructor.name; try{s+=" | opi="+g.opiImageLink;}catch(e){} return s+" | links="+d.links.length;});
 var pdfs=["02-unembedded-fonts.pdf","03-one-ppi-rgb.pdf","04-transparent-spot.pdf","05-four-hundred-percent-ink.pdf","06-hairlines.pdf","07-white-overprint.pdf","09-one-point-four-ink-text.pdf"];
 for(var i=0;i<pdfs.length;i++){(function(k){ step("p"+(7+k)+"-"+pdfs[k],function(){var r=frame(7+k,[0,0,841.89,595.276]); r.place(File(IN+pdfs[k])); return r.graphics[0].constructor.name;}); })(i);}
 d.save(File(S+"out/placed.indd"));
 prof=mkprof("golem-probe-placed",app.allPreflightRuleIDs);
 var cs=prof.preflightProfileRules.itemByName("ADBE_Colorspace").ruleDataObjects; cs.itemByName("no_rgb").dataValue=true; cs.itemByName("no_spot").dataValue=true;
 var res=runp(d,prof);
 var o=openw("placed-results.tsv"); for(var i=0;i<res.length;i++) o.writeln(res[i]); o.close();
 row("results",res.length);
}catch(e){row("fatal",e.message+" ("+e.number+") line "+e.line);}
finally{
 if(d&&d.isValid) d.close(SaveOptions.NO);
 if(prof&&prof.isValid) prof.remove();
 app.scriptPreferences.userInteractionLevel=uil; row("pref-after","userInteractionLevel",app.scriptPreferences.userInteractionLevel);
 row("profiles-after",app.preflightProfiles.length); LOG.close();
}
return "done";
})();
