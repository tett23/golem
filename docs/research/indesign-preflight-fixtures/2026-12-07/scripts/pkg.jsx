(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var d=app.open(File(out+"probe-triggers.indd"),false); var r;
try{ r=d.packageForPrint(Folder(out+"pkg"),true,true,true,false,true,true,true,true,false,"",true,"golem probe",false);}catch(e){r="error:"+e.message+" ("+e.number+")";}
d.close(SaveOptions.NO); return String(r);
})();
