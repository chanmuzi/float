import Foundation
import Models

/// 마지막 동기화의 로컬 선택과 외부 실제 알람을 각각 비교한다.
struct ScheduleComparison {
    let localChanged: Bool
    let conflict: Bool
    let acceptExternal: Bool
    let externalAlert: ScheduleAlert?
    let externalSelection: ScheduleAlert?
    let outgoingSelection: ScheduleAlert?

    init(local: ScheduleItem, external: ScheduleItem, defaults: ScheduleAlertDefaults, defaultChangedAt: Date?) {
        let baseline = local.syncBaseline
        let since = local.syncedAt ?? .distantPast
        externalAlert = external.isDateOnly ? nil : external.alert ?? .off
        if external.isDateOnly { externalSelection = local.alert }
        else if local.alert == nil && externalAlert == defaults[external.kind] { externalSelection = nil }
        else { externalSelection = externalAlert }

        var localValue = local.value
        localValue.appliedAlert = baseline?.appliedAlert
        let defaultChanged = local.alert == nil && !local.isDateOnly && !local.isDeleted && !local.isCompleted
            && local.start > Date() && baseline?.appliedAlert != nil && baseline?.appliedAlert != defaults[local.kind]
        localChanged = local.pendingCalendarID != nil || defaultChanged
            || (baseline.map { $0 != localValue } ?? (local.modified > since))

        // 바깥 항목에는 기본값을 따르는지에 대한 정보가 없다.
        var remoteValue = external.value
        remoteValue.alert = baseline?.alert
        remoteValue.appliedAlert = externalAlert
        var previousRemoteValue = baseline
        if previousRemoteValue?.appliedAlert == nil && !external.isDateOnly {
            previousRemoteValue?.appliedAlert = defaults[external.kind]
        }
        let externalChanged = previousRemoteValue.map { $0 != remoteValue }
            ?? (external.modified > since || externalSelection != local.alert)
        let localModified = defaultChanged ? max(local.modified, defaultChangedAt ?? .distantPast) : local.modified
        conflict = localChanged && externalChanged
        acceptExternal = (externalChanged && (!localChanged || external.modified > localModified))
            || (!localChanged && (externalSelection != local.alert || externalAlert != baseline?.appliedAlert))

        // 옛 연결의 첫 읽기와 제목 편집이 겹쳐도 외부에 없던 알림을 새로 붙이지 않는다.
        if baseline?.appliedAlert == nil, local.alert == nil, local.kind == external.kind,
           !local.isDateOnly && !external.isDateOnly { outgoingSelection = externalSelection }
        else { outgoingSelection = local.alert }
    }
}
