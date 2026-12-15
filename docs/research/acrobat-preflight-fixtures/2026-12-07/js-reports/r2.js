var names=['関連する印刷縦横比を一覧表示','埋め込まれていないフォントを使用しているテキストを一覧表示','新聞広告 (GWG 2012)','デジタルプリンティング (カラー)'];
for (var i=0;i<names.length;i++){ var P=Preflight.getProfileByName(names[i]); if(!P){OUT.push('NOPROFILE '+names[i]); continue;}
 var R=D.preflight(P,true); OUT.push('=====PROFILE '+names[i]+' E='+R.numErrors+' W='+R.numWarnings+' I='+R.numInfos); OUT.push(R.report()); }
