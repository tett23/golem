(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"misc.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
function row(){log.writeln([].slice.call(arguments).join("\t"));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.message+" ("+e.number+")";}}
function clean(s){return String(s).replace(/[\t\r\n]+/g," ");}
function val(o,n){return clean(safe(function(){var v=o[n]; if(v===null||v===undefined)return String(v); if(v instanceof Array)return "["+v.join(",")+"]"; if(typeof v=="object"&&v.constructor&&v.constructor.name!="Enumerator"){ return v.name!==undefined?("obj:"+v.name):("obj:"+v.constructor.name);} return v;}));}
function props(label,o){var p=o.reflect.properties; for(var i=0;i<p.length;i++){var n=p[i].name; if(/^(__proto__|parent|properties|isValid|events|eventListeners|index|id|label)$/.test(n))continue; row(label,n,val(o,n));}}
function enumer(n){var E=$.global[n]; if(!E){row("enum",n,"missing");return;} var p=E.reflect.properties; for(var i=0;i<p.length;i++){var k=p[i].name; if(/^(__proto__|prototype|length|name|arity|arguments)$/.test(k))continue; row("enum",n,k,String(E[k].valueOf? E[k].valueOf():E[k]));}}
var en=["PDFXStandards","FontStatus","FontTypes","LinkStatus","InkTypes","BlendingSpace","FlattenerLevel","PDFXCompatibility","AcrobatCompatibility","PDFColorSpace","ProofingType","ScreenModeOptions","ColorSpace","ColorModel"];
for(var i=0;i<en.length;i++)enumer(en[i]);
var ps=app.pdfExportPresets.everyItem().getElements();
for(var i=0;i<ps.length;i++){ var pr=ps[i]; row("pdfpreset",pr.name,val(pr,"pdfXProfile"),val(pr,"standardsCompliance"),val(pr,"acrobatCompatibility"),val(pr,"pdfColorSpace"),val(pr,"pdfDestinationProfile"),val(pr,"pdfMarkType"),val(pr,"useDocumentBleedWithPDF"),val(pr,"includeICCProfiles"),val(pr,"colorBitmapSampling"),val(pr,"colorBitmapSamplingDPI"),val(pr,"thresholdToCompressColor"),val(pr,"subsetFontsBelow"),val(pr,"appliedFlattenerPreset")); }
props("PDFExportPresetProps",ps[0]);
var fp=app.flattenerPresets.everyItem().getElements(); for(var i=0;i<fp.length;i++){ var p=fp[i]; row("flattener",p.name,val(p,"rasterVectorBalance"),val(p,"rasterResolution"),val(p,"gradientAndMeshResolution"),val(p,"convertAllTextToOutlines"),val(p,"convertAllStrokesToOutlines"),val(p,"clipComplexRegions"));}
props("FlattenerPresetProps",fp[0]);
var d=app.open(File(out+"probe-triggers.indd"),false);
var ink=d.inks.everyItem().getElements(); for(var i=0;i<ink.length;i++){var k=ink[i]; row("ink",k.name,val(k,"inkType"),val(k,"isProcessInk"),val(k,"neutralDensity"),val(k,"trapSequence"),val(k,"aliasInkName"),val(k,"convertToProcess"),val(k,"printInk"),val(k,"frequency"),val(k,"angle"));}
props("InkProps",ink[0]);
row("docInkProps",val(d,"inkLimit"));
var fonts=d.fonts.everyItem().getElements(); for(var i=0;i<fonts.length;i++){var f=fonts[i]; row("font",f.name,val(f,"status"),val(f,"fontType"),val(f,"writingScript"),val(f,"allowPDFEmbedding"),val(f,"allowOutlines"),val(f,"allowEditableEmbedding"),val(f,"restrictedPrinting"),val(f,"location"),val(f,"version"));}
var links=d.links.everyItem().getElements(); for(var i=0;i<links.length;i++){var l=links[i]; row("link",l.name,val(l,"status"),val(l,"linkType"),val(l,"filePath"),val(l,"size"),val(l,"needed"),val(l,"edited"),val(l,"linkResourceFormat"));}
props("LinkProps",links[0]);
// layout window / separation preview props
var lw=d.layoutWindows; row("layoutWindows",lw.length);
var tp=d.reflect.properties; for(var i=0;i<tp.length;i++) if(/separ|overprint|ink|flatten|transparen|print/i.test(tp[i].name)) row("docprop",tp[i].name,val(d,tp[i].name));
var ap=app.reflect.properties; for(var i=0;i<ap.length;i++) if(/separ|overprint|flatten|print/i.test(ap[i].name)) row("appprop",ap[i].name);
row("separationPreview",safe(function(){props("SeparationPreviewProps",d.separationPreview?d.separationPreview:null);return "x";}));
// package
row("package",safe(function(){return d.packageForPrint(Folder(out+"pkg"),true,true,true,true,true,true,true,false,false,"",true,"golem probe","",false);}));
d.close(SaveOptions.NO);
log.close(); return "done";
})();
