import ProjectDescription

// Shared build settings for both targets.
// Swift 5 language mode keeps things simple on Xcode 27 / Swift 6.4.
let baseSettings: SettingsDictionary = [
    "SWIFT_VERSION": "5.0",
    "SWIFT_STRICT_CONCURRENCY": "minimal",
    "CODE_SIGN_STYLE": "Automatic",
    "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
]

let iosInfoPlist: [String: Plist.Value] = [
    "CFBundleDisplayName": "AnyStream",
    "UILaunchScreen": ["UIColorName": "LaunchBackground"],
    "UISupportedInterfaceOrientations": [
        "UIInterfaceOrientationPortrait",
        "UIInterfaceOrientationLandscapeLeft",
        "UIInterfaceOrientationLandscapeRight",
    ],
    "UIRequiresFullScreen": false,
    // Personal-use app: allow HTTP to the local HLS proxy and arbitrary
    // upstream stream hosts. Not for App Store distribution.
    "NSAppTransportSecurity": [
        "NSAllowsArbitraryLoads": true,
        "NSAllowsLocalNetworking": true,
    ],
    "NSLocalNetworkUsageDescription": "AnyStream runs a local proxy on 127.0.0.1 to play HLS streams.",
]

let macInfoPlist: [String: Plist.Value] = [
    "CFBundleDisplayName": "AnyStream",
    "LSApplicationCategoryType": "public.app-category.entertainment",
    "NSAppTransportSecurity": [
        "NSAllowsArbitraryLoads": true,
        "NSAllowsLocalNetworking": true,
    ],
]

let project = Project(
    name: "AnyStream",
    targets: [
        .target(
            name: "AnyStream-iOS",
            destinations: [.iPhone, .iPad],
            product: .app,
            bundleId: "com.local.anystream.ios",
            deploymentTargets: .iOS("17.0"),
            infoPlist: .extendingDefault(with: iosInfoPlist),
            sources: ["AnyStream/**"],
            resources: ["AnyStream/Assets.xcassets"],
            settings: .settings(base: baseSettings)
        ),
        .target(
            name: "AnyStream-macOS",
            destinations: [.mac],
            product: .app,
            bundleId: "com.local.anystream.macos",
            deploymentTargets: .macOS("14.0"),
            infoPlist: .extendingDefault(with: macInfoPlist),
            sources: ["AnyStream/**"],
            resources: ["AnyStream/Assets.xcassets"],
            settings: .settings(base: baseSettings)
        ),
    ],
    schemes: [
        .scheme(
            name: "AnyStream-iOS",
            shared: true,
            buildAction: .buildAction(targets: ["AnyStream-iOS"])
        ),
        .scheme(
            name: "AnyStream-macOS",
            shared: true,
            buildAction: .buildAction(targets: ["AnyStream-macOS"])
        ),
    ]
)
