(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"trigger-setup.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function step(name,fn){var r; try{r=fn(); row(name,"ok",r===undefined?"":String(r));}catch(e){row(name,"error",e.message+" ("+e.number+")");}}
var old=app.preflightProfiles.itemByName("golem-probe-trigger"); if(old.isValid) old.remove();
var prof=app.preflightProfiles.add({name:"golem-probe-trigger"});
var ids=app.allPreflightRuleIDs; for(var i=0;i<ids.length;i++){var r=prof.preflightProfileRules.add(ids[i]); r.flag=PreflightRuleFlag.RETURN_AS_ERROR;}
step("cfg-colorspace-no_rgb",function(){prof.preflightProfileRules.itemByName("ADBE_Colorspace").ruleDataObjects.itemByName("no_rgb").dataValue=true;});
step("cfg-spot-lab",function(){prof.preflightProfileRules.itemByName("ADBE_SpotColorSetup").ruleDataObjects.itemByName("lab_spots_enabled").dataValue=true;});
step("cfg-bleed-slug-enabled",function(){prof.preflightProfileRules.itemByName("ADBE_BleedSlug").ruleDataObjects.itemByName("slug_enabled").dataValue=true;});
step("cfg-binding",function(){prof.preflightProfileRules.itemByName("ADBE_BleedTrimHazard").ruleDataObjects.itemByName("binding_enabled").dataValue=true;});
step("cfg-res-max",function(){var r=prof.preflightProfileRules.itemByName("ADBE_ImageResolution"); r.ruleDataObjects.itemByName("color_max_enabled").dataValue=true;});
var d=app.documents.add(false);
d.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS; d.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
d.documentPreferences.facingPages=false; d.documentPreferences.pageWidth=595.276; d.documentPreferences.pageHeight=841.89;
d.documentPreferences.documentBleedUniformSize=true; d.documentPreferences.documentBleedTopOffset=0;
d.pages.add(); d.pages.add(); d.pages.add();
var p0=d.pages[0];
step("multipagesize",function(){d.pages[1].resize(CoordinateSpaces.INNER_COORDINATES,AnchorPoint.CENTER_ANCHOR,ResizeMethods.MULTIPLYING_CURRENT_DIMENSIONS_BY,[1.2,1.2]);});
var tf=p0.textFrames.add({geometricBounds:[60,60,200,300]});
tf.contents="Teh quick brwn fox. Small. Scaled. Override. あい. Cross ref target.\rSecond paragraph with lots of text that overflows the frame overflows overflows overflows overflows overflows overflows overflows overflows overflows overflows overflows overflows overflows overflows overflows overflows overflows overflows overflows overflows.";
var st=tf.parentStory;
step("dynamic-spell",function(){app.spellPreferences.dynamicSpellCheck=true; return app.spellPreferences.dynamicSpellCheck;});
step("smalltext",function(){st.characters.itemByRange(20,25).pointSize=2;});
step("scaledtype",function(){st.characters.itemByRange(27,33).horizontalScale=50;});
step("override",function(){st.characters.itemByRange(35,43).tracking=200;});
step("missingfont",function(){st.characters.itemByRange(0,2).appliedFont="Golem Nonexistent Sans\tRegular";});
step("condition",function(){var c=d.conditions.add({name:"golem-cond",indicatorMethod:ConditionIndicatorMethod.USE_HIGHLIGHT}); d.conditionalTextPreferences.showConditionIndicators=ConditionIndicatorMode.SHOW_AND_PRINT_INDICATORS; st.characters.itemByRange(4,8).applyConditions([c]);});
step("xref",function(){var fmt=d.crossReferenceFormats.item(0); var dest=d.paragraphDestinations.add(st.paragraphs[1].insertionPoints[0]); var tf2=d.pages[0].textFrames.add({geometricBounds:[300,60,340,300],contents:"See "}); var src=d.crossReferenceSources.add(tf2.parentStory.insertionPoints[-1],fmt); d.hyperlinks.add(src,dest); st.paragraphs[1].insertionPoints[0].contents="CHANGED "; return d.hyperlinks.length;});
step("track",function(){st.trackChanges=true; st.insertionPoints[-1].contents=" tracked"; return st.changes.length;});
step("span",function(){var tf3=d.pages[0].textFrames.add({geometricBounds:[360,60,420,300],contents:"Span heading\rbody"}); tf3.parentStory.paragraphs[0].spanColumnType=SpanColumnTypeOptions.SPAN_COLUMNS; tf3.parentStory.paragraphs[0].spanSplitColumnCount=3;});
// colours
var rgb=d.colors.add({name:"golem-rgb",model:ColorModel.PROCESS,space:ColorSpace.RGB,colorValue:[0,128,255]});
var cmy=d.colors.add({name:"golem-cmy",model:ColorModel.PROCESS,space:ColorSpace.CMYK,colorValue:[50,40,30,0]});
var sp1=d.colors.add({name:"golem-spot1",model:ColorModel.SPOT,space:ColorSpace.CMYK,colorValue:[0,100,0,0]});
var sp2=d.colors.add({name:"golem-spot2",model:ColorModel.SPOT,space:ColorSpace.LAB,colorValue:[50,20,20]});
function rect(pg,b,props){var r=pg.rectangles.add({geometricBounds:b}); for(var k in props){ try{r[k]=props[k];}catch(e){row("rectprop-"+k,"error",e.message);} } return r;}
var p1=d.pages[2];
step("rgbfill",function(){rect(p1,[60,60,100,100],{fillColor:rgb});});
step("cmyfill",function(){rect(p1,[60,110,100,150],{fillColor:cmy});});
step("spots",function(){rect(p1,[60,160,100,200],{fillColor:sp1}); rect(p1,[60,210,100,250],{fillColor:sp2});});
step("overprint",function(){rect(p1,[110,60,150,100],{fillColor:d.swatches.itemByName("Black"),overprintFill:true});});
step("whiteoverprint",function(){rect(p1,[110,110,150,150],{fillColor:d.swatches.itemByName("Paper"),overprintFill:true});});
step("registration",function(){rect(p1,[110,160,150,200],{fillColor:d.swatches.itemByName("Registration")});});
step("transparency",function(){var r=rect(p1,[110,210,150,250],{fillColor:cmy}); r.transparencySettings.blendingSettings.opacity=50;});
step("blendspace",function(){d.transparencyPreferences.blendingSpace=BlendingSpace.RGB; return String(d.transparencyPreferences.blendingSpace);});
step("stroke",function(){rect(p1,[160,60,200,100],{strokeWeight:0.05,strokeColor:d.swatches.itemByName("Black")});});
step("hidden",function(){rect(p1,[160,110,200,150],{fillColor:cmy,visible:false});});
step("trimhazard",function(){rect(p1,[2,60,20,100],{fillColor:cmy});});
step("button",function(){p1.buttons.add({geometricBounds:[160,210,200,250]});});
step("hyperlink-url",function(){var tfu=p1.textFrames.add({geometricBounds:[220,60,240,300],contents:"bad url"}); var s=d.hyperlinkTextSources.add(tfu.parentStory.texts[0]); var u=d.hyperlinkURLDestinations.add("http://golem-nonexistent.invalid/"); d.hyperlinks.add(s,u);});
// images
step("image-low-res-rgb-nonprop",function(){var r=rect(p1,[300,60,444,204],{}); r.place(File(out+"red20.png")); var g=r.graphics[0]; g.horizontalScale=600; g.verticalScale=500; return g.effectivePpi+"|"+g.actualPpi;});
step("image-missing",function(){var f=File(out+"blue-tmp.png"); File(out+"blue20.png").copy(f); var r=rect(p1,[300,220,340,260],{}); r.place(f); f.remove(); return d.links.length;});
step("image-high-res",function(){var r=rect(p1,[350,220,351,221],{}); r.place(File(out+"red20.png")); r.fit(FitOptions.CONTENT_TO_FRAME); return r.graphics[0].effectivePpi;});
d.save(File(out+"probe-triggers.indd"));
var pp=app.preflightProcesses.add(d,prof); pp.waitForProcess();
var ag=pp.aggregatedResults; var res=File(out+"trigger-results.tsv"); res.encoding="UTF-8"; res.lineFeed="Unix"; res.open("w");
res.writeln(["depth","text","page","info","details"].join("\t"));
var e=ag[2]; for(var i=0;i<e.length;i++){var det=[]; var dd=e[i][4]; for(var k=0;k<dd.length;k++) det.push(dd[k][0]+"="+dd[k][1]); res.writeln([e[i][0],e[i][1],e[i][2],String(e[i][3]).replace(/[\r\n\t]+/g," / "),det.join(" | ").replace(/[\r\n\t]+/g," / ")].join("\t"));}
res.close();
row("results-count",e.length);
pp.remove();
d.close(SaveOptions.NO);
log.close(); return "done";
})();
