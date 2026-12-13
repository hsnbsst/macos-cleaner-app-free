import Foundation
import Compression

/// Offline IPv4 range table. Ranges are sorted by start; each code packs two ASCII letters as c0<<8|c1.
public struct NetworkGeoDatabase:Codable,Sendable {
    public private(set) var starts:[UInt32]=[],ends:[UInt32]=[],codes:[UInt16]=[]
    public var count:Int {starts.count}
    public var built:Date
    static let unknown:UInt16=0x5A5A   // "ZZ"
    public init(){built=Date()}
    /// DB-IP lite lines: "1.0.0.0,1.0.0.255,AU" (fields may be double-quoted). IPv6 and invalid lines are skipped.
    public static func parseCSV(_ text:String,built:Date=Date())->NetworkGeoDatabase {
        var rows:[(start:UInt32,end:UInt32,code:UInt16)]=[]
        for line in text.split(whereSeparator:{$0.isNewline}) {
            let fields=csvFields(line)
            guard fields.count>=3,let start=NetworkBlocklist.ipv4(fields[0]),let end=NetworkBlocklist.ipv4(fields[1]),start<=end else{continue}
            let letters=Array(fields[2].utf8)
            guard letters.count==2,letters.allSatisfy({$0>=65 && $0<=90}) else{continue}
            rows.append((start,end,UInt16(letters[0])<<8|UInt16(letters[1])))
        }
        rows.sort{$0.start<$1.start}
        var database=NetworkGeoDatabase();database.built=built
        database.starts=rows.map(\.start);database.ends=rows.map(\.end);database.codes=rows.map(\.code)
        return database
    }
    static func csvFields(_ line:Substring)->[String] {
        var fields:[String]=[],current="",quoted=false
        for character in line {
            if character=="\"" {quoted.toggle()}
            else if character=="," && !quoted {fields.append(current);current=""}
            else {current.append(character)}
        }
        fields.append(current)
        return fields.map{$0.trimmingCharacters(in:.whitespaces)}
    }
    public func country(for ip:String?)->String? {
        guard let ip,let address=NetworkBlocklist.ipv4(ip.trimmingCharacters(in:.whitespaces)) else{return nil}
        var low=0,high=starts.count-1,found = -1
        while low<=high {
            let middle=(low+high)/2
            if starts[middle]<=address {found=middle;low=middle+1} else {high=middle-1}
        }
        guard found>=0,address<=ends[found],codes[found] != Self.unknown else{return nil}
        return String(decoding:[UInt8(codes[found]>>8),UInt8(codes[found]&0xFF)],as:UTF8.self)
    }
    /// RFC 1952 member with one stream; the 8-byte trailer is ignored. Output is capped at 200 MB.
    public static func gunzip(_ data:Data)throws->Data {
        let bytes=[UInt8](data)
        guard bytes.count>=18,bytes[0]==0x1f,bytes[1]==0x8b,bytes[2]==8 else{throw NetworkFailure.invalid}
        let flags=bytes[3]
        var index=10
        if flags & 0x04 != 0 {
            guard index+2<=bytes.count else{throw NetworkFailure.invalid}
            index+=2+(Int(bytes[index])|Int(bytes[index+1])<<8)
        }
        for bit:UInt8 in [0x08,0x10] where flags & bit != 0 {
            while index<bytes.count && bytes[index] != 0 {index+=1}
            index+=1
        }
        if flags & 0x02 != 0 {index+=2}
        let end=bytes.count-8
        guard index<=end else{throw NetworkFailure.invalid}
        return try inflate(Array(bytes[index..<end]))
    }
    static func inflate(_ input:[UInt8])throws->Data {
        guard !input.isEmpty else{throw NetworkFailure.invalid}
        let chunk=65_536,limit=200_000_000
        var stream=compression_stream(dst_ptr:UnsafeMutablePointer<UInt8>(bitPattern:1)!,dst_size:0,src_ptr:UnsafePointer<UInt8>(bitPattern:1)!,src_size:0,state:nil)
        guard compression_stream_init(&stream,COMPRESSION_STREAM_DECODE,COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else{throw NetworkFailure.invalid}
        defer{compression_stream_destroy(&stream)}
        var buffer=[UInt8](repeating:0,count:chunk)
        var output=Data()
        return try input.withUnsafeBufferPointer{source -> Data in
            stream.src_ptr=source.baseAddress!
            stream.src_size=source.count
            while true {
                let (status,produced)=buffer.withUnsafeMutableBufferPointer{destination -> (compression_status,Int) in
                    stream.dst_ptr=destination.baseAddress!
                    stream.dst_size=chunk
                    let status=compression_stream_process(&stream,Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                    return (status,chunk-stream.dst_size)
                }
                output.append(contentsOf:buffer[0..<produced])
                guard output.count<=limit else{throw NetworkFailure.invalid}
                if status == COMPRESSION_STATUS_END {return output}
                guard status == COMPRESSION_STATUS_OK,produced>0 || stream.src_size>0 else{throw NetworkFailure.invalid}
            }
        }
    }
}
public enum NetworkCountry {
    /// Regional indicator flag for a two-letter code; a globe for anything else.
    public static func flag(_ code:String)->String {
        let scalars=Array(code.uppercased().unicodeScalars)
        guard scalars.count==2,scalars.allSatisfy({$0.value>=65 && $0.value<=90}) else{return "🌐"}
        var result=""
        for scalar in scalars {result.unicodeScalars.append(Unicode.Scalar(0x1F1E6+scalar.value-65)!)}
        return result
    }
}
