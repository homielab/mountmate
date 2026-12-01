//  Created by homielab.com

import SwiftUI

/// Small icon button in a popover section header, styled like the toolbar
/// buttons so it reads as a control, and inset like the row buttons below.
struct SectionHeaderButton: View {
  let systemImage: String
  let label: LocalizedStringKey
  let isBusy: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Group {
        if isBusy {
          ProgressView().controlSize(.small)
        } else {
          Image(systemName: systemImage)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.primary)
        }
      }
      .frame(width: 22, height: 22)
      .background(Color.primary.opacity(0.06))
      .clipShape(.rect(cornerRadius: 5))
    }
    .buttonStyle(.plain)
    .disabled(isBusy)
    .help(Text(label))
    .accessibilityLabel(Text(label))
    .accessibilityValue(Text.busyValue(isBusy))
  }
}
