var tests=[['CMYK のみ (Japan Color 2001 Coated) に変換',false],['CMYK のみ (Japan Color 2001 Coated) に変換',undefined],['新聞広告 (GWG 2012)',undefined]];
for (var i=0;i<tests.length;i++){
  try{ var P=Preflight.getProfileByName(tests[i][0]); OUT.push('#'+i+' '+tests[i][0]+' arg='+tests[i][1]+' hasFixups='+P.hasFixups+' hasChecks='+P.hasChecks);
    var R=(tests[i][1]===undefined)?D.preflight(P):D.preflight(P,tests[i][1]);
    OUT.push('  E='+R.numErrors+' W='+R.numWarnings+' I='+R.numInfos+' F='+R.numFixed+' NF='+R.numNotFixed+' dirty='+D.dirty);
    var x=R.report(); var m=x.match(/<fixups>[\s\S]*?<\/fixups>/); OUT.push('  '+(m?m[0].replace(/\s+/g,' '):'nofixups'));
  }catch(e){ OUT.push('  ERR '+e); }
}
