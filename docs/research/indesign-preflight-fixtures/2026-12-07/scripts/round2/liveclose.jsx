//@include "common.jsxinc"
(function(){
var f=File(S+"live-read.tsv"); f.encoding="UTF-8"; f.lineFeed="Unix"; f.open("a"); LOG=f;
var d=null; for(var i=0;i<app.documents.length;i++) if(app.documents[i].label=="golem-live") d=app.documents[i];
var prof=app.preflightProfiles.itemByName("golem-probe-live");
step("explicit",function(){return runp(d,prof).join(" ;; ");});
d.close(SaveOptions.NO); prof.remove();
row("final","profiles",app.preflightProfiles.length,"working",app.preflightOptions.preflightWorkingProfile.name,"spell",app.spellPreferences.dynamicSpellCheck,"docs",app.documents.length);
f.close(); return "closed";})();
