var o=[];
function keys(x){var a=[];try{for(var k in x){var v;try{v=x[k];}catch(e){v='ERR '+e;} a.push(k+'='+(typeof v=='function'?'fn':String(v).substring(0,80)));}}catch(e){a.push('ERR '+e)}; return a.join('; ');}
o.push('Preflight: '+keys(Preflight));
var n=Preflight.getNumLibraries();
for(var i=0;i<n;i++){var L=Preflight.getNthLibrary(i); o.push('LIB '+i+': '+keys(L));}
try{var D=Preflight.getDefaultLibrary(); o.push('DEFAULT: '+keys(D));}catch(e){o.push('DEFAULT ERR '+e)}
o.join('\n');
