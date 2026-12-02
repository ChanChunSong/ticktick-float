import Foundation

struct TickTickProject: Codable, Identifiable {
    let id: String
    let name: String
    let closed: Bool?
}

struct TickTickProjectData: Codable {
    let tasks: [TickTickTask]?
}

struct TickTickTask: Codable, Identifiable, Equatable {
    let id: String
    let projectId: String
    let title: String
    let content: String?
    let startDate: String?
    let dueDate: String?
    let isAllDay: Bool?
    let priority: Int?
    let status: Int?

    var parsedDueDate: Date? {
        TickTickDateParser.parse(dueDate ?? startDate)
    }

    var isOverdue: Bool {
        guard let date = parsedDueDate else { return false }
        let startOfToday = Calendar.current.startOfDay(for: Date())
        if isAllDay == true {
            return date < startOfToday
        }
        return date < Date() && date < startOfToday
    }

    var formattedTime: String? {
        guard let date = parsedDueDate else { return nil }
        if isOverdue {
            let fmt = DateFormatter()
            fmt.dateFormat = "MM/dd"
            return fmt.string(from: date)
        }
        if isAllDay == true {
            return "All day"
        }
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }
}

enum TickTickDateParser {
    private static let formatters: [DateFormatter] = {
        let patterns = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        ]
        return patterns.map { pattern in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = pattern
            return f
        }
    }()

    static func parse(_ string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        for formatter in formatters {
            if let date = formatter.date(from: string) {
                return date
            }
        }
        return nil
    }
}

enum TickTickError: LocalizedError {
    case missingToken
    case unauthorized
    case httpError(Int)

    var errorDescription: String? {
        switch self {
        case .missingToken:
            return "Please add your TickTick API Token in Settings."
        case .unauthorized:
            return "Invalid or expired API Token (401)."
        case .httpError(let code):
            return "TickTick API error (HTTP \(code))."
        }
    }
}

final class TickTickClient {
    private let baseURL = "https://api.ticktick.com/open/v1"

    func fetchTodayTasks(token: String) async throws -> (tasks: [TickTickTask], projectNames: [String: String]) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TickTickError.missingToken }

        let projects = try await fetchProjects(token: trimmed)
        var projectNames: [String: String] = ["inbox": "Inbox"]
        var projectIDs = Set<String>()

        for project in projects where project.closed != true {
            projectNames[project.id] = project.name
            projectIDs.insert(project.id)
        }
        projectIDs.insert("inbox")

        let allTasks = try await withThrowingTaskGroup(of: [TickTickTask].self) { group in
            for pid in projectIDs {
                group.addTask {
                    (try? await self.fetchProjectTasks(projectId: pid, token: trimmed)) ?? []
                }
            }
            var collected: [TickTickTask] = []
            for try await chunk in group {
                collected.append(contentsOf: chunk)
            }
            return collected
        }

        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        guard let endOfToday = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return ([], projectNames)
        }

        var seen = Set<String>()
        let todayTasks = allTasks.filter { task in
            guard seen.insert(task.id).inserted else { return false }
            guard (task.status ?? 0) == 0 else { return false }
            guard let due = task.parsedDueDate else { return false }
            return due < endOfToday
        }

        let sorted = todayTasks.sorted { lhs, rhs in
            if lhs.isOverdue != rhs.isOverdue {
                return lhs.isOverdue && !rhs.isOverdue
            }
            let lp = lhs.priority ?? 0
            let rp = rhs.priority ?? 0
            if lp != rp {
                return lp > rp
            }
            return (lhs.parsedDueDate ?? .distantFuture) < (rhs.parsedDueDate ?? .distantFuture)
        }

        return (sorted, projectNames)
    }

    func completeTask(projectId: String, taskId: String, token: String) async throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: "\(baseURL)/project/\(projectId)/task/\(taskId)/complete") else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")

        let (_, response) = try await URLSession.shared.data(for: request)
        try validate(response: response)
    }

    private func fetchProjects(token: String) async throws -> [TickTickProject] {
        guard let url = URL(string: "\(baseURL)/project") else { return [] }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response)
        return try JSONDecoder().decode([TickTickProject].self, from: data)
    }

    private func fetchProjectTasks(projectId: String, token: String) async throws -> [TickTickTask] {
        guard let url = URL(string: "\(baseURL)/project/\(projectId)/data") else { return [] }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response)
        let decoded = try JSONDecoder().decode(TickTickProjectData.self, from: data)
        return decoded.tasks ?? []
    }

    private func validate(response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        if http.statusCode == 401 {
            throw TickTickError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else {
            throw TickTickError.httpError(http.statusCode)
        }
    }
}
