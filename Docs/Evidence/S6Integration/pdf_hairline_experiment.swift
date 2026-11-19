import Foundation
import CoreGraphics
let data=NSMutableData();let consumer=CGDataConsumer(data:data as CFMutableData)!
var box=CGRect(x:0,y:0,width:200,height:200)
let context=CGContext(consumer:consumer,mediaBox:&box,nil)!
context.beginPDFPage(nil)
for (i,w) in [CGFloat(0),0.000001,0.000000001,CGFloat.leastNormalMagnitude].enumerated() {
 context.setLineWidth(w);context.move(to:CGPoint(x:10,y:20+i*30));context.addLine(to:CGPoint(x:180,y:20+i*30));context.strokePath()
}
context.endPDFPage();context.closePDF()
try (data as Data).write(to:URL(fileURLWithPath:CommandLine.arguments[1]),options:.withoutOverwriting)
