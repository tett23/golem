//@include "common.jsxinc"
(function(){
LOG=openw("l2-setup.tsv");
var d=app.documents.add(true); d.label="golem-live2";
d.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS; d.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
d.documentPreferences.facingPages=false; d.documentPreferences.pagesPerDocument=2;
var txt="overset overset overset overset overset overset overset overset overset overset";
function tf(pg,b,name){var t=pg.textFrames.add({geometricBounds:b,contents:txt}); t.name=name; return t;}
tf(d.pages[0],[50,50,60,100],"p1"); tf(d.pages[1],[50,50,60,100],"p2");
tf(d.pages[0],[50,-200,60,-150],"pasteboard");
var np=tf(d.pages[0],[100,50,110,100],"nonprinting"); np.nonprinting=true;
var lh=d.layers.add({name:"hidden"}); var h=tf(d.pages[0],[150,50,160,100],"hiddenlayer"); h.itemLayer=lh; lh.visible=false;
var lp=d.layers.add({name:"nonprintlayer"}); var q=tf(d.pages[0],[200,50,210,100],"nonprintlayer"); q.itemLayer=lp; lp.printable=false;
row("working",d.preflightOptions.preflightWorkingProfile.name||d.preflightOptions.preflightWorkingProfile);
LOG.close(); return "ok";})();
