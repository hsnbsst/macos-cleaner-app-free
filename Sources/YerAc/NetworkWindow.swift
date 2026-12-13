import AppKit
import SwiftUI
import YerAcCore

@MainActor final class NetworkWindow:NSObject,NSWindowDelegate {
    private var window:NSWindow?
    private let controller:NetworkController
    private let lists:NetworkListsController
    private let profiles:NetworkProfilesController
    private let geo:NetworkGeoController
    init(controller:NetworkController,lists:NetworkListsController,profiles:NetworkProfilesController,geo:NetworkGeoController){self.controller=controller;self.lists=lists;self.profiles=profiles;self.geo=geo}
    func show(){
        if window==nil {
            let value=NSWindow(contentRect:NSRect(x:0,y:0,width:1100,height:760),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
            value.title="Yer Aç · "+L("Ağ");value.titlebarAppearsTransparent=true;value.isReleasedWhenClosed=false;value.minSize=NSSize(width:940,height:640);value.delegate=self
            let hosting=NSHostingController(rootView:NetworkWorkspace(controller:controller,lists:lists,profiles:profiles,geo:geo));hosting.sizingOptions=[]
            value.contentViewController=hosting
            let visible=NSScreen.main?.visibleFrame.size ?? NSSize(width:1280,height:900)
            value.setContentSize(NSSize(width:min(1100,max(940,visible.width-80)),height:min(760,max(620,visible.height-80))))
            value.center();window=value
        }
        controller.workspaceVisible=true;controller.sampleTraffic();controller.refresh();NSApp.activate(ignoringOtherApps:true);if window?.isMiniaturized==true{window?.deminiaturize(nil)};window?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification:Notification){controller.workspaceVisible=false}
}
