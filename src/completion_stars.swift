import SwiftUI

struct StarBurst:Identifiable {
    static let duration = 1.8
    let id = UUID()
    let start = Date()
    let origin:CGPoint
    let stars = (0..<15).map { Star(lane:CGFloat($0)) }

    struct Star {
        let lane:CGFloat
        let offset = CGFloat.random(in:0.1...0.9)
        let speed = CGFloat.random(in:-0.72...0.32)
        let rebound = CGFloat.random(in:0.36...0.54)
        let spin = CGFloat.random(in:-7...7)
        let radius = CGFloat.random(in:7...13)
        let delay = Double.random(in:0...0.09)

        func flight(from origin:CGPoint,in size:CGSize) -> Flight {
            // 视口高度对应四米，落地时只反转一次竖直速度。
            let gravity = 2 * 9.81 * size.height / 4
            let floor = size.height-radius
            let velocity = max(speed * size.height,-sqrt(2 * gravity * max(0,origin.y-radius)))
            let impact = sqrt(velocity * velocity + 2 * gravity * (floor-origin.y))
            let hit = (impact-velocity)/gravity
            let end = hit + 2 * impact * rebound / gravity
            let target = radius + (size.width-2*radius) * (lane+offset)/15
            return Flight(origin:origin,vx:(target-origin.x)/end,vy:velocity,g:gravity,floor:floor,hit:hit,end:end)
        }
    }

    struct Flight {
        let origin:CGPoint
        let vx,vy,g,floor,hit,end:CGFloat

        func position(_ t:CGFloat) -> CGPoint {
            let y = t < hit ? origin.y + vy*t + g*t*t/2 : floor + g*(t-hit)*(t-end)/2
            return CGPoint(x:origin.x + vx*t,y:y)
        }
    }
}

struct CompletionStars:View {
    let burst:StarBurst
    private static let star = Path { path in
        for i in 0..<10 {
            let angle = Double(i) * .pi / 5 - .pi / 2
            let r = i.isMultiple(of:2) ? 1.0 : 0.47
            let point = CGPoint(x:cos(angle)*r,y:sin(angle)*r)
            if i == 0 { path.move(to:point) } else { path.addLine(to:point) }
        }
        path.closeSubpath()
    }

    var body:some View {
        TimelineView(.animation) { tick in
            Canvas { context,size in
                let elapsed = tick.date.timeIntervalSince(burst.start)
                for star in burst.stars {
                    let t = elapsed - star.delay
                    let flight = star.flight(from:burst.origin,in:size)
                    guard t >= 0,t < flight.end else { continue }
                    let p = flight.position(t)
                    var layer = context
                    layer.opacity = min(1,(flight.end-t)/0.2)
                    layer.translateBy(x:p.x,y:p.y)
                    layer.rotate(by:.radians(star.spin*t))
                    let scale = star.radius * min(1,t/0.08)
                    layer.scaleBy(x:scale,y:scale)
                    layer.fill(Self.star,with:.linearGradient(Gradient(colors:[
                        Color(red:1,green:0.94,blue:0.46),
                        Color(red:1,green:0.76,blue:0.04),
                        Color(red:0.96,green:0.51,blue:0.01)
                    ]),startPoint:CGPoint(x:-0.5,y:-1),endPoint:CGPoint(x:0.5,y:1)))
                    layer.stroke(Self.star,with:.color(.orange.opacity(0.78)),lineWidth:0.05)
                }
            }
        }
    }
}
