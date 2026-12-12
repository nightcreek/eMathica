import Foundation
import PluginSystemPackage
import PluginSystemWorkflow

@main
private struct PluginPackageTool {
    static func main() {
        do {
            try run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            FileHandle.standardError.write(Data("错误：\(error.localizedDescription)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func run(_ arguments: [String]) throws {
        guard let command = arguments.first else {
            printUsage(to: FileHandle.standardError)
            exit(EXIT_FAILURE)
        }

        switch command {
        case "help", "--help", "-h":
            printUsage(to: .standardOutput)
        case "package":
            try package(arguments.dropFirst())
        case "verify":
            try verify(arguments.dropFirst())
        default:
            throw ToolError.unknownCommand(command)
        }
    }

    private static func package(_ arguments: ArraySlice<String>) throws {
        var options: [String: String] = [:]
        var iterator = arguments.makeIterator()
        while let option = iterator.next() {
            guard ["--manifest", "--workflow", "--output"].contains(option),
                  let value = iterator.next(), !value.isEmpty else {
                throw ToolError.invalidArguments
            }
            guard options.updateValue(value, forKey: option) == nil else {
                throw ToolError.duplicateOption(option)
            }
        }
        guard options.count == 3,
              let manifestPath = options["--manifest"],
              let workflowPath = options["--workflow"],
              let outputPath = options["--output"] else {
            throw ToolError.invalidArguments
        }

        let manifestData = try readInput(
            at: URL(fileURLWithPath: manifestPath),
            maximumBytes: PluginPackageInspector.maximumManifestBytes,
            option: "--manifest"
        )
        let workflowData = try readInput(
            at: URL(fileURLWithPath: workflowPath),
            maximumBytes: PluginPackageInspector.maximumWorkflowBytes,
            option: "--workflow"
        )
        let manifest: PluginPackageManifest
        do {
            manifest = try JSONDecoder().decode(PluginPackageManifest.self, from: manifestData)
        } catch {
            throw ToolError.invalidJSON("manifest.json", String(describing: error))
        }
        let workflow: PluginWorkflowDefinition
        do {
            workflow = try JSONDecoder().decode(PluginWorkflowDefinition.self, from: workflowData)
        } catch {
            throw ToolError.invalidJSON("workflow.json", String(describing: error))
        }

        let outputURL = URL(fileURLWithPath: outputPath).standardizedFileURL
        guard outputURL.pathExtension.lowercased() == PluginPackageInspector.singleFileExtension else {
            throw ToolError.outputMustUsePluginExtension
        }
        if let release = manifest.githubRelease, release.assetName != outputURL.lastPathComponent {
            throw ToolError.releaseAssetNameMismatch(
                declared: release.assetName,
                output: outputURL.lastPathComponent
            )
        }
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            throw ToolError.outputAlreadyExists(outputURL.path)
        }
        let parent = outputURL.deletingLastPathComponent()
        var parentIsDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &parentIsDirectory),
              parentIsDirectory.boolValue else {
            throw ToolError.outputDirectoryMissing(parent.path)
        }

        let envelope = PluginPackageFileEnvelope(
            bundleIdentifier: manifest.plugin.identifier,
            bundleVersion: manifest.plugin.version,
            manifest: manifest,
            workflow: workflow
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let packageData = try encoder.encode(envelope)
        guard packageData.count <= PluginPackageInspector.maximumSingleFilePackageBytes else {
            throw ToolError.packageTooLarge(
                size: packageData.count,
                maximum: PluginPackageInspector.maximumSingleFilePackageBytes
            )
        }

        let stagingURL = parent.appendingPathComponent(
            ".\(outputURL.deletingPathExtension().lastPathComponent).\(UUID().uuidString).staging.\(PluginPackageInspector.singleFileExtension)"
        )
        defer { try? FileManager.default.removeItem(at: stagingURL) }
        try packageData.write(to: stagingURL, options: [.atomic])
        let package = try PluginPackageInspector.inspect(at: stagingURL)
        try FileManager.default.moveItem(at: stagingURL, to: outputURL)

        print("已生成并复核：\(outputURL.path)")
        print("插件：\(package.manifest.plugin.displayName)（\(package.manifest.plugin.identifier)）")
        print("版本：\(package.manifest.plugin.version)")
        print("SHA-256：\(package.workflowContentDigest)")
        if let release = package.manifest.githubRelease {
            print("GitHub Release：\(release.owner)/\(release.repository) @ \(release.tagName)")
            print("附件名：\(release.assetName)")
            print("上传此文件后，eMathica 会再向 GitHub API 核对附件摘要与账号信息。")
        } else {
            print("未声明 GitHub Release 来源；eMathica 可由用户选择按此文件摘要手动信任。")
        }
    }

    private static func verify(_ arguments: ArraySlice<String>) throws {
        guard arguments.count == 1, let path = arguments.first else {
            throw ToolError.invalidArguments
        }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let package = try PluginPackageInspector.inspect(at: url)
        print("静态检查通过：\(url.path)")
        print("插件：\(package.manifest.plugin.displayName)（\(package.manifest.plugin.identifier)）")
        print("版本：\(package.manifest.plugin.version)")
        print("SHA-256：\(package.workflowContentDigest)")
        if let release = package.manifest.githubRelease {
            print("GitHub Release 提示：\(release.owner)/\(release.repository) @ \(release.tagName)，附件 \(release.assetName)")
            print("此命令只检查包结构和工作流；来源及账号由 eMathica 在线核验。")
        } else {
            print("此包未声明 GitHub 来源；用户可在 eMathica 中按完整文件摘要决定是否信任。")
        }
    }

    private static func readInput(at url: URL, maximumBytes: Int, option: String) throws -> Data {
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        } catch {
            throw ToolError.inputUnavailable(option, url.path)
        }
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw ToolError.inputMustBeRegularFile(option)
        }
        guard let size = values.fileSize, size >= 0, size <= maximumBytes else {
            throw ToolError.inputTooLarge(option, maximumBytes)
        }
        do {
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            guard data.count <= maximumBytes else {
                throw ToolError.inputTooLarge(option, maximumBytes)
            }
            return data
        } catch let error as ToolError {
            throw error
        } catch {
            throw ToolError.inputUnavailable(option, String(describing: error))
        }
    }

    private static func printUsage(to handle: FileHandle) {
        let usage = """
        eMathica .emugin 工具

        生成单文件插件包：
          emplugin package --manifest manifest.json --workflow workflow.json --output Plugin.emugin

        静态检查已有插件包：
          emplugin verify Plugin.emugin

        manifest.json 使用 PluginPackageManifest 格式；workflow.json 使用受限声明式工作流格式。
        若 manifest 声明 githubRelease，assetName 必须与输出文件名一致。
        工具会验证输出包并打印 SHA-256；它不会执行工作流，也不会代替 eMathica 核验 GitHub 来源。
        """
        handle.write(Data((usage + "\n").utf8))
    }
}

private enum ToolError: LocalizedError {
    case unknownCommand(String)
    case invalidArguments
    case duplicateOption(String)
    case invalidJSON(String, String)
    case inputUnavailable(String, String)
    case inputMustBeRegularFile(String)
    case inputTooLarge(String, Int)
    case outputMustUsePluginExtension
    case outputAlreadyExists(String)
    case outputDirectoryMissing(String)
    case releaseAssetNameMismatch(declared: String, output: String)
    case packageTooLarge(size: Int, maximum: Int)

    var errorDescription: String? {
        switch self {
        case let .unknownCommand(command): "未知命令：\(command)"
        case .invalidArguments: "参数不完整或格式不正确；使用 emplugin --help 查看用法。"
        case let .duplicateOption(option): "参数重复：\(option)"
        case let .invalidJSON(file, reason): "无法解析 \(file)：\(reason)"
        case let .inputUnavailable(option, reason): "无法读取 \(option)：\(reason)"
        case let .inputMustBeRegularFile(option): "\(option) 必须指向普通文件，不能是目录或符号链接。"
        case let .inputTooLarge(option, maximum): "\(option) 超出限制（最多 \(maximum) 字节）。"
        case .outputMustUsePluginExtension: "新生成的单文件插件必须使用 .emugin 扩展名。"
        case let .outputAlreadyExists(path): "输出路径已存在，不会覆盖：\(path)"
        case let .outputDirectoryMissing(path): "输出目录不存在或不是目录：\(path)"
        case let .releaseAssetNameMismatch(declared, output):
            "manifest 声明附件名为 \(declared)，但输出文件名是 \(output)。"
        case let .packageTooLarge(size, maximum): "生成包为 \(size) 字节，超过上限 \(maximum) 字节。"
        }
    }
}
