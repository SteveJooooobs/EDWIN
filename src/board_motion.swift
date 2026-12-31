import SwiftUI

struct MergeTarget:Hashable {
    let id:UUID
    let kind:Kind
    var child:UUID?
}

struct BoardFrames:PreferenceKey {
    static let defaultValue:[MergeTarget:CGRect] = [:]
    static func reduce(value:inout [MergeTarget:CGRect],nextValue:() -> [MergeTarget:CGRect]) {
        value.merge(nextValue()) { _,new in new }
    }

    static func region(_ id:UUID,kind:Kind,child:UUID? = nil) -> some View {
        GeometryReader { geo in
            Color.clear.preference(key:Self.self,value:[MergeTarget(id:id,kind:kind,child:child):geo.frame(in:.named("inboxBoard"))])
        }
    }
}

struct MergeHover {
    let target:MergeTarget
    var point:CGPoint
    let start = ProcessInfo.processInfo.systemUptime
    var progress:CGFloat { min(1,(ProcessInfo.processInfo.systemUptime-start)/0.75) }
}

struct MergeRing:View {
    let hover:MergeHover
    let title:String
    let boardWidth:CGFloat

    var body:some View {
        HStack(spacing:8) {
            TimelineView(.animation) { _ in
                let progress = hover.progress
                ZStack {
                    Circle().stroke(.quaternary,lineWidth:2)
                    Circle().trim(from:0,to:progress).stroke(Color.accentColor,style:StrokeStyle(lineWidth:2,lineCap:.round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName:progress == 1 ? "checkmark" : "arrow.triangle.merge")
                        .font(.system(size:12,weight:.semibold)).foregroundStyle(Color.accentColor)
                }.frame(width:24,height:24)
            }
            Text(title).font(.callout.weight(.medium)).lineLimit(1).frame(maxWidth:160,alignment:.leading)
        }
        .fixedSize().padding(.leading,8).padding(.trailing,16).frame(height:40)
        .background(.regularMaterial,in:Capsule()).shadow(color:.black.opacity(0.15),radius:4,y:2)
        .position(x:min(boardWidth-112,max(112,hover.point.x)),y:hover.point.y-32)
        .allowsHitTesting(false)
    }
}

@MainActor
final class BoardMotion: ObservableObject {
    @Published var drag:BoardDrag?
    @Published var landing:UUID?
    @Published var hover:MergeHover?
    var frames:[MergeTarget:CGRect] = [:]

    private var neighbors = Set<MergeTarget>()

    // 只取同栏上下紧邻的卡片，按原位置计算，避免跟随动画改变命中区域。
    private func findNeighbors(of start:CGRect,in kind:Kind) {
        let cards = frames.filter { $0.key.kind == kind }
        let expanded = Set(cards.keys.filter { $0.child != nil }.map(\.id))
        let visible = cards.filter { $0.key.child != nil || !expanded.contains($0.key.id) }
        let above = visible.filter { $0.value.maxY <= start.minY && start.minY-$0.value.maxY <= 64 }
        let below = visible.filter { $0.value.minY >= start.maxY && $0.value.minY-start.maxY <= 64 }
        neighbors = Set([above.max { $0.value.maxY < $1.value.maxY }?.key,
                         below.min { $0.value.minY < $1.value.minY }?.key].compactMap { $0 })
    }

    func offset(for key:MergeTarget) -> CGSize {
        guard neighbors.contains(key),let drag else { return .zero }
        return drag.neighborOffset
    }

    private func target(at point:CGPoint,excluding source:UUID) -> MergeTarget? {
        guard point.y >= 40,point.y < size.height else { return nil }
        return frames.first { $0.key.child == nil && $0.key.id != source && $0.value.contains(point) }?.key
    }
    var landingEdge:BoardDrag.Edge = .left
    var lifted:AnyView?
    var size = CGSize.zero
    private var returning = false

    func track(_ value:DragGesture.Value,batch:InboxBatch,kind:Kind,frame:CGRect,content:AnyView,liftChild:(Item) -> AnyView,reduced:Bool) {
        if drag == nil || returning {
            returning = false
            let hit = frames.first {
                $0.key.id == batch.id && $0.key.kind == kind && $0.key.child != nil && $0.value.contains(value.startLocation)
            }
            let child = batch.tasks.first { $0.id == hit?.key.child }
            let start = hit?.value ?? frame
            findNeighbors(of:start,in:kind)
            lifted = child.map(liftChild) ?? content
            drag = BoardDrag(batch:batch,source:kind,start:start,frame:start,child:child?.id,grabY:value.startLocation.y-start.minY)
        }
        drag?.move(value.translation,in:size,reduced:reduced)
        if !batch.tasks.contains(where:{ $0.stage == .sorting }),let target = target(at:value.location,excluding:batch.id) {
            if hover?.target == target { hover?.point = value.location }
            else { hover = MergeHover(target:target,point:value.location) }
        } else if hover != nil {
            hover = nil
        }
    }

    func clear() {
        hover = nil
        drag = nil
        lifted = nil
        returning = false
    }

    func finish(_ value:DragGesture.Value,desk:Desk,reduced:Bool) {
        guard var current = drag else { return }
        current.move(value.translation,in:size,reduced:reduced)
        let landingID:UUID
        if let hover, hover.progress == 1,
           target(at:value.location,excluding:current.batch.id) == hover.target {
            guard desk.update({ $0.mergeBatch(current.batch.id,child:current.child,into:hover.target.id,kind:hover.target.kind) }) else {
                clear()
                return
            }
            landingID = hover.target.id
        } else if let kind = current.target,desk.update({ book in
            if let child = current.child {
                if let i = book.items.firstIndex(where:{ $0.id == child }) { book.items[i].kind = kind }
            } else { book.moveBatch(current.batch.id,to:kind) }
        }) {
            landingID = current.batch.id
        } else {
            hover = nil
            if reduced { clear(); return }
            returning = true
            withAnimation(.spring(response:0.25,dampingFraction:0.62)) {
                drag = BoardDrag(batch:current.batch,source:current.source,start:current.start,frame:current.start,child:current.child)
            } completion: { [weak self] in
                if self?.returning == true { self?.clear() }
            }
            return
        }
        clear()
        landingEdge = current.edge
        landing = landingID
        DispatchQueue.main.asyncAfter(deadline:.now()+0.08) { [weak self] in
            guard self?.landing == landingID else { return }
            withAnimation(reduced ? nil : .spring(response:0.32,dampingFraction:0.63)) {
                self?.landing = nil
            }
        }
    }

    func cancel(_ id:UUID) {
        if !returning && drag?.batch.id == id { clear() }
    }
}

extension View {
    func followingCard(_ offset:CGSize) -> some View {
        self.offset(offset)
            .animation(offset == .zero ? .spring(response:0.20,dampingFraction:0.56) : nil,value:offset == .zero)
    }
}

struct MovableBatch<Content:View>: View {
    let batch:InboxBatch
    let kind:Kind
    let desk:Desk
    let editing:Bool
    let content:Content
    let liftChild:(Item) -> AnyView
    @EnvironmentObject private var motion:BoardMotion
    @Environment(\.accessibilityReduceMotion) private var reduced
    @GestureState private var tracking = false
    @State private var frame = CGRect.zero
    private var key:MergeTarget { MergeTarget(id:batch.id,kind:kind) }

    var body:some View {
        if desk.selection != nil {
            content
        } else {
            content
                .followingCard(motion.offset(for:key))
                .background {
                    if !batch.tasks.contains(where:{ $0.stage == .sorting }) { BoardFrames.region(batch.id,kind:kind) }
                }
                .onGeometryChange(for:CGRect.self) { $0.frame(in:.named("inboxBoard")) } action: { frame = $0 }
                .overlay {
                    if motion.hover?.target == key {
                        RoundedRectangle(cornerRadius:16).strokeBorder(Color.accentColor.opacity(0.72),lineWidth:1.5)
                            .allowsHitTesting(false)
                    }
                }
                .opacity(motion.drag?.batch.id == batch.id && motion.drag?.source == kind && motion.drag?.child == nil ? 0 : 1)
                .scaleEffect(motion.landing == batch.id && !reduced ? 0.965 : 1,anchor:motion.landingEdge == .right ? .trailing : .leading)
                .contentShape(Rectangle())
                // 一旦判定为拖拽，即使松手时回到了按钮内，也不再触发点击。
                .highPriorityGesture(DragGesture(minimumDistance:6,coordinateSpace:.named("inboxBoard"))
                    .updating($tracking) { _,state,_ in state = true }
                    .onChanged { value in
                        guard frame.width > 0 else { return }
                        motion.track(value,batch:batch,kind:kind,frame:frame,content:AnyView(content),liftChild:liftChild,reduced:reduced)
                    }
                    .onEnded { motion.finish($0,desk:desk,reduced:reduced) },including:editing ? .subviews : .all)
                .onChange(of:tracking) { if !tracking { motion.cancel(batch.id) } }
        }
    }
}

struct DragPreview: View {
    let drag:BoardDrag
    let content:AnyView
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body:some View {
        let frame = drag.bodyFrame
        let spring:Animation? = reduced ? nil : .spring(response:0.20,dampingFraction:0.53)
        content
            .frame(width:frame.width)
            .fixedSize(horizontal:false,vertical:true)
            .compositingGroup()
            .shadow(color:.black.opacity(0.10),radius:4,y:2)
            // 只弹动卡片与鼠标之间的差值，松脱后仍直接跟手。
            .offset(x:frame.midX-drag.frame.midX,y:frame.midY-drag.frame.midY)
            .animation(spring,value:drag.released)
            .animation(spring,value:drag.dock)
            .position(x:drag.frame.midX,y:drag.frame.midY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
