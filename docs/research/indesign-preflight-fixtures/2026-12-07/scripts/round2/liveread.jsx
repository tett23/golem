//@include "common.jsxinc"
(function(){
var tag=(typeof arguments!="undefined"&&arguments.length)?arguments[0]:"x";
var f=File(S+"live-read.tsv"); f.encoding="UTF-8"; f.lineFeed="Unix"; f.open("a"); LOG=f;
var d=null; for(var i=0;i<app.documents.length;i++) if(app.documents[i].label=="golem-live") d=app.documents[i];
var po=d.preflightOptions; row(tag,"opts","scope="+po.preflightScope+" layers="+po.preflightWhichLayers+" pb="+po.preflightIncludeObjectsOnPasteboard+" np="+po.preflightIncludeNonprintingObjects);
var ps=app.preflightProcesses;
for(var i=0;i<ps.length;i++){var p=ps[i]; var t; try{t=p.targetObject.label;}catch(e){t="?";} if(t!="golem-live") continue;
 var pn; try{pn=p.appliedProfile.name;}catch(e){pn="ERR "+e.number;}
 row(tag,"process",pn,String(p.description).split("\n")[0]);
 try{var e=p.aggregatedResults[2]; for(var k=0;k<e.length;k++){var det=[]; var dd=e[k][4]; for(var j=0;j<dd.length;j++) det.push(dd[j][0]+"="+dd[j][1]); row(tag,"r",e[k][0],e[k][1],e[k][2],det.join(" | "));}}catch(e){row(tag,"results-error",e.message+" ("+e.number+")");}
}
f.close(); return "ok";
})();
