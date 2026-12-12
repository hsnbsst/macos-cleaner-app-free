import Foundation
struct MenuIndicators {
    let disk:Bool,cpu:Bool,fan:Bool,network:Bool
    var visible:Bool{disk || cpu || fan || network}
    var width:Double{(disk ? 60:0)+(cpu ? 44:0)+(fan ? 52:0)+(network ? 76:0)}
}
