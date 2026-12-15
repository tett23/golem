var o=[]; var orig=Preflight.getDefaultLibrary(); var origName=orig.name;
try {
 for (var i=0;i<Preflight.getNumLibraries();i++){ var L=Preflight.getNthLibrary(i); Preflight.setDefaultLibrary(L);
   var n=Preflight.getNumProfiles(); var names=[]; for (var j=0;j<n;j++){ var p=Preflight.getNthProfile(j); names.push(p.name+'|'+(p.hasChecks?1:0)+(p.hasFixups?1:0)); }
   o.push('LIB\t'+i+'\t'+L.name+'\t'+n+'\t'+names.join('\u0001')); }
} finally { Preflight.setDefaultLibrary(Preflight.getLibraryByName(origName)); o.push('RESTORED\t'+Preflight.getDefaultLibrary().name); }
o.join('\n');
