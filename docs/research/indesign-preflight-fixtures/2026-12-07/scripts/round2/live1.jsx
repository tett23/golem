//@include "common.jsxinc"
(function(){
LOG=openw("live1.tsv");
row("app-working-before",app.preflightOptions.preflightWorkingProfile.name||app.preflightOptions.preflightWorkingProfile);
var d=app.documents.add(true); d.label="golem-live";
d.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS; d.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
step("units",function(){d.viewPreferences.strokeMeasurementUnits=MeasurementUnits.POINTS; d.viewPreferences.textSizeMeasurementUnits=MeasurementUnits.POINTS; return d.viewPreferences.strokeMeasurementUnits+"|"+d.viewPreferences.textSizeMeasurementUnits;});
d.documentPreferences.facingPages=false; d.documentPreferences.pagesPerDocument=2;
var reg=d.swatches.itemByName("Registration"); var blk=d.swatches.itemByName("Black");
function rect(pg,b,props){var r=pg.rectangles.add({geometricBounds:b}); for(var k in props) r[k]=props[k]; return r;}
rect(d.pages[0],[50,50,90,90],{name:"p1",fillColor:reg});
rect(d.pages[1],[50,50,90,90],{name:"p2",fillColor:reg});
rect(d.pages[0],[50,-200,90,-160],{name:"pasteboard",fillColor:reg});
rect(d.pages[0],[100,50,140,90],{name:"nonprinting",fillColor:reg,nonprinting:true});
var lh=d.layers.add({name:"hidden"}); var r1=rect(d.pages[0],[150,50,190,90],{name:"hiddenlayer",fillColor:reg}); r1.itemLayer=lh; lh.visible=false;
step("stroke-rect-005",function(){var r=rect(d.pages[1],[300,50,340,90],{name:"stroke005",strokeColor:blk,fillColor:d.swatches.itemByName("None")}); r.strokeWeight=0.05; return r.strokeWeight;});
step("stroke-rect-01",function(){var r=rect(d.pages[1],[300,100,340,140],{name:"stroke01",strokeColor:blk}); r.strokeWeight=0.1; return r.strokeWeight;});
step("stroke-line-005",function(){var l=d.pages[1].graphicLines.add({geometricBounds:[360,50,360,200],strokeColor:blk}); l.strokeWeight=0.05; return l.strokeWeight;});
step("text",function(){var tf=d.pages[1].textFrames.add({geometricBounds:[400,50,500,300]}); tf.contents="Teh quick brwn fox jumpd. Small text here."; var st=tf.parentStory; st.appliedLanguage=app.languagesWithVendors.itemByName("English: USA"); st.characters.itemByRange(26,36).pointSize=3; return st.characters[30].pointSize;});
var prof=mkprof("golem-probe-live",["ADBE_Registration","ADBE_SpellCheck","ADBE_StrokeRequirements","ADBE_SmallText"]);
step("embed",function(){d.embed(prof); return d.preflightProfiles[0].name;});
step("set-process-profile",function(){var ps=app.preflightProcesses; for(var i=0;i<ps.length;i++){ if(ps[i].targetObject.label=="golem-live"){ ps[i].appliedProfile=d.preflightProfiles[0]; return i+":"+ps[i].appliedProfile.name;}} return "none "+ps.length;});
LOG.close(); return "ok";
})();
