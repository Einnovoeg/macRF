import Foundation
import SwiftUI
import SDRKit
import CoreGraphics
import os

final class RecordingSink {
    private let lock = NSLock()
    private var recorder: IQRecorder?

    func attach(_ recorder: IQRecorder) {
        lock.lock()
        self.recorder = recorder
        lock.unlock()
    }

    func append(_ block: IQBlock) {
        lock.lock()
        try? recorder?.append(block)
        lock.unlock()
    }

    func finish() -> IQRecorder? {
        lock.lock()
        let value = recorder
        recorder = nil
        lock.unlock()
        return value
    }
}
