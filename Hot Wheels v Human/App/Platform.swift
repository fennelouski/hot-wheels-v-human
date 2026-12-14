//
//  Platform.swift
//  Hot Wheels v Human
//
//  The one place where #if os(tvOS) is expected to be dense.
//

enum Platform {
    #if os(tvOS)
    static let isTV = true
    #else
    static let isTV = false
    #endif
}

/// Player-facing brand only. Bundle, target, scheme and discovery identities stay unchanged.
enum AppBranding {
    static let name = "Pocket Stunt Lab"
}
