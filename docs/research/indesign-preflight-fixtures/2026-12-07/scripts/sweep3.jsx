(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"sweep3.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.message+" ("+e.number+")";}}
function flat(ag){var e=ag[2],s=[]; for(var i=0;i<e.length;i++){ var det=[]; for(var k=0;k<e[i][4].length;k++) det.push(e[i][4][k][0]+"="+e[i][4][k][1]); s.push(e[i][0]+":"+e[i][1]+(e[i][2]?"@p"+e[i][2]:"")+(det.length?" {"+det.join(" | ")+"}":""));} return s.join(" ;; ").replace(/[\r\n\t]+/g," / ");}
function run(d,ruleId,data){var o=app.preflightProfiles.itemByName("golem-sweep"); if(o.isValid)o.remove(); var p=app.preflightProfiles.add({name:"golem-sweep"}); try{ var r=p.preflightProfileRules.add(ruleId); r.flag=PreflightRuleFlag.RETURN_AS_ERROR; for(var k in data){ r.ruleDataObjects.itemByName(k).dataValue=data[k]; } var pp=app.preflightProcesses.add(d,p); pp.waitForProcess(); var s=flat(pp.aggregatedResults); pp.remove(); return s;} finally {p.remove();}}
var ds=app.documents.everyItem().getElements(); for(var i=0;i<ds.length;i++) if(!ds[i].saved && ds[i].windows.length==0){row("cleanup",ds[i].name); ds[i].close(SaveOptions.NO);}
var d=app.documents.add(false);
d.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS; d.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
d.documentPreferences.documentBleedUniformSize=true; d.documentPreferences.documentBleedTopOffset=10.5;
try{d.documentPreferences.documentSlugUniformSize=true; d.documentPreferences.slugTopOffset=10.5;}catch(e){row("slug-set",e.message);}
row("doc-bleed",d.documentPreferences.documentBleedTopOffset,d.documentPreferences.documentBleedInsideOrLeftOffset);
for(var t=1;t<=4;t++){(function(t){row("bleed-type-10.5",t,safe(function(){return run(d,"ADBE_BleedSlug",{bleed_comparison_type:t,bleed_t:9,bleed_b:9,bleed_l:9,bleed_r:9,bleed_t_aux:10,bleed_b_aux:10,bleed_l_aux:10,bleed_r_aux:10,slug_enabled:true,slug_comparison_type:t,slug_t:9,slug_b:9,slug_l:9,slug_r:9,slug_t_aux:10,slug_b_aux:10,slug_l_aux:10,slug_r_aux:10});}));})(t);}
for(var t=1;t<=4;t++){(function(t){row("bleed-type-10.5-aux12",t,safe(function(){return run(d,"ADBE_BleedSlug",{bleed_comparison_type:t,bleed_t:9,bleed_b:9,bleed_l:9,bleed_r:9,bleed_t_aux:12,bleed_b_aux:12,bleed_l_aux:12,bleed_r_aux:12});}));})(t);}
row("pages",d.pages.length);
row("pagecount-5-range-3-5",safe(function(){return run(d,"ADBE_PageCount",{comparison_type:5,comparison_value:3,comparison_value_aux:5});}));
row("pagecount-2-atleast-3",safe(function(){return run(d,"ADBE_PageCount",{comparison_type:2,comparison_value:3});}));
row("pagecount-default",safe(function(){return run(d,"ADBE_PageCount",{});}));
d.transparencyPreferences.blendingSpace=BlendingSpace.CMYK;
for(var t=0;t<=5;t++){(function(t){row("blend-cmyk",t,safe(function(){return run(d,"ADBE_TransparencyBlending",{space:t});}));})(t);}
// scope options
var L2=d.layers.add({name:"hiddenlayer"}); 
function overset(pg,b,props){var f=pg.textFrames.add({geometricBounds:b,contents:"overset overset overset overset overset overset overset overset overset"}); for(var k in props) f[k]=props[k]; return f;}
overset(d.pages[0],[20,20,30,60],{});
overset(d.pages[0],[20,-200,30,-160],{});
overset(d.pages[0],[60,20,70,60],{nonprinting:true});
overset(d.pages[0],[100,20,110,60],{itemLayer:L2}); L2.visible=false;
var L3=d.layers.add({name:"nonprintinglayer"}); overset(d.pages[0],[140,20,150,60],{itemLayer:L3}); L3.printable=false;
var po=d.preflightOptions;
function cnt(){return safe(function(){return run(d,"ADBE_OversetText",{});});}
row("scope-default",String(po.preflightWhichLayers),po.preflightIncludeObjectsOnPasteboard,po.preflightIncludeNonprintingObjects,cnt());
po.preflightIncludeObjectsOnPasteboard=true; row("scope-pasteboard",cnt()); po.preflightIncludeObjectsOnPasteboard=false;
po.preflightIncludeNonprintingObjects=true; row("scope-nonprinting",cnt()); po.preflightIncludeNonprintingObjects=false;
po.preflightWhichLayers=PreflightLayerOptions.PREFLIGHT_VISIBLE_LAYERS; row("scope-visible",cnt());
po.preflightWhichLayers=PreflightLayerOptions.PREFLIGHT_ALL_LAYERS; row("scope-all",cnt());
d.pages.add(); overset(d.pages[1],[20,20,30,60],{}); po.preflightWhichLayers=PreflightLayerOptions.PREFLIGHT_VISIBLE_PRINTABLE_LAYERS;
row("scope-2pages-all",cnt()); po.preflightScope="2"; row("scope-range-2",String(po.preflightScope),cnt()); po.preflightScope="1"; row("scope-range-1",cnt()); po.preflightScope=PreflightScopeOptions.PREFLIGHT_ALL_PAGES;
d.close(SaveOptions.NO);
row("profiles-left",app.preflightProfiles.length);
log.close(); return "done";
})();
