(function(){var d=null; for(var i=0;i<app.documents.length;i++) if(app.documents[i].label=="golem-live") d=app.documents[i];
var po=d.preflightOptions; var m=arguments[0];
if(m=="wide"){po.preflightIncludeObjectsOnPasteboard=true; po.preflightIncludeNonprintingObjects=true; po.preflightWhichLayers=PreflightLayerOptions.PREFLIGHT_ALL_LAYERS;}
if(m=="page1"){po.preflightIncludeObjectsOnPasteboard=false; po.preflightIncludeNonprintingObjects=false; po.preflightWhichLayers=PreflightLayerOptions.PREFLIGHT_VISIBLE_PRINTABLE_LAYERS; po.preflightScope="1";}
return m;})();
