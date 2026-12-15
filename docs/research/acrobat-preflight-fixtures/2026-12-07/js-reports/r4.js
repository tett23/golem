var names=['新聞広告 (GWG 2012)'];
for (var i=0;i<names.length;i++){ var P=Preflight.getProfileByName(names[i]); var R=D.preflight(P,true); OUT.push('=====PROFILE '+names[i]+' E='+R.numErrors+' W='+R.numWarnings+' I='+R.numInfos+' F='+R.numFixed+' NF='+R.numNotFixed); OUT.push(R.report()); }
