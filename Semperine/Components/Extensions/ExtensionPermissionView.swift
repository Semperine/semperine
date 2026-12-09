// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionPermissionView.swift
//  Nook
//
//  Created for WKWebExtension permission management
//

import SwiftUI
import NookDesign
import WebKit

struct ExtensionPermissionView: View {
    let extensionName: String
    let requestedPermissions: [String]
    let optionalPermissions: [String]
    let requestedHostPermissions: [String]
    let optionalHostPermissions: [String]
    var isRuntimeRequest: Bool = false
    var isUpdate: Bool = false
    let onGrant: () -> Void
    let onDeny: () -> Void
    let extensionLogo: NSImage

    
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 8) {
                HStack(spacing: 24) {
                    Image("semperine-logo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 64, height: 64)
                    Image(systemName: "arrow.left")
                        .font(NookDesign.Font.display)
                        .foregroundColor(.secondary)
                    Image(nsImage: extensionLogo)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 64, height: 64)
                }

                
            
            }
            Text(title)
                .font(NookDesign.Font.title)

            if requestedPermissions.isEmpty && requestedHostPermissions.isEmpty {
                Text("It does not request any special permissions.")
                    .font(NookDesign.Font.label)
                    .foregroundColor(.secondary)
            } else {
                Text("It can:")
                    .font(NookDesign.Font.label)
                    .foregroundColor(.secondary)
                VStack(alignment: .leading, spacing: 12) {
                    if let hostLine {
                        Text("•  \(hostLine)")
                            .font(NookDesign.Font.label)
                            .foregroundStyle(.secondary)
                    }
                    if let longHostList {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(longHostList, id: \.self) { host in
                                    Text(host)
                                        .font(NookDesign.Font.label.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 120)
                        .padding(.leading, 16)
                    }
                    ForEach(requestedPermissions, id: \.self) { permission in
                        Text("•  \(getPermissionDescription(permission))")
                            .font(NookDesign.Font.label)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            HStack{
                Button("Cancel") {
                    onDeny()
                }
                Spacer()
                Button(isRuntimeRequest ? "Allow" : (isUpdate ? "Update" : "Add Extension")) {
                    onGrant()
                }
            }
        }
        .padding(20)
    }
    
    private var title: String {
        if isRuntimeRequest { return "\"\(extensionName)\" wants additional permissions" }
        if isUpdate { return "The new version of \"\(extensionName)\" needs more permissions" }
        return "Add the \"\(extensionName)\" extension to Semperine?"
    }

    /// One line summarizing site access, Chrome-style.
    private var hostLine: String? {
        guard !requestedHostPermissions.isEmpty else { return nil }
        let hosts = requestedHostPermissions.map { pattern -> String in
            guard let range = pattern.range(of: "://") else { return pattern }
            let host = String(pattern[range.upperBound...].prefix { $0 != "/" })
            // `file:///*` has no host; the pattern itself says what it covers.
            return host.isEmpty ? pattern : host
        }
        if requestedHostPermissions.contains("<all_urls>") || hosts.contains("*") {
            return "Read and change all your data on all websites"
        }
        let unique = Array(Set(hosts)).sorted()
        if unique.count > 5 { return "Read and change your data on \(unique.count) sites:" }
        return "Read and change your data on \(unique.joined(separator: ", "))"
    }

    /// Every site asked for, when there are too many for one line. Nothing is left behind "and
    /// more": a site that is granted is a site that was shown.
    private var longHostList: [String]? {
        guard !requestedHostPermissions.contains("<all_urls>") else { return nil }
        let hosts = Set(requestedHostPermissions.map { pattern -> String in
            guard let range = pattern.range(of: "://") else { return pattern }
            let host = String(pattern[range.upperBound...].prefix { $0 != "/" })
            return host.isEmpty ? pattern : host
        })
        guard hosts.count > 5, !hosts.contains("*") else { return nil }
        return hosts.sorted()
    }

    private func getPermissionDescription(_ permission: String) -> String {
        switch permission {
        case "storage":
            return "Store and retrieve data locally"
        case "activeTab":
            return "Access the currently active tab when you click the extension"
        case "tabs":
            return "Access basic information about all tabs"
        case "bookmarks":
            return "Read and modify your bookmarks"
        case "history":
            return "Access your browsing history"
        case "cookies":
            return "Access cookies for websites"
        case "webNavigation":
            return "Monitor and analyze web page navigation"
        case "scripting":
            return "Inject scripts into web pages"
        case "notifications":
            return "Display notifications"
        case "nativeMessaging":
            return "Communicate with cooperating native applications"
        case "clipboardRead":
            return "Read data you copy and paste"
        case "clipboardWrite":
            return "Modify data you copy and paste"
        case "webRequest", "declarativeNetRequest", "declarativeNetRequestWithHostAccess":
            return "Block or modify network requests"
        case "downloads":
            return "Manage your downloads"
        case "contextMenus", "menus":
            return "Add items to context menus"
        case "unlimitedStorage":
            return "Store an unlimited amount of data"
        case "management":
            return "See your other installed extensions"
        case "identity":
            return "Sign you in to web services, sometimes in the background"
        case "idle":
            return "See when you are away from your Mac"
        case "offscreen":
            return "Run a hidden page in the background"
        case "sidePanel":
            return "Open a panel of its own"
        case "alarms", "i18n", "runtime", "commands", "action":
            return "Run in the background and respond to browser events"
        default:
            return "Access \(permission) functionality"
        }
    }
}

#Preview {
    ExtensionPermissionView(
        extensionName: "Sample Extension",
        requestedPermissions: ["storage", "activeTab", "tabs"],
        optionalPermissions: ["notifications"],
        requestedHostPermissions: ["https://*.google.com/*"],
        optionalHostPermissions: ["https://github.com/*"],
        onGrant: { },
        onDeny: { },
        extensionLogo: NSImage(imageLiteralResourceName: "semperine-logo")
    )
}
