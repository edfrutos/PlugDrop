// swift-tools-version:6.1
import PackageDescription

let package = Package(
    name: "DownloaderKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DownloaderKit", targets: ["SSHTransport", "WordPressAssets"]),
        .executable(name: "sshprobe", targets: ["sshprobe"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio-ssh.git", .upToNextMinor(from: "0.15.5")),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.81.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "4.0.0"..<"6.0.0"),
    ],
    targets: [
        // Conexión SSH genérica: no sabe nada de WordPress
        .target(
            name: "SSHTransport",
            dependencies: [
                .product(name: "NIOSSH", package: "swift-nio-ssh"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "CryptoExtras", package: "swift-crypto"),
                "CBcrypt",
            ]
        ),
        // bcrypt de OpenSSH, para las claves protegidas con contraseña
        .target(name: "CBcrypt"),
        // Listar y descargar plugins y temas
        .target(name: "WordPressAssets", dependencies: ["SSHTransport"]),
        // Herramienta de terminal para probar contra un servidor real
        .executableTarget(name: "sshprobe", dependencies: ["SSHTransport", "WordPressAssets"]),
        .testTarget(name: "DownloaderKitTests", dependencies: ["SSHTransport", "WordPressAssets"]),
    ],
    swiftLanguageModes: [.v6]
)
