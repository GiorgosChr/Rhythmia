import SwiftUI
import WidgetKit
import UserNotifications

/// Daily practice goal: a ring that fills as you practise, plus an optional daily reminder.
struct GoalCard: View {
    let today: TimeInterval
    @AppStorage("dailyGoal") private var goalMinutes = 30
    @AppStorage("reminderOn") private var reminderOn = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 18 * 60  // minutes after midnight
    @State private var denied = false

    var body: some View {
        let progress = min(1, today / Double(goalMinutes * 60))
        HStack(spacing: 18) {
            ZStack {
                Circle().stroke(Palette.accent.opacity(0.18), lineWidth: 12)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Palette.accent.gradient, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: Palette.accent.opacity(progress >= 1 ? 0.9 : 0.4), radius: progress >= 1 ? 10 : 4)
                    .animation(.spring(response: 0.8, dampingFraction: 0.8), value: progress)
                VStack(spacing: 0) {
                    Text("\(Int(progress * 100))%").font(.headline.bold()).monospacedDigit()
                    if progress >= 1 { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Palette.accent) }
                }
            }
            .frame(width: 84, height: 84)

            VStack(alignment: .leading, spacing: 8) {
                Text(progress >= 1 ? "Goal reached today" : "Daily goal").font(.caption).foregroundStyle(.secondary)
                Stepper("\(goalMinutes) min a day", value: $goalMinutes, in: 5...240, step: 5).font(.headline)
                Toggle(isOn: $reminderOn) {
                    DatePicker("Remind me at", selection: reminderTime, displayedComponents: .hourAndMinute)
                        .disabled(!reminderOn)
                }
                .toggleStyle(SquashToggleStyle())
                .font(.subheadline)
                if denied {
                    Text("Notifications are off for Rhythmia in Settings.").font(.caption).foregroundStyle(Palette.warning)
                }
            }
        }
        .padding()
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: goalMinutes, initial: true) {
            StatsSnapshot.defaults?.set(goalMinutes, forKey: "dailyGoal")  // the Lock Screen ring shows it
            WidgetCenter.shared.reloadAllTimelines()
        }
        .onChange(of: reminderOn) { schedule() }
        .onChange(of: reminderMinutes) { schedule() }
    }

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            reminderMinutes = (c.hour ?? 18) * 60 + (c.minute ?? 0)
        }
    }

    private func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["practice-reminder"])
        guard reminderOn else { return }
        Task {
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            denied = !granted
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Time to practise"
            content.body = "\(goalMinutes) minutes today keeps your streak going."
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: reminderMinutes / 60, minute: reminderMinutes % 60), repeats: true)
            try? await center.add(UNNotificationRequest(identifier: "practice-reminder", content: content, trigger: trigger))
        }
    }
}
