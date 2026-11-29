import Foundation
import SwiftUI

struct EventTimestamp: View {
    let date: Date

    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        let format = Date.FormatStyle(locale: locale, timeZone: timeZone)
            .year().month(.abbreviated).day().hour().minute().second().secondFraction(.fractional(3))
        Text(date, format: format)
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }
}
