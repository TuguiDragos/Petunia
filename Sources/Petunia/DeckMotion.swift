import Foundation

/// The movement of the deck: a spring that never swings past its place.
struct DeckMotion: Sendable, Equatable {
    let target: Double
    let offset: Double
    let speed: Double
    let start: Double
    let stiffness: Double

    static let glide = 0.3
    static let farthestThrow = 6.0
    static let throwing = 2.0
    static let gentlest = 5.0
    static let firmest = 40.0

    static func still(at position: Double) -> DeckMotion {
        DeckMotion(target: position, offset: 0, speed: 0, start: 0, stiffness: 0)
    }

    static func response(across distance: Double) -> Double {
        0.36 + 0.07 * log2(max(1, distance))
    }

    var isStill: Bool { stiffness == 0 }

    func position(at time: Double) -> Double {
        guard stiffness > 0 else { return target + offset }
        let elapsed = max(0, time - start)
        return target + (offset + (speed + stiffness * offset) * elapsed) * exp(-stiffness * elapsed)
    }

    func velocity(at time: Double) -> Double {
        guard stiffness > 0 else { return 0 }
        let elapsed = max(0, time - start)
        let pull = speed + stiffness * offset
        return (pull - stiffness * (offset + pull * elapsed)) * exp(-stiffness * elapsed)
    }

    func isSettled(at time: Double) -> Bool {
        abs(position(at: time) - target) < 0.0005 && abs(velocity(at: time)) < 0.005
    }

    /// Changes the target on the way, without a jump.
    func heading(to target: Double, at time: Double) -> DeckMotion {
        let now = position(at: time)
        return DeckMotion(target: target, offset: now - target, speed: velocity(at: time), start: time,
                          stiffness: 2 * .pi / Self.response(across: abs(target - now)))
    }

    /// Stops on the cover where the speed would take it, six covers away at most.
    static func thrown(from position: Double, velocity: Double, at time: Double, count: Int) -> DeckMotion {
        let last = Double(max(count - 1, 0))
        let reach = position + max(-farthestThrow, min(farthestThrow, velocity * glide))
        let target = min(max(reach.rounded(), 0), last)
        let distance = target - position
        let stiffness = abs(velocity) >= throwing && distance * velocity > 0
            ? min(max(2 * abs(velocity / distance), gentlest), firmest)
            : 2 * .pi / response(across: abs(distance))
        return DeckMotion(target: target, offset: -distance, speed: velocity, start: time, stiffness: stiffness)
    }
}

struct DeckLayout: Sendable, Equatable {
    struct Placement: Sendable, Equatable {
        let x, angle, scale, shadow, shade, opacity, order: Double
    }

    let side: Double

    var step: Double { side * 0.7 }
    var tail: Double { side * 0.42 }
    var depth: Double { side * 2.2 }

    static let reach = 3.6
    static let turn = 52.0
    static let give = 0.6

    func placement(at distance: Double) -> Placement {
        let far = abs(distance)
        let way: Double = distance < 0 ? -1 : 1
        let turned = Self.eased(min(far * 2, 1))
        return Placement(
            x: way * (min(far, 1) * step + max(far - 1, 0) * tail),
            angle: -way * turned * Self.turn,
            scale: 1 - turned * 0.16,
            shadow: max(0, min(1, Self.reach - far)),
            shade: turned * 0.18 + min(max(far - 1, 0), 2) * 0.16,
            opacity: max(0, min(1, Self.reach - far)),
            order: -far
        )
    }

    static func eased(_ progress: Double) -> Double { progress * progress * (3 - 2 * progress) }

    static func rubberBanded(_ position: Double, count: Int) -> Double {
        let last = Double(max(count - 1, 0))
        func eased(_ beyond: Double) -> Double { give * (1 - 1 / (beyond * 0.55 / give + 1)) }
        if position < 0 { return -eased(-position) }
        if position > last { return last + eased(position - last) }
        return position
    }

    static func unbanded(_ position: Double, count: Int) -> Double {
        let last = Double(max(count - 1, 0))
        func undone(_ beyond: Double) -> Double { give / 0.55 * (1 / (1 - min(beyond, give * 0.999) / give) - 1) }
        if position < 0 { return -undone(-position) }
        if position > last { return last + undone(position - last) }
        return position
    }
}
