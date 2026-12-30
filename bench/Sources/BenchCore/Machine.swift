/// What computer produced a result. Deliberately leaves out names, serial
/// numbers and folder paths, because results are published.
public struct Machine: Codable, Sendable {
    public let chip, macOS, powerSource: String
    public let cores: Int
    public let memoryGB: Int
    public let lowPowerMode: Bool

    public init(chip: String, macOS: String, powerSource: String, cores: Int, memoryGB: Int, lowPowerMode: Bool) {
        self.chip = chip
        self.macOS = macOS
        self.powerSource = powerSource
        self.cores = cores
        self.memoryGB = memoryGB
        self.lowPowerMode = lowPowerMode
    }
}

/// How busy the computer was at one moment, which helps explain slow runs.
public struct Conditions: Codable, Sendable {
    public let moment: String
    /// Average number of programs wanting a processor over the last minute.
    public let loadAverage: Double
    /// Memory that is empty, or holds file copies that can be thrown away.
    public let availableMemoryMB: Int
    public let thermalState: String
    /// What macOS itself says about memory: normal, warning or critical.
    public let memoryPressure: String
    /// Memory moved out to the drive. Growth during a run means slow memory.
    public let swapUsedMB: Int
    public let powerSource: String

    public init(
        moment: String, loadAverage: Double, availableMemoryMB: Int, thermalState: String, memoryPressure: String,
        swapUsedMB: Int, powerSource: String
    ) {
        self.moment = moment
        self.loadAverage = loadAverage
        self.availableMemoryMB = availableMemoryMB
        self.thermalState = thermalState
        self.memoryPressure = memoryPressure
        self.swapUsedMB = swapUsedMB
        self.powerSource = powerSource
    }
}
