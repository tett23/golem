(function(){
var root=File($.fileName).parent.fsName+"/", f=File(root+"dom.tsv"), doc;
f.encoding="UTF-8"; f.open("w");
function row(){f.writeln([].slice.call(arguments).join("\t"));}
function cut(lines){
 var out=[], adv=[];
 for(var i=0;i<lines.length;i++){
   var line=lines[i]; out.push(line.contents);
   adv.push(Math.round(1000*(line.insertionPoints[-1].horizontalOffset-line.insertionPoints[0].horizontalOffset))/1000);
 }
 return [out.join("|"),adv.join(",")];
}
try{
 var font,lang,fs=app.fonts.everyItem().getElements(), ls=app.languagesWithVendors.everyItem().getElements();
 for(var i=0;i<fs.length;i++)if(fs[i].postscriptName==="CourierNewPSMT"){font=fs[i];break;}
 for(var i=0;i<ls.length;i++){
   if(/french|français|フランス/i.test(ls[i].name))row("available-language",ls[i].name,ls[i].hyphenationVendor);
   if(/^(French|Français|フランス語)$/i.test(ls[i].name))lang=ls[i];
 }
 if(!font||!lang)throw Error("French or CourierNewPSMT unavailable");
 row("version",app.version);row("selected",font.postscriptName,font.version,font.location,lang.name,lang.hyphenationVendor);
 doc=app.documents.add(false);
 doc.documentPreferences.facingPages=false;
 doc.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS;
 doc.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
 doc.viewPreferences.textSizeMeasurementUnits=MeasurementUnits.POINTS;
 var composers=["$ID/HL Composer","$ID/HL Single"],styles=[];
 for(var i=0;i<composers.length;i++){
   var p=doc.paragraphStyles.add({name:"French "+i,appliedFont:font,fontStyle:font.fontStyleName,pointSize:"10 pt",leading:"13 pt",appliedLanguage:lang,justification:Justification.LEFT_ALIGN,hyphenation:true,hyphenateWordsLongerThan:4,hyphenateAfterFirst:2,hyphenateBeforeLast:2,hyphenateLadderLimit:0,hyphenateCapitalizedWords:true,hyphenateLastWord:true,hyphenateAcrossColumns:true});
   p.composer=composers[i];styles.push(p);
   row("style",composers[i],p.composer,p.hyphenation,p.hyphenateAfterFirst,p.hyphenateBeforeLast,p.hyphenateLastWord,p.hyphenationZone);
 }
 function add(page,w,words,p){
   var frame=page.textFrames.add({geometricBounds:[40,50,155,50+w]});
   frame.textFramePreferences.insetSpacing=0;
   var story=frame.parentStory;story.contents=words;
   if(story.contents!==words)throw Error("input changed");
   story.paragraphs[0].applyParagraphStyle(p,true);story.recompose();
   return frame;
 }
 var frame=add(doc.pages[0],90,"Son pr\u00e9sident",styles[0]), points=frame.lines[0].insertionPoints;
 row("calibration",points[1].horizontalOffset-points[0].horizontalOffset,points[4].horizontalOffset-points[0].horizontalOffset,points[5].horizontalOffset-points[4].horizontalOffset);
 frame.remove();
 var widths=[47,53,56,59,61,63,69,79], data=[["noun","Son pr\u00e9sident"],["verb","Ils pr\u00e9sident"],["noun-shy","Son pr\u00e9si\u00addent"],["noun-both","Son pr\u00e9\u00adsi\u00addent"],["verb-shy","Ils pr\u00e9\u00adsident"]];
 row("page","composer","sample","width_pt","actual_width","frame_overset","story_overset","DOM_lines","line_advances","actual_font","actual_lang","actual_size");
 var n=0;
 for(var a=0;a<styles.length;a++)for(var w=0;w<widths.length;w++)for(var s=0;s<data.length;s++){
   var page=n===0?doc.pages[0]:doc.pages.add(LocationOptions.AT_END);n++;
   var frame=add(page,widths[w],data[s][1],styles[a]), story=frame.parentStory, lines=cut(frame.lines), b=frame.geometricBounds, c=story.characters[0];
   row(n,story.paragraphs[0].composer,data[s][0],widths[w],b[3]-b[1],frame.overflows,story.overflows,lines[0],lines[1],c.appliedFont.postscriptName,c.appliedLanguage.name,c.pointSize);
 }
 doc.exportFile(ExportFormat.PDF_TYPE,File(root+"president.pdf"),false);
}catch(e){row("error",e.line,e.number,e.message);}
finally{f.close();if(doc&&doc.isValid)doc.close(SaveOptions.NO);}
})();
