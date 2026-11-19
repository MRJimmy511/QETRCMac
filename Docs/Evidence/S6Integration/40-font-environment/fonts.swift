import Foundation
import CoreText
let families=["Helvetica","PingFang SC","Arial","Times New Roman","Menlo"]
var rows:[[String:Any]]=[]
for name in families {
 let f=CTFontCreateWithName(name as CFString,12,nil)
 var row:[String:Any]=["requested":name,"family":CTFontCopyFamilyName(f) as String,"postscript":CTFontCopyPostScriptName(f) as String,"size":CTFontGetSize(f)]
 if let u=CTFontCopyAttribute(f,kCTFontURLAttribute) as? URL {row["file"]=u.path}
 rows.append(row)
}
print(String(data:try JSONSerialization.data(withJSONObject:rows,options:[.prettyPrinted,.sortedKeys]),encoding:.utf8)!)
