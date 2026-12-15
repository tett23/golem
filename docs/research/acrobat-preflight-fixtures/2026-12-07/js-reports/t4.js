var o=[];
function keys(x){var a=[];try{for(var k in x){var v;try{v=x[k];}catch(e){v='ERR '+e;} a.push(k+'='+(typeof v=='function'?'fn':String(v).substring(0,70)));}}catch(e){a.push('ERR '+e)}; return a.join('; ');}
o.push('typeof PreflightFeat='+typeof PreflightFeat);
try{o.push('PF keys: '+keys(PreflightFeat));}catch(e){o.push('PF ERR '+e)}
var M=['versionMajor','versionMinor','versionFix','versionBuild','versionBuildString','createXMLV2Report','preflightWithRange','createReport','createSummary','createInventory','insertResultComments','createDroplet','createProfile','exportProfile','importProfile','getNumChecks','createLibrary','exportLibrary','importLibrary','getPreflightAuditTrail'];
try{o.push('PF members: '+M.map(function(m){var v; try{v=PreflightFeat[m]}catch(e){v='ERR'}; return m+'='+(typeof v=='function'?'fn':v);}).join(', '));}catch(e){o.push('ERR2 '+e)}
o.push('typeof PreflightDroplet='+typeof PreflightDroplet+' PreflightCheck='+typeof PreflightCheck+' PreflightAuditTrail='+typeof PreflightAuditTrail);
var gl=[]; for (var k in this){ if(/reflight/i.test(k)) gl.push(k);} o.push('globals: '+gl.join(','));
o.join('\n');
