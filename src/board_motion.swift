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
            withAnimation(.spring(response:0.28,dampingFraction:0.76)) {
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

// 静止时保留左侧圆肩。拖动时只改变外轮廓，文字保持原字号。
struct NoteOutline:Shape {
    var pull = CGSize.zero
    var right:CGFloat = 0
    var animatableData:AnimatablePair<CGSize.AnimatableData,CGFloat> {
        get { AnimatablePair(pull.animatableData,right) }
        set { pull.animatableData = newValue.first; right = newValue.second }
    }

    func path(in rect:CGRect) -> Path {
        let w = rect.width, h = rect.height
        let tension = min(1,hypot(pull.width,pull.height)/max(1,w*BoardDrag.stretchRatio))
        var path = Path()
        // 从右上沿顺时针绘制，两端共享曲线，反向时交换圆肩和短圆角。
        for trailing in [true,false] {
            let weight = trailing ? right : 1-right
            let radius = min(16,h*0.30)
            let inset = radius + (min(32,h*0.44) - radius + 6*tension)*weight
            let tip = (trailing ? pull.width : -pull.width)*weight
            let y = h/2 + (trailing ? 1 : -1)*max(-h*0.3,min(h*0.3,pull.height))*weight
            let half = (h/2-radius)*(1-weight) + max(h/2-40,h*(0.16-0.08*tension))*weight
            let top = max(6,y-half), bottom = min(h-6,y+half)
            let shoulder = inset*(0.44+0.23*weight)
            let bend = 0.45+0.22*weight
            func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint {
                trailing ? CGPoint(x:rect.maxX-x,y:rect.minY+y) : CGPoint(x:rect.minX+x,y:rect.maxY-y)
            }
            if trailing { path.move(to:point(inset,0)) } else { path.addLine(to:point(inset,0)) }
            path.addCurve(to:point(-tip,top),control1:point(shoulder,0),control2:point(-tip,top*bend))
            path.addLine(to:point(-tip,bottom))
            path.addCurve(to:point(inset,h),control1:point(-tip,h-(h-bottom)*bend),control2:point(shoulder,h))
        }
        path.closeSubpath()
        return path
    }
}

struct DragPreview: View {
    let drag:BoardDrag
    let content:AnyView
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body:some View {
        let frame = drag.bodyFrame
        let pinned = drag.lane != nil
        let grouped = drag.batch.showsHeader && drag.child == nil
        let stretch = CGSize(width:pinned ? drag.pull.width : min(6,drag.pull.width*0.60),
                             height:drag.pull.height*0.60)
        let outline = NoteOutline(pull:stretch,right:pinned && drag.edge == .right ? 1 : 0)
        let spring:Animation? = reduced ? nil : .interactiveSpring(response:0.20,dampingFraction:0.79)
        content
            .padding(.horizontal,grouped ? 16 : 0)
            .padding(.vertical,grouped ? 8 : 0)
            .frame(width:frame.width)
            .fixedSize(horizontal:false,vertical:true)
            .background(Color(nsColor:.windowBackgroundColor),in:NoteOutline())
            .clipShape(outline)
            .background(Color.primary.opacity(grouped ? 0 : 0.045),in:outline)
            .background(Color(nsColor:.windowBackgroundColor),in:outline)
            .compositingGroup()
            .shadow(color:.black.opacity(0.10),radius:4,y:2)
            .offset(x:frame.midX-drag.frame.midX,y:frame.midY-drag.frame.midY)
            .animation(spring,value:drag.dock)
            .animation(spring,value:drag.pull)
            .position(x:drag.frame.midX,y:drag.frame.midY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
