import Foundation

/// How the Remote Studio gets a radio. The planner gets first choice of a free
/// receiver; only when every radio is busy and the primary receiver is running
/// does the studio hand that receiver over, because burst hunting is the whole
/// point of the section and the primary is the operator's own task.
public enum StudioHandover {
    public struct Decision: Equatable, Sendable {
        public var assignment: RadioAssignment
        /// True when the assignment took the running primary receiver, which
        /// the caller must stop before opening the radio again.
        public var usesPrimary: Bool

        public init(assignment: RadioAssignment, usesPrimary: Bool) {
            self.assignment = assignment
            self.usesPrimary = usesPrimary
        }
    }

    /// The reason recorded on a handed-over assignment. The Studio header shows
    /// it next to the radio name.
    public static let handoverReason = "Handed over from the primary receiver"

    public static func decide(task: RadioTask,
                              devices: [DeviceDescriptor],
                              inUse: Set<String>,
                              primary: DeviceDescriptor?,
                              primaryRunning: Bool) -> Result<Decision, RadioPlanFailure> {
        switch RadioPlanner.assign(task, among: devices, inUse: inUse) {
        case .success(let assignment):
            return .success(Decision(assignment: assignment, usesPrimary: false))
        case .failure(let failure):
            // A radio that cannot tune the band must not be borrowed just
            // because it is the only one attached.
            guard primaryRunning, let primary else { return .failure(failure) }
            if primary.capabilities.isKnown && !primary.capabilities.canTune(task.frequency) {
                return .failure(failure)
            }
            let assignment = RadioAssignment(device: primary,
                                             task: task,
                                             sampleRate: RadioPlanner.sampleRate(for: task, on: primary),
                                             reason: handoverReason)
            return .success(Decision(assignment: assignment, usesPrimary: true))
        }
    }
}
