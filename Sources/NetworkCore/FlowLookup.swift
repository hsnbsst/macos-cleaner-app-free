import Foundation

/// Slow code identity APIs never run on Network Extension's flow callback queue.
/// Timeouts fail open, and late results cannot retroactively block that connection.
public final class FlowLookup:@unchecked Sendable {
    private let lock=NSLock()
    private let workers=DispatchQueue(label:"com.kustasoft.yerac.identity",qos:.utility,attributes:.concurrent)
    private let deadlines=DispatchQueue(label:"com.kustasoft.yerac.identity.deadlines",qos:.userInitiated)
    private let limit:Int,timeout:TimeInterval
    private var active=0
    private var pending:[UUID:(NetworkApp?)->Void]=[:]
    public init(limit:Int=8,timeout:TimeInterval=0.25){self.limit=max(1,min(16,limit));self.timeout=max(0.01,min(1,timeout))}
    /// False means saturated: the caller must immediately allow the flow.
    @discardableResult public func submit(work:@escaping()->NetworkApp?,completion:@escaping(NetworkApp?)->Void)->Bool {
        lock.lock();guard active<limit else{lock.unlock();return false}
        let id=UUID();active+=1;pending[id]=completion;lock.unlock()
        deadlines.asyncAfter(deadline:.now()+timeout){[self] in finish(id,result:nil)}
        workers.async{[self] in
            let result=work()
            lock.lock();active-=1;lock.unlock()
            finish(id,result:result)
        }
        return true
    }
    private func finish(_ id:UUID,result:NetworkApp?){
        lock.lock();let completion=pending.removeValue(forKey:id);lock.unlock()
        completion?(result)
    }
    public func cancelAll(){lock.lock();let callbacks=Array(pending.values);pending.removeAll();lock.unlock();for callback in callbacks{callback(nil)}}
}
