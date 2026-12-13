import Foundation

public enum NetworkCategory:String,Codable,Sendable {case apple,google,microsoft,cdn,analytics,advertising,update,social,messaging,developer,unknown}

/// Offline lookup for well-known vendors. Full host suffixes win over registrable domains.
public enum NetworkKnowledge {
    static let suffixes:[String:NetworkCategory]=[
        "s3.amazonaws.com":.cdn,"blob.core.windows.net":.microsoft,"github.io":.developer,"gvt1.com":.update,"gvt2.com":.update,"dl.google.com":.google
    ]
    static let domains:[String:NetworkCategory]={
        var map:[String:NetworkCategory]=[:]
        let groups:[(NetworkCategory,[String])]=[
            (.apple,["apple.com","icloud.com","mzstatic.com","apple-cloudkit.com","cdn-apple.com","apple-dns.net","aaplimg.com","apple.news","appleid.com"]),
            (.google,["google.com","googleapis.com","gstatic.com","googleusercontent.com","ggpht.com","youtube.com","ytimg.com","googlevideo.com","1e100.net"]),
            (.microsoft,["microsoft.com","live.com","office.com","msftconnecttest.com","visualstudio.com","vscode-cdn.net","msecnd.net","windows.com","outlook.com","bing.com","xbox.com"]),
            (.cdn,["akamaihd.net","akamaized.net","akamai.net","cloudfront.net","fastly.net","cloudflare.com","jsdelivr.net","unpkg.com","cdnjs.com","edgekey.net","edgesuite.net","bunnycdn.com"]),
            (.analytics,["segment.io","segment.com","mixpanel.com","amplitude.com","sentry.io","clarity.ms","app-measurement.com","hotjar.com","googletagmanager.com","google-analytics.com","newrelic.com","datadoghq.com"]),
            (.advertising,["adnxs.com","criteo.com","taboola.com","outbrain.com","adsrvr.org","doubleclick.net","googlesyndication.com","moatads.com","pubmatic.com","rubiconproject.com","casalemedia.com"]),
            (.update,["sparkle-project.org","brew.sh","sparkle.dev"]),
            (.developer,["github.com","githubusercontent.com","npmjs.org","npmjs.com","pypi.org","rubygems.org","crates.io","docker.com","docker.io"]),
            (.social,["facebook.com","fbcdn.net","instagram.com","twitter.com","x.com","linkedin.com","tiktok.com","tiktokcdn.com","reddit.com","redd.it","pinterest.com","snapchat.com"]),
            (.messaging,["slack.com","slack-edge.com","whatsapp.net","whatsapp.com","telegram.org","discord.com","discordapp.com","discord.gg","zoom.us","signal.org"])
        ]
        for (category,hosts) in groups {for host in hosts {map[host]=category}}
        return map
    }()
    public static func category(for host:String)->NetworkCategory {
        var value=host.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        if value.hasSuffix(".") {value.removeLast()}
        guard !value.isEmpty else{return .unknown}
        for (suffix,category) in suffixes.sorted(by:{$0.key.count>$1.key.count}) where value==suffix || value.hasSuffix("."+suffix) {return category}
        return domains[NetworkDomain.registrable(value)] ?? .unknown
    }
}
