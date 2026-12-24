import Foundation
import SwiftUI

enum ServiceState: String, Equatable, Sendable {
    case stopped
    case starting
    case running
    case stopping
    case error

    var label: String {
        switch self {
        case .stopped: return "Stopped"
        case .starting: return "Starting…"
        case .running: return "Running"
        case .stopping: return "Stopping…"
        case .error: return "Error"
        }
    }

    var color: Color {
        switch self {
        case .stopped: return .secondary
        case .starting, .stopping: return .orange
        case .running: return .green
        case .error: return .red
        }
    }

    var isActive: Bool {
        self == .running || self == .starting
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case sites = "Sites"
    case php = "PHP Versions"
    case database = "Database"
    case logs = "Logs"
    case settings = "Settings"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.33percent"
        case .sites: return "globe"
        case .php: return "chevron.left.forwardslash.chevron.right"
        case .database: return "cylinder.split.1x2"
        case .logs: return "doc.text.magnifyingglass"
        case .settings: return "gearshape"
        }
    }
}

enum LogSource: String, CaseIterable, Identifiable {
    case app = "AirAMP"
    case apacheError = "Apache Error"
    case apacheAccess = "Apache Access"
    case phpError = "PHP Error"
    case database = "Database"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .app: return "terminal"
        case .apacheError: return "exclamationmark.triangle"
        case .apacheAccess: return "arrow.left.arrow.right"
        case .phpError: return "ladybug"
        case .database: return "cylinder"
        }
    }
}
