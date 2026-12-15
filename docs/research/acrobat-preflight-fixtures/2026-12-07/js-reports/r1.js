OUT.push('doc='+D.path+' pages='+D.numPages);
var P=Preflight.getProfileByName('埋め込まれていないフォントを使用しているテキストを一覧表示');
OUT.push('profile='+(P?P.name:'null'));
var R=D.preflight(P,true);
var ks=[]; for(var k in R){ks.push(k+'='+(typeof R[k]=='function'?'fn':R[k]));} OUT.push('R: '+ks.join('; '));
var rep=R.report(); OUT.push('report typeof='+typeof rep+' val='+String(rep).substring(0,300));
