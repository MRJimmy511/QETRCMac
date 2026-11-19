import AppKit
import PDFKit
import CoreGraphics
let directory=URL(fileURLWithPath:CommandLine.arguments[1])
let evidence=URL(fileURLWithPath:CommandLine.arguments[2])
var results:[[String:Any]]=[]
for (name,width,height,x,y) in [("scrolled",558.0,594.5,787.5,2800.0),("resized",658.0,642.5,787.5,2800.0)] {
 let stem="round07-native-"+name+"-final"
 guard let document=CGPDFDocument(directory.appendingPathComponent(stem+".pdf") as CFURL),document.numberOfPages==1,let page=document.page(at:1) else {fatalError("Actual single-page PDF missing")}
 let box=page.getBoxRect(.mediaBox)
 guard abs(box.width-width)<0.01,abs(box.height-height)<0.01 else {fatalError("Wrong actual crop extent")}
 var resources:CGPDFDictionaryRef?,objects:CGPDFDictionaryRef?,fonts:CGPDFDictionaryRef?
 guard CGPDFDictionaryGetDictionary(page.dictionary!,"Resources",&resources),let resources=resources,CGPDFDictionaryGetDictionary(resources,"Font",&fonts),let fonts=fonts,CGPDFDictionaryGetCount(fonts)>0 else {fatalError("No actual PDF fonts")}
 var images=0
 if CGPDFDictionaryGetDictionary(resources,"XObject",&objects),let objects=objects {images=CGPDFDictionaryGetCount(objects)}
 guard images==0 else {fatalError("Unexpected image embedding")}
 var stream:CGPDFStreamRef?
 var format=CGPDFDataFormat.raw
 guard CGPDFDictionaryGetStream(page.dictionary!,"Contents",&stream),let stream=stream,let content=CGPDFStreamCopyData(stream,&format) else {fatalError("Actual content stream unavailable")}
 let text=String(decoding:content as Data,as:UTF8.self)
 let target=evidence.appendingPathComponent("round11-"+name+"-pdf-content.txt")
 try (content as Data).write(to:target,options:.withoutOverwriting)
 // The emitted page transform flips y and subtracts the measured scroll origin.
 let expected="1 0 0 -1 -\(x) \(y+height) cm"
 guard text.contains(expected) else {fatalError("Measured crop not present in actual vector transform: \(expected)")}
 let png=try Data(contentsOf:directory.appendingPathComponent(stem+".png"))
 guard let bitmap=NSBitmapImageRep(data:png),bitmap.pixelsWide==Int(ceil(width*2)),bitmap.pixelsHigh==Int(ceil(height*2)) else {fatalError("PNG extent mismatch")}
 results.append(["name":name,"mediaBox":[box.width,box.height],"pixels":[bitmap.pixelsWide,bitmap.pixelsHigh],"imageXObjects":images,"fontResources":CGPDFDictionaryGetCount(fonts),"cropTransform":expected])
}
print(String(data:try JSONSerialization.data(withJSONObject:["status":"passed","results":results],options:[.prettyPrinted,.sortedKeys]),encoding:.utf8)!)
