// Takes memory away from the rest of the Mac, to see how Cadence does when
// there is little left: MemoryHog GIGABYTES
//
// It always gives the memory back. It ends when its input closes, which also
// happens if PerfBench crashes, and after three hours at the latest. It stops
// taking more as soon as macOS says that memory is critically low.
import BenchCore
import Foundation

let arguments = CommandLine.arguments
do {
    guard arguments.count == 2, let gigabytes = Int(arguments[1]) else { throw BenchError("usage: MemoryHog GIGABYTES") }
    try PressureLimit.check(gigabytes, physicalGB: Int(ProcessInfo.processInfo.physicalMemory >> 30))

    Thread.detachNewThread {
        while let count = try? FileHandle.standardInput.read(upToCount: 1)?.count, count > 0 {}
        exit(0)
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + 3 * 60 * 60) { exit(0) }

    let blockSize = 64 << 20
    var random = SeededGenerator(seed: 1)
    var blocks: [UnsafeMutableBufferPointer<UInt64>] = []
    while blocks.count * blockSize < gigabytes << 30 {
        if MemoryPressure.current == .critical { break }
        let block = UnsafeMutableBufferPointer<UInt64>.allocate(capacity: blockSize / 8)
        // Random contents, because macOS would squeeze anything regular into
        // almost no space.
        for index in block.indices { block[index] = random.next() }
        blocks.append(block)
    }
    FileHandle.standardOutput.write(Data("holding \(blocks.count * blockSize >> 20) MB\n".utf8))

    // Memory nobody uses is moved to the drive. Touching it keeps it in place.
    while true {
        sleep(5)
        for block in blocks {
            for index in stride(from: 0, to: block.count, by: 512) { block[index] &+= 1 }
        }
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
