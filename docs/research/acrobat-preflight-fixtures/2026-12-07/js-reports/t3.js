var o=[];
function keys(x){var a=[];try{for(var k in x){var v;try{v=x[k];}catch(e){v='ERR '+e;} a.push(k+'='+(typeof v=='function'?'fn':String(v).substring(0,70)));}}catch(e){a.push('ERR '+e)}; return a.join('; ');}
var M=['getNumChecks','getNthCheck','getNumFixups','getNthFixup','createSummary','createDroplet','exportProfile','importProfile','createReport','createXMLV2Report','createInventory','insertResultComments','embedPreflightAuditTrail','preflightWithRange','exportLibrary','importLibrary','createLibrary','createProfile','createProfileFromPackage','severity'];
var P=Preflight.getNthProfile(0); o.push('P0: '+keys(P));
o.push('P methods: '+M.map(function(m){return m+'='+typeof P[m];}).join(','));
var L=Preflight.getDefaultLibrary();
o.push('L methods: '+M.map(function(m){return m+'='+typeof L[m];}).join(','));
o.push('Preflight methods: '+M.map(function(m){return m+'='+typeof Preflight[m];}).join(','));
o.push('app.preflight? '+typeof app.preflight);
var names=[]; for (var i=0;i<Preflight.getNumProfiles();i++){var p=Preflight.getNthProfile(i); names.push(p.name);} o.push('N='+names.length+' first5='+names.slice(0,5).join(' | ')+' last3='+names.slice(-3).join(' | '));
o.join('\n');
