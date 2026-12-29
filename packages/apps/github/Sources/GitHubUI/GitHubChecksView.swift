import GitHubCore
import NoraUI
import SwiftUI
import ThemeKit

struct GitHubChecksView: View {
    let service: GitHubService
    private var checks: [GitHubValue] { service.sections[.checks]?.items ?? [] }
    private var workflows: [GitHubValue] { service.sections[.workflows]?.items ?? [] }
    private var statuses: [GitHubValue] { service.sections[.statuses]?.items ?? [] }

    var body: some View {
        ScrollArea {
            LazyVStack(alignment: .leading, spacing: 14) {
                if checks.isEmpty, workflows.isEmpty, service.sections[.checks]?.loading == true {
                    GitHubSkeletonRows(rows: 4, height: 46, spacing: 9).padding(.horizontal, 16).githubOutline()
                }
                ForEach(workflows, id: \.id) { run in GitHubWorkflowView(service: service, run: run) }
                if !checks.isEmpty {
                    caption(GHL("Checks"))
                    Accordion(items: checks.map(item), variant: .outlined, indicatorPlacement: .end)
                }
                if !statuses.isEmpty {
                    caption(GHL("Commit statuses"))
                    statusList.githubOutline()
                }
                if checks.isEmpty, workflows.isEmpty, statuses.isEmpty, service.sections[.checks]?.loaded == true {
                    Empty(GHL("No checks for this commit."), icon: GitHubIcons.checks).frame(maxWidth: .infinity).padding(.vertical, 40)
                }
                ForEach([GitHubSection.checks, .statuses, .workflows], id: \.self) { GitHubSectionError(service: service, section: $0) }
            }.padding(24)
        }
    }

    private func caption(_ title: String) -> some View { Text(title).font(.app(size: 13, weight: .semibold)).padding(.top, 4) }

    private func item(_ check: GitHubValue) -> AccordionItemType {
        AccordionItemType(key: check.id) {
            GitHubCheckOutput(value: check)
        } title: {
            HStack(spacing: 9) {
                GitHubCheckState(value: check)
                Text(check["name"].text).font(.app(size: 13, weight: .medium)).lineLimit(2)
                Text(check["app"]["name"].text).font(.app(size: 12)).foregroundStyle(.textSecondary).lineLimit(1)
            }
        }
    }

    private var statusList: some View {
        VStack(spacing: 0) {
            ForEach(statuses, id: \.id) { value in
                HStack(spacing: 10) {
                    GitHubCheckState(value: value)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(value["context"].text).font(.app(size: 13, weight: .medium))
                        Text(value["description"].text).font(.app(size: 12)).foregroundStyle(.textSecondary)
                    }
                    Spacer()
                    GitHubDate(date: value["updated_at"].date)
                }.padding(.horizontal, 16).padding(.vertical, 12)
                if value.id != statuses.last?.id { Divider() }
            }
        }
    }
}

/// What a check reported, read as it is opened.
private struct GitHubCheckOutput: View {
    let value: GitHubValue
    var body: some View {
        let output = value["output"]
        VStack(alignment: .leading, spacing: 12) {
            if !output["title"].text.isEmpty { Text(output["title"].text).font(.app(size: 13, weight: .medium)) }
            if !output["summary"].text.isEmpty { GitHubMarkdownView(source: output["summary"].text) }
            if !output["text"].text.isEmpty { GitHubMarkdownView(source: output["text"].text) }
            if output["summary"].text.isEmpty, output["text"].text.isEmpty {
                Text(value["conclusion"].string ?? value["status"].text).font(.app(size: 13)).foregroundStyle(.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct GitHubWorkflowView: View {
    let service: GitHubService
    let run: GitHubValue
    @State private var open: [String] = []
    @State private var jobs: [GitHubValue]?
    @State private var error: String?

    private var id: Int { run["id"].int ?? 0 }

    var body: some View {
        Accordion(items: [AccordionItemType(key: "jobs", alwaysShowAction: true) {
            GitHubJobList(jobs: jobs, error: error)
        } title: {
            HStack(spacing: 9) {
                GitHubCheckState(value: run)
                VStack(alignment: .leading, spacing: 3) {
                    Text(run["name"].text).font(.app(size: 13, weight: .semibold))
                    Text(run["display_title"].text).font(.app(size: 12)).foregroundStyle(.textSecondary).lineLimit(1)
                }
            }
        } action: {
            actions
        }], value: $open, variant: .outlined)
        .task(id: open.isEmpty) {
            guard !open.isEmpty else { return }
            error = nil
            do { jobs = try await service.workflowJobs(id: id) }
            catch { self.error = error.localizedDescription }
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            GitHubDate(date: run["updated_at"].date, relative: true)
            if service.sections[.repository]?.data["permissions"]["push"].bool == true {
                if run["status"].text == "completed" {
                    Button(GHL("Re-run"), size: .small, icon: .refresh01) { Task { await service.rerunWorkflow(id: id) } }
                } else {
                    Button(GHL("Cancel run"), size: .small, icon: .cancel01) { Task { await service.cancelWorkflow(id: id) } }
                }
            }
        }
    }
}

/// The jobs of a workflow run, each opening to its steps.
struct GitHubJobList: View {
    /// Nil until they are read.
    let jobs: [GitHubValue]?
    var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Where a job's state and name come to stand, after the chevron.
            if jobs == nil, error == nil { GitHubSkeletonRows(height: 38).padding(.leading, 24) }
            Accordion(items: (jobs ?? []).map { job in
                AccordionItemType(key: job.id) {
                    ForEach(Array(job["steps"].array.enumerated()), id: \.offset) { _, step in
                        HStack(spacing: 8) {
                            GitHubCheckState(value: step)
                            Text(step["name"].text)
                            Spacer()
                            Text(step["conclusion"].string ?? step["status"].text).foregroundStyle(.textSecondary)
                        }.font(.app(size: 12)).padding(.vertical, 4)
                    }
                } title: {
                    HStack(spacing: 8) {
                        GitHubCheckState(value: job)
                        Text(job["name"].text).font(.app(size: 13))
                    }
                }
            })
            if let error { GitHubFailure(message: error).padding(.top, 8) }
        }
    }
}

private struct GitHubCheckState: View {
    let value: GitHubValue
    private var state: String { value["conclusion"].string ?? value["state"].string ?? value["status"].text }
    var body: some View {
        Group {
            switch state {
            case "success": Icon(.checkmarkCircle02, size: 16, color: .hueGreen)
            case "neutral", "skipped": Icon(.checkmarkCircle02, size: 16, color: .textSecondary)
            case "failure", "error", "timed_out", "action_required", "startup_failure": Icon(.cancelCircle, size: 16, color: .hueRed)
            case "cancelled", "stale": Icon(.minusSignCircle, size: 16, color: .textSecondary)
            case "in_progress": Spin(size: 14)
            default: Icon(.clock01, size: 16, color: .hueOrange)
            }
        }.frame(width: 16, height: 16).accessibilityLabel(state)
    }
}
