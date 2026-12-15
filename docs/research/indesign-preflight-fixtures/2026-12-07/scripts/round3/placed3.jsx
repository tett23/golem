//@include "common3.jsxinc"
// Round 3 rewrite of round2/placed.jsx. NOT RUN (InDesign was hung in round 2 on the OPI EPS).
// Differences: no OPI EPS (see opi.jsx); each stage is placed, then preflighted, and its results
// are appended to results.tsv before the next stage starts; the log is appended row by row.
(function(){
LOGNAME="placed3-log.tsv"; RESULTS="placed3-results.tsv";
var IN=S+"in/";
var uil=app.scriptPreferences.userInteractionLevel; row("pref-before","userInteractionLevel",uil);
app.scriptPreferences.userInteractionLevel=UserInteractionLevels.NEVER_INTERACT;
var d=null, prof=null;
try{
 d=app.documents.add(false);
 d.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS; d.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
 d.documentPreferences.facingPages=false; d.documentPreferences.pagesPerDocument=13;
 prof=mkprof("golem-probe-placed3",app.allPreflightRuleIDs);
 var cs=prof.preflightProfileRules.itemByName("ADBE_Colorspace").ruleDataObjects; cs.itemByName("no_rgb").dataValue=true; cs.itemByName("no_spot").dataValue=true;
 function pg(n){return d.pages[n-1];}
 function frame(n,b){return pg(n).rectangles.add({geometricBounds:b||[100,100,400,400]});}
 function stage(name,fn){step(name,fn); step(name+"-preflight",function(){return runp(name,d,prof);});}
 stage("s0-empty",function(){return "baseline";});
 var white=d.colors.add({name:"golem-white",model:ColorModel.PROCESS,space:ColorSpace.CMYK,colorValue:[0,0,0,0]});
 stage("s1-white-overprint",function(){var r=pg(1).rectangles.add({geometricBounds:[50,50,100,100],fillColor:white}); r.overprintFill=true; var t=pg(1).textFrames.add({geometricBounds:[200,50,260,300],contents:"white overprint text"}); var c=t.parentStory.characters.everyItem(); c.fillColor=white; c.overprintFill=true; return r.overprintFill;});
 stage("s2-tagged-missing-font",function(){var t=pg(2).textFrames.add({geometricBounds:[50,50,200,400]}); t.place(File(IN+"missingfont.txt")); var f=t.parentStory.characters[0].appliedFont; return (f.name||f)+" | status="+(f.status||"");});
 stage("s3-image-colour",function(){var r=frame(3,[50,50,200,200]); r.place(File(IN+"c1.jpg")); var r2=frame(3,[250,50,400,200]); r2.place(File(IN+"rgb.jpg")); var g=r2.graphics[0]; var b=g.profile; g.profile="Adobe RGB (1998)"; return b+" -> "+g.profile;});
 stage("s4-layer-pdf",function(){var r=frame(4,[50,50,500,500]); r.place(File(IN+"24-visible-and-hidden-objects.pdf")); var gl=r.graphics[0].graphicLayerOptions.graphicLayers; if(gl.length>0) gl[0].currentVisibility=!gl[0].currentVisibility; return gl.length;});
 stage("s5-live-caption",function(){var v=d.textVariables.add({name:"golem-cap",variableType:VariableTypes.LIVE_CAPTION_TYPE}); var t=pg(5).textFrames.add({geometricBounds:[50,50,100,300],contents:"cap: "}); t.parentStory.insertionPoints[-1].textVariableInstances.add({associatedTextVariable:v}); return t.parentStory.contents;});
 var pdfs=["02-unembedded-fonts.pdf","03-one-ppi-rgb.pdf","04-transparent-spot.pdf","05-four-hundred-percent-ink.pdf","06-hairlines.pdf","07-white-overprint.pdf","09-one-point-four-ink-text.pdf"];
 for(var i=0;i<pdfs.length;i++){(function(k){ stage("s"+(6+k)+"-"+pdfs[k],function(){var r=frame(6+k,[0,0,841.89,595.276]); r.place(File(IN+pdfs[k])); return r.graphics[0].constructor.name;}); })(i);}
 row("done");
}catch(e){row("fatal",e.message+" ("+e.number+") line "+e.line);}
finally{
 if(d&&d.isValid) d.close(SaveOptions.NO);
 if(prof&&prof.isValid) prof.remove();
 app.scriptPreferences.userInteractionLevel=uil; row("pref-after","userInteractionLevel",app.scriptPreferences.userInteractionLevel);
 row("profiles-after",app.preflightProfiles.length);
}
return "done";
})();
