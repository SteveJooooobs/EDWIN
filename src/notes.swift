import SwiftUI

struct Notes: View {
    let text: String
    let version: String
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text(Product.name + " " + version).font(.title2.bold())
                ForEach(text.components(separatedBy:"\n## ").dropFirst().map { $0 },id:\.self) { block in
                    ForEach(block.components(separatedBy:"\n").filter { !$0.isEmpty },id:\.self) { line in
                        if line.hasPrefix("- ") {
                            Text(LocalizedStringKey(String(line.dropFirst(2))))
                        } else if !line.hasPrefix(version + " ") {
                            Text(line.replacingOccurrences(of:"### ",with:"")).font(.headline)
                        }
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(24)
        }.frame(width:528,height:352)
    }
}
