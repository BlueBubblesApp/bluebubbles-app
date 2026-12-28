// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.
//
// Generated file. Do not edit.
//

import PackageDescription

let package = Package(
    name: "FlutterGeneratedPluginSwiftPackage",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "FlutterGeneratedPluginSwiftPackage", type: .static, targets: ["FlutterGeneratedPluginSwiftPackage"])
    ],
    dependencies: [
        .package(name: "app_links", path: "../.packages/app_links-7.2.2"),
        .package(name: "connectivity_plus", path: "../.packages/connectivity_plus"),
        .package(name: "device_info_plus", path: "../.packages/device_info_plus-13.3.0"),
        .package(name: "emoji_picker_flutter", path: "../.packages/emoji_picker_flutter-4.5.4"),
        .package(name: "ffmpeg_kit_flutter_new_min", path: "../.packages/ffmpeg_kit_flutter_new_min"),
        .package(name: "file_picker_darwin", path: "../.packages/file_picker_darwin-2.4.0"),
        .package(name: "flutter_contacts", path: "../.packages/flutter_contacts-2.6.0"),
        .package(name: "flutter_image_compress_common", path: "../.packages/flutter_image_compress_common-1.1.1"),
        .package(name: "flutter_keyboard_visibility", path: "../.packages/flutter_keyboard_visibility-7.0.1"),
        .package(name: "flutter_local_notifications", path: "../.packages/flutter_local_notifications-22.3.3"),
        .package(name: "flutter_timezone", path: "../.packages/flutter_timezone-5.1.1"),
        .package(name: "fluttertoast", path: "../.packages/fluttertoast-10.0.2"),
        .package(name: "geocoding_darwin", path: "../.packages/geocoding_darwin-1.0.3"),
        .package(name: "geolocator_apple", path: "../.packages/geolocator_apple-2.4.3"),
        .package(name: "google_sign_in_ios", path: "../.packages/google_sign_in_ios-6.3.8"),
        .package(name: "image_picker_ios", path: "../.packages/image_picker_ios-0.8.13+14"),
        .package(name: "in_app_review", path: "../.packages/in_app_review-2.0.12"),
        .package(name: "local_auth_darwin", path: "../.packages/local_auth_darwin-2.0.5"),
        .package(name: "mobile_scanner", path: "../.packages/mobile_scanner-7.4.2"),
        .package(name: "network_info_plus", path: "../.packages/network_info_plus-8.2.1"),
        .package(name: "open_filex", path: "../.packages/open_filex-5.0.0"),
        .package(name: "package_info_plus", path: "../.packages/package_info_plus-10.2.2"),
        .package(name: "pasteboard", path: "../.packages/pasteboard-0.6.0"),
        .package(name: "permission_handler_apple", path: "../.packages/permission_handler_apple-9.6.4"),
        .package(name: "photo_manager", path: "../.packages/photo_manager-3.12.0"),
        .package(name: "pointer_interceptor_ios", path: "../.packages/pointer_interceptor_ios-0.10.1+1"),
        .package(name: "printing", path: "../.packages/printing-5.15.1"),
        .package(name: "record_ios", path: "../.packages/record_ios-2.1.1"),
        .package(name: "saver_gallery", path: "../.packages/saver_gallery-5.1.0"),
        .package(name: "share_plus", path: "../.packages/share_plus-13.3.1"),
        .package(name: "shared_preferences_foundation", path: "../.packages/shared_preferences_foundation-2.5.7"),
        .package(name: "sqlite3_flutter_libs", path: "../.packages/sqlite3_flutter_libs-0.5.42"),
        .package(name: "url_launcher_ios", path: "../.packages/url_launcher_ios-6.4.2"),
        .package(name: "video_player_avfoundation", path: "../.packages/video_player_avfoundation-2.12.3"),
        .package(name: "wakelock_plus", path: "../.packages/wakelock_plus-1.8.0"),
        .package(name: "FlutterFramework", path: "../.packages/FlutterFramework")
    ],
    targets: [
        .target(
            name: "FlutterGeneratedPluginSwiftPackage",
            dependencies: [
                .product(name: "app-links", package: "app_links"),
                .product(name: "connectivity-plus", package: "connectivity_plus"),
                .product(name: "device-info-plus", package: "device_info_plus"),
                .product(name: "emoji-picker-flutter", package: "emoji_picker_flutter"),
                .product(name: "ffmpeg-kit-flutter-new-min", package: "ffmpeg_kit_flutter_new_min"),
                .product(name: "file-picker-darwin", package: "file_picker_darwin"),
                .product(name: "flutter-contacts", package: "flutter_contacts"),
                .product(name: "flutter-image-compress-common", package: "flutter_image_compress_common"),
                .product(name: "flutter-keyboard-visibility", package: "flutter_keyboard_visibility"),
                .product(name: "flutter-local-notifications", package: "flutter_local_notifications"),
                .product(name: "flutter-timezone", package: "flutter_timezone"),
                .product(name: "fluttertoast", package: "fluttertoast"),
                .product(name: "geocoding-darwin", package: "geocoding_darwin"),
                .product(name: "geolocator-apple", package: "geolocator_apple"),
                .product(name: "google-sign-in-ios", package: "google_sign_in_ios"),
                .product(name: "image-picker-ios", package: "image_picker_ios"),
                .product(name: "in-app-review", package: "in_app_review"),
                .product(name: "local-auth-darwin", package: "local_auth_darwin"),
                .product(name: "mobile-scanner", package: "mobile_scanner"),
                .product(name: "network-info-plus", package: "network_info_plus"),
                .product(name: "open-filex", package: "open_filex"),
                .product(name: "package-info-plus", package: "package_info_plus"),
                .product(name: "pasteboard", package: "pasteboard"),
                .product(name: "permission-handler-apple", package: "permission_handler_apple"),
                .product(name: "photo-manager", package: "photo_manager"),
                .product(name: "pointer-interceptor-ios", package: "pointer_interceptor_ios"),
                .product(name: "printing", package: "printing"),
                .product(name: "record-ios", package: "record_ios"),
                .product(name: "saver-gallery", package: "saver_gallery"),
                .product(name: "share-plus", package: "share_plus"),
                .product(name: "shared-preferences-foundation", package: "shared_preferences_foundation"),
                .product(name: "sqlite3-flutter-libs", package: "sqlite3_flutter_libs"),
                .product(name: "url-launcher-ios", package: "url_launcher_ios"),
                .product(name: "video-player-avfoundation", package: "video_player_avfoundation"),
                .product(name: "wakelock-plus", package: "wakelock_plus"),
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ]
        )
    ]
)
