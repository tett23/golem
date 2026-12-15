(function(){
var root=File($.fileName).parent.fsName+"/", log=File(root+"dom.tsv"), d;
log.encoding="UTF-8";log.open("w");
function row(a){log.writeln(a.join("\t"));}
try {
 d=app.documents.add(false);
 d.documentPreferences.facingPages=false;
 d.documentPreferences.pageWidth="270pt"; d.documentPreferences.pageHeight="128pt";
 d.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS;
 d.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
 d.viewPreferences.textSizeMeasurementUnits=MeasurementUnits.POINTS;
 var fonts=app.fonts.everyItem().getElements(), font;
 for(var i=0;i<fonts.length;i++) if(fonts[i].postscriptName==="KozMinPr6N-Regular"){font=fonts[i];break;}
 row(["version",app.version,font.postscriptName,font.version,font.location]);
 var languageNames=["ポルトガル語 : 新正書法","ポルトガル語 : ブラジル","英語 : 米国"];
 var ids=["pt-PT","pt-BR","en-US"];
 var cases=[["ex","ex-alferes",[20,24,32,39,110]],["seren","serená-los-emos",[36,43,47,52,55,65,110]],["vice","vice-almirante",[24,29,36,39,43,47,52,55,110]]];
 var variant=["ascii","nb","shy"], sep=["-","\u2011","\u00AD"], n=0;
 function frame(page,w,word,p){
   var f=page.textFrames.add(); f.geometricBounds=[40,50,118,50+w]; f.textFramePreferences.insetSpacing=0;
   var s=f.parentStory; s.contents=word;
   if(s.contents!==word) throw Error("Input changed "+word+" "+s.contents);
   s.paragraphs[0].applyParagraphStyle(p,true); s.recompose(); return f;
 }
 for(var l=0;l<ids.length;l++){
   var langs=app.languagesWithVendors.everyItem().getElements(), language=null; for(var a=0;a<langs.length;a++) if(langs[a].name===languageNames[l]) language=langs[a]; if(!language) throw Error(languageNames[l]);
   var p=d.paragraphStyles.add({name:ids[l],appliedFont:font,fontStyle:font.fontStyleName,pointSize:"10 pt",leading:"13 pt",appliedLanguage:language,justification:Justification.LEFT_ALIGN,hyphenation:true,hyphenateWordsLongerThan:4,hyphenateAfterFirst:2,hyphenateBeforeLast:2,hyphenateLadderLimit:0,hyphenateLastWord:true});
   p.composer="$ID/HL Composer";
   p.hyphenateBeforeLast=3; row(["style",ids[l],language.name,language.hyphenationVendor,p.composer,p.hyphenationZone]);
   if(l===0){
    var f=frame(d.pages[0],110,"語語",p), ip=f.lines[0].insertionPoints;
    row(["calibration",ip[1].horizontalOffset-ip[0].horizontalOffset,ip[2].horizontalOffset-ip[1].horizontalOffset]); f.remove();
    row(["page","language","word","variant","width","overset","dom_lines"]);
   }
   for(var c=0;c<cases.length;c++) for(var v=0;v<variant.length;v++) for(var q=0;q<cases[c][2].length;q++){
     var w=cases[c][2][q];
     if(v!==0 && q!==0 && w!==110) continue;
     var page=n===0?d.pages[0]:d.pages.add(LocationOptions.AT_END);
     var f=frame(page,w,cases[c][1].replace(/-/g,sep[v]),p), lines=[];
     for(var k=0;k<f.lines.length;k++) lines.push(f.lines[k].contents);
     row([++n,ids[l],cases[c][0],variant[v],w,f.overflows,lines.join("|")]);
   }
 }
 d.exportFile(ExportFormat.PDF_TYPE,File(root+"compare.pdf"),false);
} catch(e) { row(["error",e.line,e.number,e.message]); }
finally { if(d&&d.isValid) d.close(SaveOptions.NO); log.close(); }
})();
