(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"rules.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.message;}}
function clean(s){return String(s).replace(/[\t\r\n]/g," ");}
function ser(v){ if(v===null||v===undefined) return String(v); if(v instanceof Array){var a=[];for(var i=0;i<v.length;i++)a.push(ser(v[i]));return "["+a.join(",")+"]";} if(typeof v==="object"&&v.hasOwnProperty&&v.dataType!==undefined){return "{"+v.name+":"+v.dataType+"="+ser(v.dataValue)+"}";} return clean(v);}
var rs=app.preflightRules; row("count",rs.length);
var r0=rs.item(0); var p=r0.reflect.properties; for(var i=0;i<p.length;i++) row("reflect","PreflightRule","property",p[i].name,clean(safe(function(){return p[i].dataType;})));
var m=r0.reflect.methods; for(var i=0;i<m.length;i++) row("reflect","PreflightRule","method",m[i].name);
var all=rs.everyItem().getElements();
for(var i=0;i<all.length;i++){var r=all[i]; var vals=[]; for(var k=0;k<p.length;k++){var n=p[k].name; if(/^(__proto__|parent|properties|isValid|eventListeners|events|ruleDataObjects)$/.test(n))continue; vals.push(n+"="+clean(safe(function(){var v=r[n]; return (v instanceof Array)?v.join("|"):v;})));}
 row("rule",i,vals.join(" ; "));
 var ds=safe(function(){return r.ruleDataObjects.everyItem().getElements();}); if(typeof ds=="string"){row("ruledata",r.id||i,ds);continue;}
 for(var j=0;j<ds.length;j++) row("ruledata",safe(function(){return r.id;}),ds[j].name,String(ds[j].dataType),ser(safe(function(){return ds[j].dataValue;})));}
// digpub profile
var dp=app.preflightProfiles.item(1); row("profile2",dp.name,clean(dp.description));
var rr=dp.preflightProfileRules.everyItem().getElements(); for(var j=0;j<rr.length;j++){row("p2rule",rr[j].id,String(rr[j].flag)); var ds=rr[j].ruleDataObjects.everyItem().getElements(); for(var k=0;k<ds.length;k++) row("p2data",rr[j].id,ds[k].name,String(ds[k].dataType),ser(ds[k].dataValue));}
// basic flags and data
var b=app.preflightProfiles.item(0); var rr=b.preflightProfileRules.everyItem().getElements(); for(var j=0;j<rr.length;j++){row("p1rule",rr[j].id,String(rr[j].flag)); var ds=rr[j].ruleDataObjects.everyItem().getElements(); for(var k=0;k<ds.length;k++) row("p1data",rr[j].id,ds[k].name,String(ds[k].dataType),ser(ds[k].dataValue));}
log.close(); return "done";
})();
