import SwiftUI

@MainActor
final class BoardMotion: ObservableObject {
    @Published var drag:BoardDrag?
    @Published var landing:UUID?
    var landingEdge:BoardDrag.Edge = .left
    var lifted:AnyView?
    var size = CGSize.zero
    private var returning = false

    func track(_ value:DragGesture.Value,batch:InboxBatch,kind:Kind,frame:CGRect,content:AnyView,reduced:Bool) {
        if drag == nil || returning {
            returning = false
            lifted = content
            drag = BoardDrag(batch:batch,source:kind,start:frame,frame:frame,grabY:value.startLocation.y-frame.minY)
        }
        drag?.move(value.translation,in:size,reduced:reduced)
    }

    func clear() {
        drag = nil
        lifted = nil
        returning = false
    }

    func finish(_ value:DragGesture.Value,desk:Desk,reduced:Bool) {
        guard var current = drag else { return }
        current.move(value.translation,in:size,reduced:reduced)
        guard let kind = current.target,
              desk.update({ $0.moveBatch(current.batch.id,to:kind) }) else {
            if reduced { clear(); return }
            returning = true
            withAnimation(.spring(response:0.28,dampingFraction:0.76)) {
                drag = BoardDrag(batch:current.batch,source:current.source,start:current.start,frame:current.start)
            } completion: { [weak self] in
                if self?.returning == true { self?.clear() }
            }
            return
        }
        clear()
        landingEdge = current.edge
        landing = current.batch.id
        DispatchQueue.main.asyncAfter(deadline:.now()+0.08) { [weak self] in
            guard self?.landing == current.batch.id else { return }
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
    @EnvironmentObject private var motion:BoardMotion
    @Environment(\.accessibilityReduceMotion) private var reduced
    @GestureState private var tracking = false
    @State private var frame = CGRect.zero

    var body:some View {
        if desk.selection != nil {
            content
        } else {
            content
                .onGeometryChange(for:CGRect.self) { $0.frame(in:.named("inboxBoard")) } action: { frame = $0 }
                .opacity(motion.drag?.batch.id == batch.id && motion.drag?.source == kind ? 0 : 1)
                .scaleEffect(motion.landing == batch.id && !reduced ? 0.965 : 1,anchor:motion.landingEdge == .right ? .trailing : .leading)
                .contentShape(Rectangle())
                // 一旦判定为拖拽，即使松手时回到了按钮内，也不再触发点击。
                .highPriorityGesture(DragGesture(minimumDistance:6,coordinateSpace:.named("inboxBoard"))
                    .updating($tracking) { _,state,_ in state = true }
                    .onChanged { value in
                        guard frame.width > 0 else { return }
                        motion.track(value,batch:batch,kind:kind,frame:frame,content:AnyView(content),reduced:reduced)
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
        let grouped = drag.batch.tasks.count > 1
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
