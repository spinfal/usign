//
//  AppIconView.swift
//  Ksign
//
//  Created by Nagata Asami on 6/28/25.
//

import SwiftUI
import NimbleViews

// MARK: - Models
struct AppIconOption {
    let id: String
    let title: String
    let subtitle: String
    let iconName: String
    let alternateIconName: String?
}

// MARK: - View
struct AppIconView: View {
    @State private var selectedIcon: String? = AppIconView._currentIcon()
    @AppStorage(AnimatedIconManager.enabledKey) private var _animatedIcon = false
    
    private let usignIcons: [AppIconOption] = [
        AppIconOption(id: "primary", title: "Default", subtitle: "uSign", iconName: "AppIcon", alternateIconName: nil),
    ]
    
    // Upstream Ksign icons, kept in their own category
    private let ksignIcons: [AppIconOption] = [
        AppIconOption(id: "ksign_default", title: "Ksign", subtitle: "Ksign", iconName: "ksign_default", alternateIconName: "ksign_default"),
        AppIconOption(id: "kana_peek", title: "Peek", subtitle: "Kana", iconName: "kana_peek", alternateIconName: "kana_peek"),
        AppIconOption(id: "kana_love", title: "Love", subtitle: "Kana", iconName: "kana_love", alternateIconName: "kana_love"),
        AppIconOption(id: "kana_ded", title: "Skull", subtitle: "Kana", iconName: "kana_ded", alternateIconName: "kana_ded"),
    ]
    
    // MARK: Body
    var body: some View {
        let animatedIconSupported = AnimatedIconManager.isSupported
        NBList(.localized("App Icon")) {
            NBSection("uSign") {
                ForEach(usignIcons, id: \.id) { iconOption in
                    _iconCell(for: iconOption)
                }
                // Shown off when unsupported, since it cannot run there
                Toggle(.localized("Animated Icon"), systemImage: "bird", isOn: Binding(
                    get: { _animatedIcon && animatedIconSupported },
                    set: { _animatedIcon = $0 }
                ))
                    .disabled(!animatedIconSupported)
            } footer: {
                Text(animatedIconSupported
                    ? .localized("When uSign is in the background, its icon turns from a u into a bird and back. This only works with the default uSign icon. uSign plays silent audio to stay awake while it animates, and stops after 5 minutes.")
                    : .localized("On this version of iOS, iOS shows a popup every time uSign changes its icon, so the animated icon is turned off."))
            }
            
            NBSection("Ksign") {
                ForEach(ksignIcons, id: \.id) { iconOption in
                    _iconCell(for: iconOption)
                }
            }
        }
        .onAppear {
            selectedIcon = Self._currentIcon()
        }
        .onChange(of: _animatedIcon) { enabled in
            if !enabled { AnimatedIconManager.shared.disable() }
        }
    }
    
    /// Animation frames count as the default icon
    private static func _currentIcon() -> String? {
        let name = UIApplication.shared.alternateIconName
        return name?.hasPrefix("usign_anim_") == true ? nil : name
    }
}

// MARK: - View extension
extension AppIconView {
    @ViewBuilder
    private func _iconCell(for iconOption: AppIconOption) -> some View {
        Button {
            _changeAppIcon(to: iconOption)
        } label: {
            HStack(spacing: 12) {
                if let image = UIImage(named: iconOption.iconName) ?? UIImage(named: Bundle.main.iconFileName ?? "") {
                    Image(uiImage: image)
                        .appIconStyle(size: 60)
                } else {
                    Image("App_Unknown")
                        .appIconStyle(size: 60)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(iconOption.title)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Text(iconOption.subtitle)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                if selectedIcon == iconOption.alternateIconName {
                    Image(systemName: "checkmark")
                        .foregroundColor(.accentColor)
                        .font(.headline)
                }
            }
            .contentShape(Rectangle())
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
    
    private func _changeAppIcon(to iconOption: AppIconOption) {
        // A leftover animation frame counts as Default, but tapping Default should still restore it
        let isOnAnimationFrame = UIApplication.shared.alternateIconName?.hasPrefix("usign_anim_") == true
        guard selectedIcon != iconOption.alternateIconName || isOnAnimationFrame else { return }

//        guard UIApplication.shared.supportsAlternateIcons else {
//            print("Alternate icons are not supported on this device")
//            return
//        }
        
        UIApplication.shared.setAlternateIconName(iconOption.alternateIconName) { error in
            DispatchQueue.main.async {
                if let error = error {
                    print("Failed to change app icon: \(error.localizedDescription)")
                } else {
                    self.selectedIcon = iconOption.alternateIconName
                    print("Successfully changed app icon to: \(iconOption.alternateIconName ?? "primary")")
                }
            }
        }
    }
} 
