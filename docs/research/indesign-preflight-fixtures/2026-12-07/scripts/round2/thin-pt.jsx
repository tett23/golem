//@include "common.jsxinc"
(function(){
LOG=openw("thin-ptunits.tsv");
var mu=app.scriptPreferences.measurementUnit; row("pref-before","measurementUnit",mu);
app.scriptPreferences.measurementUnit=MeasurementUnits.POINTS;
var d=null,prof=null;
try{
 d=app.documents.add(false); d.documentPreferences.facingPages=false; d.viewPreferences.strokeMeasurementUnits=MeasurementUnits.POINTS; d.viewPreferences.textSizeMeasurementUnits=MeasurementUnits.POINTS;
 row("doc-units","stroke="+d.viewPreferences.strokeMeasurementUnits,"text="+d.viewPreferences.textSizeMeasurementUnits);
 var sv=[0.01,0.05,0.1,0.11,0.12,0.124,0.126,0.13,0.2,0.3,0.5];
 var tv=[0.5,1,1.5,2,2.5,3,3.5,3.9,4.1,5];
 var n=0;
 for(var i=0;i<sv.length;i++){var p=n?d.pages.add():d.pages[0]; n++; var l=p.graphicLines.add({geometricBounds:[80,80,80,180]}); l.strokeWeight=sv[i]; row("page",n,"line",sv[i],l.strokeWeight,String(l.strokeColor.name));}
 for(var i=0;i<tv.length;i++){var p=d.pages.add(); n++; var t=p.textFrames.add({geometricBounds:[80,80,200,300],contents:"Small text sample"}); t.parentStory.pointSize=tv[i]; row("page",n,"text",tv[i],t.parentStory.characters[0].pointSize,String(t.parentStory.characters[0].fillColor.name));}
 // also rect stroke and CMYK line
 var p=d.pages.add(); n++; var r=p.rectangles.add({geometricBounds:[80,80,180,180],strokeColor:"Black",strokeWeight:0.05}); row("page",n,"rect",0.05,r.strokeWeight);
 var c=d.colors.add({name:"rich",model:ColorModel.PROCESS,space:ColorSpace.CMYK,colorValue:[60,40,40,100]});
 var p=d.pages.add(); n++; var l=p.graphicLines.add({geometricBounds:[80,80,80,180],strokeColor:c}); l.strokeWeight=0.05; row("page",n,"rich-line",0.05,l.strokeWeight);
 prof=mkprof("golem-probe-thin",["ADBE_StrokeRequirements","ADBE_SmallText"]);
 var res=runp(d,prof); for(var i=0;i<res.length;i++) row("res",res[i]);
 // second: min_width 0.3, minSize 6
 prof.preflightProfileRules.itemByName("ADBE_StrokeRequirements").ruleDataObjects.itemByName("min_width").dataValue=0.3;
 prof.preflightProfileRules.itemByName("ADBE_SmallText").ruleDataObjects.itemByName("minSize").dataValue=6;
 var res=runp(d,prof); for(var i=0;i<res.length;i++) row("res-0.3-6",res[i]);
}catch(e){row("fatal",e.message+" ("+e.number+") line "+e.line);}
finally{ if(d&&d.isValid) d.close(SaveOptions.NO); if(prof&&prof.isValid) prof.remove(); app.scriptPreferences.measurementUnit=mu; row("pref-after","measurementUnit",app.scriptPreferences.measurementUnit); LOG.close();}
return "done";})();
