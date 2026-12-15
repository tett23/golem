(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"sweep.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.message+" ("+e.number+")";}}
function flat(ag){var e=ag[2],s=[]; for(var i=0;i<e.length;i++){ var det=[]; for(var k=0;k<e[i][4].length;k++) det.push(e[i][4][k][0]+"="+e[i][4][k][1]); s.push(e[i][0]+":"+e[i][1]+(e[i][2]?"@p"+e[i][2]:"")+(det.length?" {"+det.join(" | ")+"}":""));} return s.join(" ;; ").replace(/[\r\n\t]+/g," / ");}
function run(d,ruleId,data){var p=app.preflightProfiles.add({name:"golem-sweep"}); var r=p.preflightProfileRules.add(ruleId); r.flag=PreflightRuleFlag.RETURN_AS_ERROR; for(var k in data){ r.ruleDataObjects.itemByName(k).dataValue=data[k]; } var pp=app.preflightProcesses.add(d,p); pp.waitForProcess(); var s=flat(pp.aggregatedResults); pp.remove(); p.remove(); return s;}
// reopen saved doc
var d0=app.open(File(out+"probe-triggers.indd"),false);
row("links-status",safe(function(){var L=d0.links.everyItem().getElements(),s=[]; for(var i=0;i<L.length;i++) s.push(L[i].name+"="+L[i].status); return s.join(",");}));
var ids=["ADBE_MissingModifiedGraphics","ADBE_InaccessibleUrlLinks","ADBE_SpellCheck","ADBE_MissingGlyph","ADBE_MissingFonts","ADBE_ImageColorManagement","ADBE_LayerVisibility","ADBE_OPI","ADBE_UnresolvedCaption","ADBE_MathExprPlaceHolders","ADBE_WhiteOverprint","ADBE_PageCount","ADBE_FontUsage"];
for(var i=0;i<ids.length;i++) row("reopen",ids[i],safe(function(){return run(d0,ids[i],{});}));
row("fontusage-all",safe(function(){return run(d0,"ADBE_FontUsage",{no_ATC:true,no_Bitmap:true,no_CID:true,no_MultipleMaster:true,no_OpenTypeCFF:true,no_OpenTypeCID:true,no_OpenTypeTT:true,no_TrueType:true,no_Type1:true,no_protected:true});}));
// glyph/font additions
var tf=d0.pages[0].textFrames.add({geometricBounds:[500,60,560,300],contents:"x😀y"});
row("fontstyle-missing",safe(function(){tf.parentStory.characters[0].fontStyle="GolemFake"; return tf.parentStory.characters[0].fontStyle;}));
row("glyph",safe(function(){return run(d0,"ADBE_MissingGlyph",{});}));
row("fonts",safe(function(){return run(d0,"ADBE_MissingFonts",{});}));
row("spell",safe(function(){return run(d0,"ADBE_SpellCheck",{});}));
row("pages",d0.pages.length);
for(var t=0;t<=7;t++){ (function(t){ row("pagecount-type",t,safe(function(){return run(d0,"ADBE_PageCount",{comparison_type:t,comparison_value:3,comparison_value_aux:5});})); })(t); }
for(var t=0;t<=7;t++){ (function(t){ row("bleed-type",t,safe(function(){return run(d0,"ADBE_BleedSlug",{bleed_comparison_type:t,bleed_t:9,bleed_b:9,bleed_l:9,bleed_r:9,bleed_t_aux:12,bleed_b_aux:12,bleed_l_aux:12,bleed_r_aux:12});})); })(t); }
for(var t=0;t<=5;t++){ (function(t){ row("blend-space",t,safe(function(){return run(d0,"ADBE_TransparencyBlending",{space:t});})); })(t); }
row("pagesize-ignore-orient",safe(function(){return run(d0,"ADBE_PageSizeOrientation",{width:841.89,height:595.276,ignore_orientation:true});}));
row("pagesize-swapped",safe(function(){return run(d0,"ADBE_PageSizeOrientation",{width:841.89,height:595.276,ignore_orientation:false});}));
row("blank-include-nonprinting",safe(function(){return run(d0,"ADBE_BlankPages",{ignore_master:false,ignore_nonprinting:false});}));
row("smalltext-trapsafe",safe(function(){return run(d0,"ADBE_SmallText",{minSize:4,minSize_trap_safe_only:true});}));
row("imageres",safe(function(){return run(d0,"ADBE_ImageResolution",{color_max_enabled:true});}));
row("textoverrides-ignore-kern",safe(function(){return run(d0,"ADBE_TextOverrides",{ignore_kerning_tracking_overrides:true});}));
row("textoverrides",safe(function(){return run(d0,"ADBE_TextOverrides",{});}));
row("interactive",safe(function(){return run(d0,"ADBE_InteractiveContent",{});}));
row("trim",safe(function(){return run(d0,"ADBE_BleedTrimHazard",{binding_enabled:true});}));
row("stroke",safe(function(){return run(d0,"ADBE_StrokeRequirements",{});}));
row("cmy",safe(function(){return run(d0,"ADBE_CMYPlates",{});}));
row("colorspace-all",safe(function(){return run(d0,"ADBE_Colorspace",{no_cmyk:true,no_gray:true,no_hsb:true,no_lab:true,no_rgb:true,no_spot:true});}));
row("xref",safe(function(){return run(d0,"ADBE_CrossReferences",{});}));
row("scaledgraphics",safe(function(){return run(d0,"ADBE_ScaledGraphics",{});}));
row("transparencyusage",safe(function(){return run(d0,"ADBE_TransparencyUsage",{});}));
row("hidden",safe(function(){return run(d0,"ADBE_HiddenPageItem",{});}));
row("overprint",safe(function(){return run(d0,"ADBE_Overprint",{});}));
row("registration",safe(function(){return run(d0,"ADBE_Registration",{});}));
row("span",safe(function(){return run(d0,"ADBE_SpanColumns",{});}));
row("condition",safe(function(){return run(d0,"ADBE_ConditionIndicators",{});}));
row("tracked",safe(function(){return run(d0,"ADBE_TrackedChange",{});}));
row("overset",safe(function(){return run(d0,"ADBE_OversetText",{});}));
row("scaledtype",safe(function(){return run(d0,"ADBE_ScaledType",{});}));
row("multipage",safe(function(){return run(d0,"ADBE_MultiPageSizes",{});}));
row("spot",safe(function(){return run(d0,"ADBE_SpotColorSetup",{lab_spots_enabled:true});}));
d0.close(SaveOptions.NO);
log.close(); return "done";
})();
