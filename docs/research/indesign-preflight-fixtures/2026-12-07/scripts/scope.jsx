(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"scope.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.message+" ("+e.number+")";}}
var basic=app.preflightProfiles.item(0);
function cnt(d){var pp=app.preflightProcesses.add(d,basic); pp.waitForProcess(); var e=pp.aggregatedResults[2], n=[]; for(var i=0;i<e.length;i++) if(e[i][0]==3) n.push((e[i][2]||"pb")); pp.remove(); return e.length?("n="+n.length+" pages="+n.join(",")):"n=0";}
var d=app.documents.add(false);
d.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS; d.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
var L1=d.layers[0];
function overset(pg,b,layer){var f=pg.textFrames.add(layer,LocationOptions.UNKNOWN,{geometricBounds:b,contents:"overset overset overset overset overset overset overset overset overset"}); return f;}
overset(d.pages[0],[20,20,30,60],L1);
row("base",cnt(d));
var pb=overset(d.pages[0],[20,-200,30,-160],L1); row("pasteboard-item-parentPage",String(pb.parentPage));
var np=overset(d.pages[0],[60,20,70,60],L1); np.nonprinting=true;
var L2=d.layers.add({name:"hidden"}); overset(d.pages[0],[100,20,110,60],L2); L2.visible=false;
var L3=d.layers.add({name:"nonprintinglayer"}); overset(d.pages[0],[140,20,150,60],L3); L3.printable=false;
d.pages.add(); overset(d.pages[1],[20,20,30,60],L1);
var targets=[["doc",d.preflightOptions],["app",app.preflightOptions]];
for(var t=0;t<targets.length;t++){ var po=targets[t][1], nm=targets[t][0];
 var save=[po.preflightWhichLayers,po.preflightIncludeObjectsOnPasteboard,po.preflightIncludeNonprintingObjects];
 row(nm,"default",cnt(d));
 po.preflightIncludeObjectsOnPasteboard=true; row(nm,"pasteboard",cnt(d)); po.preflightIncludeObjectsOnPasteboard=false;
 po.preflightIncludeNonprintingObjects=true; row(nm,"nonprinting",cnt(d)); po.preflightIncludeNonprintingObjects=false;
 po.preflightWhichLayers=PreflightLayerOptions.PREFLIGHT_VISIBLE_LAYERS; row(nm,"visible-layers",cnt(d));
 po.preflightWhichLayers=PreflightLayerOptions.PREFLIGHT_ALL_LAYERS; row(nm,"all-layers",cnt(d));
 po.preflightWhichLayers=save[0];
}
d.preflightOptions.preflightScope="2"; row("doc","scope=2",cnt(d)); d.preflightOptions.preflightScope="1"; row("doc","scope=1",cnt(d)); d.preflightOptions.preflightScope=PreflightScopeOptions.PREFLIGHT_ALL_PAGES;
row("app-scope-read",safe(function(){return String(app.preflightOptions.preflightScope);}));
d.close(SaveOptions.NO);
log.close(); return "done";
})();
