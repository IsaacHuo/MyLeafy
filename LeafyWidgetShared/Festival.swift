import Foundation

nonisolated enum Festival: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard = "default", christmas, spring
    var id: String { rawValue }
    var asset: String {
        switch self {
        case .standard: ""
        case .christmas: "FestivalChristmas"
        case .spring: "FestivalSpring"
        }
    }

    var accent: String {
        switch self {
        case .standard: "#9DC183"
        case .christmas: "#15543E"
        case .spring: "#B82120"
        }
    }

    var nightAccent: String {
        switch self {
        case .standard: accent
        case .christmas: "#9AD8B6"
        case .spring: "#FFAB92"
        }
    }

    func courses(dark: Bool) -> [String] {
        switch self {
        case .christmas:
            dark ? ["#214E42", "#643241", "#674F29", "#324968", "#3A5944", "#603C32", "#4E4061"] :
                ["#C8E6D6", "#F6CED4", "#F8E3AF", "#CCDFEE", "#DDE9C5", "#F6D7BA", "#E5D8EF"]
        case .spring:
            dark ? ["#742C31", "#694428", "#544569", "#364F4A", "#783E46", "#665626", "#41476C"] :
                ["#FFCBC1", "#FFDBB3", "#F1D9EE", "#C9E3D7", "#FBD0DA", "#FAE6A6", "#D9DFF6"]
        case .standard: []
        }
    }
}
