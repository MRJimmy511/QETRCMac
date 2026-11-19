import AppKit
import PDFKit
import CoreGraphics
let base=URL(fileURLWithPath:CommandLine.arguments[1])
var records:[[String:Any]]=[]
for mode in ["full","current"] {
 let pdfURL=base.appendingPathComponent("round07-native-"+mode+".pdf")
 guard let native=PDFDocument(url:pdfURL),let cg=CGPDFDocument(pdfURL as CFURL),native.pageCount==1,let page=cg.page(at:1) else {fatalError("Missing actual PDF")}
 let box=page.getBoxRect(.mediaBox);var resources:CGPDFDictionaryRef?,objects:CGPDFDictionaryRef?,fonts:CGPDFDictionaryRef?
 guard CGPDFDictionaryGetDictionary(page.dictionary!,"Resources",&resources),let res=resources else {fatalError("PDF resources absent")}
 var count=0
 if CGPDFDictionaryGetDictionary(res,"XObject",&objects),let objects=objects {count=CGPDFDictionaryGetCount(objects)}
 let hasFonts=CGPDFDictionaryGetDictionary(res,"Font",&fonts)
 let fontCount=fonts.map{CGPDFDictionaryGetCount($0)} ?? 0
 let text=native.string ?? ""
 guard count==0,hasFonts,fontCount>0,text.contains("甲") else {fatalError("Expected vector paths/text and Chinese font")}
 guard text.contains("S6-GUI") == (mode=="full") else {fatalError("Unexpected train visibility in actual PDF")}
 let png=try Data(contentsOf:base.appendingPathComponent("round07-native-"+mode+".png"))
 guard let rep=NSBitmapImageRep(data:png),abs(Double(rep.pixelsWide)-box.width*2)<=2,abs(Double(rep.pixelsHigh)-box.height*2)<=2 else {fatalError("PNG/PDF actual extent mismatch")}
 records.append(["mode":mode,"pages":native.pageCount,"mediaBox":[box.width,box.height],"pixels":[rep.pixelsWide,rep.pixelsHigh],"xobjects":count,"fontResources":fontCount,"text":text])
}
let full=try Data(contentsOf:base.appendingPathComponent("round07-native-full.png")),filtered=try Data(contentsOf:base.appendingPathComponent("round07-native-full-filtered.png"))
guard full==filtered else {fatalError("Full page changes with temporary search")}
print(String(data:try JSONSerialization.data(withJSONObject:["status":"passed","records":records,"full_png_equal_with_filter":true],options:[.prettyPrinted,.sortedKeys]),encoding:.utf8)!)
