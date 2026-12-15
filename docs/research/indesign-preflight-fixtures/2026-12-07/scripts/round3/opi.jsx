//@include "common3.jsxinc"
// Round 3: the OPI step split out of round2/placed.jsx. NOT RUN.
// In round 2, placing the hand-written OPI EPS left InDesign at 100% CPU inside EPS Page Item / AdobeMPS.
// Run this alone, after everything else, and only when a hang can be recovered (force quit allowed).
(function(){
LOGNAME="opi-log.tsv"; RESULTS="opi-results.tsv";
var IN=S+"in/";
var uil=app.scriptPreferences.userInteractionLevel;
app.scriptPreferences.userInteractionLevel=UserInteractionLevels.NEVER_INTERACT;
var d=null, prof=null;
try{
 d=app.documents.add(false);
 prof=mkprof("golem-probe-opi",["ADBE_OPI"]);
 step("baseline-preflight",function(){return runp("baseline",d,prof);});
 step("place-opi-eps",function(){var r=d.pages[0].rectangles.add({geometricBounds:[50,50,150,150]}); r.place(File(IN+"opi.eps")); var g=r.graphics[0]; var s=g.constructor.name; try{s+=" | opi="+g.opiImageLink;}catch(e){} return s;});
 step("opi-preflight",function(){return runp("opi",d,prof);});
}catch(e){row("fatal",e.message+" ("+e.number+") line "+e.line);}
finally{
 if(d&&d.isValid) d.close(SaveOptions.NO);
 if(prof&&prof.isValid) prof.remove();
 app.scriptPreferences.userInteractionLevel=uil;
}
return "done";
})();
