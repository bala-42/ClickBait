import Foundation

/// Controlling a YouTube video in its own browser tab, once the user has turned on the
/// browser's "Allow JavaScript from Apple Events" (Chrome: View → Developer; Safari: Develop
/// menu). Pure: the scripts and the parsing; the app runs them. Without the switch the
/// browser refuses (`isTurnedOff`) and the notch falls back to the media keys.
public enum YouTubeControl {
    static let separator = "\u{1F}"

    /// "playing|paused", position, duration, channel — joined by U+001F; "" without a video.
    /// A tab that never loaded its video says it isn't paused; without a picture yet it isn't playing.
    public static let readState = """
        (()=>{const v=document.querySelector('video.html5-main-video')||document.querySelector('video');if(!v)return '';\
        const c=document.querySelector('#owner #channel-name a, ytd-video-owner-renderer #channel-name a');\
        return [v.paused||v.readyState<2?'paused':'playing',v.currentTime.toFixed(1),(isFinite(v.duration)?v.duration:0).toFixed(1),\
        (c&&c.textContent||'').trim(),location.href,document.title,v.muted?0:Math.round(v.volume*100)].join('\\u001f')})()
        """
    /// A still of the video as it is now, drawn in its own page (nothing is downloaded); empty when
    /// there's no picture yet or it's nearly black (a fade in).
    public static let still = """
        (()=>{try{const v=document.querySelector('video.html5-main-video')||document.querySelector('video');if(!v||v.readyState<2||!v.videoWidth)return '';\
        const c=document.createElement('canvas');c.width=720;c.height=Math.round(720*v.videoHeight/v.videoWidth);const x=c.getContext('2d');x.drawImage(v,0,0,c.width,c.height);\
        const d=x.getImageData(0,0,c.width,c.height).data;let s=0,n=0;for(let i=0;i<d.length;i+=4000){s+=d[i-i%4]+d[i-i%4+1]+d[i-i%4+2];n+=3}\
        return s/n<14?'':c.toDataURL('image/jpeg',0.88)}catch(e){return ''}})()
        """
    /// Any page's largest video as it is now, for Watch; empty while the browser draws the page itself (unless
    /// `behind`: its tab isn't the window's) or without one. Chrome stops drawing a hidden tab's video after 10 s
    /// unless something captured it from before (measured 2026-12-26), so a stream is kept on it.
    public static func watched(behind: Bool) -> String {
        """
        (()=>{try{const v=[...document.querySelectorAll('video')].sort((a,b)=>b.offsetWidth*b.offsetHeight-a.offsetWidth*a.offsetHeight)[0];if(!v||!v.videoWidth)return '';\
        let k=window.__deckhand;if(!k||k.v!==v||k.s!==v.currentSrc){const t=v.captureStream?v.captureStream():null;if(k&&k.t)k.t.getTracks().forEach(x=>x.stop());\
        k=window.__deckhand={v,s:v.currentSrc,t,c:document.createElement('canvas')}}\
        if(!\(behind)&&document.visibilityState==='visible')return '';\
        const c=k.c;c.width=Math.min(960,v.videoWidth);c.height=Math.round(c.width*v.videoHeight/v.videoWidth);c.getContext('2d').drawImage(v,0,0,c.width,c.height);\
        return c.toDataURL('image/jpeg',0.75)}catch(e){return ''}})()
        """
    }
    /// Lets go of what `watched` kept.
    public static let unwatched = "(()=>{const k=window.__deckhand;if(k&&k.t)k.t.getTracks().forEach(x=>x.stop());delete window.__deckhand;return 'ok'})()"
    /// The picture in what `still` or `watched` answered.
    public static func picture(_ answer: String) -> Data? {
        guard answer.hasPrefix("data:image/"), let comma = answer.firstIndex(of: ",") else { return nil }
        return Data(base64Encoded: String(answer[answer.index(after: comma)...]))
    }
    /// Pauses (never starts) the video.
    public static let pause = "(()=>{const v=document.querySelector('video.html5-main-video')||document.querySelector('video');if(!v)return '';v.pause();return 'ok'})()"
    /// YouTube's own play button (it keeps the player's state right, where a bare video.play()
    /// can be refused or hit a preview video); the main video only without one.
    public static let playPause = "(()=>{const b=document.querySelector('#movie_player .ytp-play-button');if(b){b.click();return 'ok'}const v=document.querySelector('video.html5-main-video')||document.querySelector('video');if(!v)return '';if(v.paused){v.play()}else{v.pause()}return 'ok'})()"
    /// The player's next button (a playlist or autoplay's next video).
    public static let next = "(()=>{const b=document.querySelector('.ytp-next-button');if(!b)return '';b.click();return 'ok'})()"
    /// Back to the start; already near it, the previous video.
    public static let previous = """
        (()=>{const v=document.querySelector('video.html5-main-video')||document.querySelector('video');if(!v)return '';if(v.currentTime>3){v.currentTime=0;return 'ok'}\
        const b=document.querySelector('.ytp-prev-button');if(b&&b.offsetParent){b.click()}else{history.back()}return 'ok'})()
        """

    /// The video's own volume, 0–100: nothing else in the browser changes.
    public static func setVolume(_ level: Int) -> String {
        "(()=>{const v=document.querySelector('video.html5-main-video')||document.querySelector('video');if(!v)return '';v.volume=\(Double(min(100, max(0, level))) / 100);v.muted=\(level <= 0);return 'ok'})()"
    }

    public static func seek(to seconds: Double) -> String {
        "(()=>{const v=document.querySelector('video.html5-main-video')||document.querySelector('video');if(!v)return '';v.currentTime=\(String(format: "%.1f", max(0, seconds)));return 'ok'})()"
    }

    /// The AppleScript running `javascript` in exactly that tab; "gone" if it closed.
    public static func appleScript(_ javascript: String, in tab: BrowserTab) -> String {
        let js = javascript.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        switch tab.browser {
        case .chrome:
            return """
                tell application id "\(tab.browser.rawValue)"
                    repeat with w in windows
                        if id of w is \(tab.windowID) then
                            repeat with t in tabs of w
                                if id of t is \(tab.tab) then return (execute t javascript "\(js)")
                            end repeat
                        end if
                    end repeat
                    return "gone"
                end tell
                """
        case .safari:
            return """
                tell application id "\(tab.browser.rawValue)"
                    try
                        return (do JavaScript "\(js)" in tab \(tab.tab) of window id \(tab.windowID))
                    on error number -1728
                        return "gone"
                    end try
                end tell
                """
        }
    }

    /// Asks Chrome to run a harmless `1` in its front tab: fails with `isTurnedOff` while
    /// the switch is off.
    public static let chromeProbe = #"tell application id "com.google.Chrome" to execute active tab of front window javascript "1""#

    public struct State: Equatable, Sendable {
        public let playing: Bool
        public let position: Double
        public let duration: Double
        public let channel: String
        /// The page's address now: a different video after a skip or autoplay (nil from older reads).
        public var url: String? = nil
        /// The page's own title: right half a second after a skip, while Chrome's tab title
        /// still showed the last video for about a second more (measured 2026-11-01).
        public var pageTitle: String? = nil
        /// The video's own volume, 0–100; 0 muted.
        public var volume: Int? = nil
    }

    public static func parse(_ output: String) -> State? {
        let fields = output.components(separatedBy: separator)
        guard (4...7).contains(fields.count), ["playing", "paused"].contains(fields[0]),
              let position = Double(fields[1]), let duration = Double(fields[2]) else { return nil }
        return State(playing: fields[0] == "playing", position: position, duration: duration,
                     channel: fields[3].trimmingCharacters(in: .whitespacesAndNewlines),
                     url: fields.count >= 5 ? fields[4] : nil,
                     pageTitle: fields.count >= 6 ? fields[5] : nil,
                     volume: fields.count >= 7 ? Int(fields[6].trimmingCharacters(in: .whitespacesAndNewlines)) : nil)
    }

    /// The browser said its JavaScript-from-Apple-Events switch is off.
    public static func isTurnedOff(_ message: String) -> Bool {
        let text = message.lowercased()
        return text.contains("javascript") && (text.contains("turned off") || text.contains("apple events") || text.contains("not allowed"))
    }
}
