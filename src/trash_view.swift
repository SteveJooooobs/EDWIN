import SwiftUI

struct TrashView:View {
    @ObservedObject var desk:Desk
    @Environment(\.dismiss) private var dismiss
    @State private var pending:Removal?

    private struct Removal {
        let title:String
        let action:String
        let ids:Set<UUID>
    }

    var body:some View {
        let items = desk.book.trash
        VStack(spacing:0) {
            HStack(spacing:8) {
                Label("回收站",systemImage:"trash").font(.title2.bold())
                Text("\(items.count)").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button("清空回收站…",role:.destructive) {
                    pending = Removal(title:"清空回收站中的 \(items.count) 项？",action:"全部永久删除",ids:Set(items.map(\.id)))
                }.disabled(items.isEmpty)
            }.padding(.horizontal,24).padding(.vertical,16)
            Divider()
            if items.isEmpty {
                ContentUnavailableView("回收站为空",systemImage:"trash")
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(items) { item in
                            row(item)
                            if item.id != items.last?.id { Divider() }
                        }
                    }.padding(.horizontal,24)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction).controlSize(.large)
            }.padding(.horizontal,24).padding(.vertical,16)
        }
        .frame(width:640,height:464)
        .alert(pending?.title ?? "",isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } }),presenting:pending) { removal in
            Button("取消",role:.cancel) {}
            Button(removal.action,role:.destructive) {
                desk.update { $0.purge(removal.ids) }
            }
        } message: { _ in
            Text("从回收站移除后不可恢复。")
        }
    }

    private func row(_ item:Item) -> some View {
        HStack(spacing:16) {
            VStack(alignment:.leading,spacing:8) {
                Text(item.cardHeading).font(.headline).lineLimit(1)
                if item.text != item.cardHeading {
                    Text(item.text).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing:8) {
                    Text(item.category.rawValue)
                    Text(item.stage.title)
                    if let date = item.deletedAt {
                        Text("\(date.formatted(.dateTime.year().month().day().hour().minute())) 移入")
                    }
                }.font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading)
            Button("恢复") { desk.restore(item.id) }
            Button("永久删除…",role:.destructive) {
                pending = Removal(title:"永久删除“\(item.cardHeading)”？",action:"永久删除",ids:[item.id])
            }
        }.padding(.vertical,16)
    }
}
