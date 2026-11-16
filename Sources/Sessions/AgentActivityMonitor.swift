import Combine
import Foundation

/// Anything that can say what an agent is doing right now.
@MainActor
protocol AgentActivityMonitor: AnyObject {
    var sessions: [AgentSession] { get }
    var sessionsPublisher: AnyPublisher<[AgentSession], Never> { get }
    /// How often the monitor looks, in seconds. Takes effect on the next `start()`.
    var interval: TimeInterval { get set }
    func start()
    func stop()
}
