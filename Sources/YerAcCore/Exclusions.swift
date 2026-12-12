import Foundation

/// Explicit paths are checked both during discovery and immediately before mutations.
public struct Exclusions:Sendable {
    public let paths:[URL]
    public init(_ paths:[URL]=[]){self.paths=Array(paths.prefix(128)).map(\.standardizedFileURL)}
    public func contains(_ url:URL)->Bool {paths.contains{url.standardizedFileURL.isWithin($0)}}
    public func blocksTree(_ url:URL)->Bool {contains(url) || paths.contains{$0.isWithin(url.standardizedFileURL)}}
    public var fingerprint:String {paths.map(\.path).sorted().joined(separator:"\n")}
}
