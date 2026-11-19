import Foundation
import CoreGraphics
import PDFKit
let url=URL(fileURLWithPath:CommandLine.arguments[1])
guard let pdf=CGPDFDocument(url as CFURL),let doc=PDFDocument(url:url),pdf.numberOfPages==3 else {fatalError("Expected actual 3-page GUI PDF")}
var pages:[[String:Any]]=[]
for n in 1...pdf.numberOfPages {
 let p=pdf.page(at:n)!,box=p.getBoxRect(.mediaBox)
 var res:CGPDFDictionaryRef?,objects:CGPDFDictionaryRef?,fonts:CGPDFDictionaryRef?
 guard CGPDFDictionaryGetDictionary(p.dictionary!,"Resources",&res),let res=res else {fatalError("Resources missing")}
 var images=0
 if CGPDFDictionaryGetDictionary(res,"XObject",&objects),let objects=objects {images=CGPDFDictionaryGetCount(objects)}
 guard images==0,CGPDFDictionaryGetDictionary(res,"Font",&fonts),abs(box.width-678)<0.01,abs(box.height-6180)<0.01 else {fatalError("Wrong actual geometry/vector structure")}
 pages.append(["index":n,"mediaBox":[box.width,box.height],"xobjects":images,"text":doc.page(at:n-1)?.string ?? ""])
}
print(String(data:try JSONSerialization.data(withJSONObject:["status":"passed","pages":pages],options:[.prettyPrinted,.sortedKeys]),encoding:.utf8)!)
