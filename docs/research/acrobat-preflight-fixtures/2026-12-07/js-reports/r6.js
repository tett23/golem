OUT.push('preflight.length='+D.preflight.length);
try{ OUT.push('src='+String(D.preflight).substring(0,200)); }catch(e){OUT.push('srcERR '+e);}
var P=Preflight.getProfileByName('新聞広告 (GWG 2012)');
OUT.push('P.hasFixups='+P.hasFixups);
var R=D.preflight(P,false); OUT.push('=====FALSE E='+R.numErrors+' W='+R.numWarnings+' I='+R.numInfos+' F='+R.numFixed+' NF='+R.numNotFixed); OUT.push(R.report());
var R2=D.preflight(P,true); OUT.push('=====TRUE-after E='+R2.numErrors+' W='+R2.numWarnings+' I='+R2.numInfos+' F='+R2.numFixed+' NF='+R2.numNotFixed);
OUT.push('dirty='+D.dirty);
