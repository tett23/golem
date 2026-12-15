var o=[];
function keys(x){var a=[];try{for(var k in x){var v;try{v=x[k];}catch(e){v='ERR '+e;} a.push(k+'='+(typeof v=='function'?'fn':String(v).substring(0,60)));}}catch(e){a.push('ERR '+e)}; return a.join('; ');}
function tryf(lbl,f){try{return lbl+': '+f();}catch(e){return lbl+' ERR '+e;}}
o.push(tryf('Preflight.getNumProfiles',function(){return Preflight.getNumProfiles();}));
var L=Preflight.getNthLibrary(1);
o.push(tryf('L.getNumProfiles',function(){return L.getNumProfiles();}));
o.push(tryf('L.getNumChecks',function(){return L.getNumChecks();}));
o.push(tryf('L.getNumFixups',function(){return L.getNumFixups();}));
var P=null; try{P=L.getNthProfile(0); o.push('P0: '+keys(P));}catch(e){o.push('P ERR '+e)}
if(P){o.push(tryf('P.getNumChecks',function(){return P.getNumChecks();}));
 try{var C=P.getNthCheck(0); o.push('C0: '+keys(C));}catch(e){o.push('C ERR '+e)}
 o.push(tryf('P.getNumFixups',function(){return P.getNumFixups();}));
 try{var F=P.getNthFixup(0); o.push('F0: '+keys(F));}catch(e){o.push('F ERR '+e)}}
try{var C2=L.getNthCheck(0); o.push('LC0: '+keys(C2));}catch(e){o.push('LC ERR '+e)}
o.push('Lib methods probe: '+['exportLibrary','importProfile','exportProfile','createProfile','createProfileFromPackage','getProfileByName'].map(function(m){return m+'='+typeof L[m];}).join(','));
o.push('Pre methods: '+['createLibrary','importLibrary','createSummary','createReport','createInventory'].map(function(m){return m+'='+typeof Preflight[m];}).join(','));
o.join('\n');
