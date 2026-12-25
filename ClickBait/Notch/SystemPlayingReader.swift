import ClickBaitCore
import Foundation

/// Asks macOS what's playing, in any app, and for its picture. macOS answers only its own
/// programs (15.4 on), so its script runner does the asking. Nothing is downloaded by Deckhand.
/// shortcut: MediaRemote is private and undocumented; if macOS changes it this reads as
/// "nothing" and the players' own covers still work.
enum SystemPlayingReader {
    static func read() async -> SystemPlaying? {
        await Task.detached(priority: .utility) {
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-l", "JavaScript", "-e", script]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let data = output.fileHandleForReading.readDataToEndOfFile()  // the script gives up by itself after 2 s
            process.waitUntilExit()
            return SystemPlaying.parse(data)
        }.value
    }

    /// The track comes with the first answer, its picture a moment later.
    private static let script = #"""
        ObjC.import('Foundation');
        function run() {
          $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
          const cls = n => $.NSClassFromString(n), K = 'kMRMediaRemoteNowPlayingInfo';
          const Request = cls('MRNowPlayingRequest'), path = Request.localNowPlayingPlayerPath;
          if (path.isNil() || path.client.isNil()) return '';
          const text = v => v.isNil() ? '' : String(ObjC.unwrap(v)), number = v => v.isNil() ? 0 : Number(ObjC.unwrap(v)) || 0;
          const app = text(path.client.parentApplicationBundleIdentifier) || text(path.client.bundleIdentifier);
          let found = null, done = false;
          const take = controller => {
            const items = controller.response.playbackQueue.contentItems;
            if (items.isNil() || Number(items.count) == 0) { done = true; return; }
            const item = items.objectAtIndex(0), info = item.nowPlayingInfo, get = k => info.objectForKey(K + k);
            const at = get('Timestamp'), duration = number(get('Duration'));
            found = { app, title: text(get('Title')), artist: text(get('Artist')), duration: isFinite(duration) ? duration : 0,
                      elapsed: number(get('ElapsedTime')), at: at.isNil() ? Date.now() / 1000 : Number(at.timeIntervalSince1970),
                      rate: number(get('PlaybackRate')) };
            const art = item.artwork;
            if (!art.isNil() && !art.imageData.isNil() && Number(art.imageData.length) > 0) {
              found.artwork = text(art.imageData.base64EncodedStringWithOptions(0));
              done = true;
            } else if (!item.metadata.artworkAvailable) { done = true; }
          };
          const safely = c => { try { take(c); } catch (e) { done = true; } };
          ObjC.registerSubclass({ name: 'DeckhandPlayingListener', superclass: 'NSObject', methods: {
            'controller:didLoadResponse:': { types: ['void', ['id', 'id']], implementation: (c, r) => safely(c) },
            'controller:didLoadArtworkForContentItems:': { types: ['void', ['id', 'id']], implementation: (c, i) => safely(c) },
            'controller:didFailWithError:': { types: ['void', ['id', 'id']], implementation: (c, e) => { done = true; } } } });
          const setup = cls('MRNowPlayingControllerConfiguration').alloc.initWithDestination(Request.alloc.initWithPlayerPath(path).destination);
          const queue = cls('MRPlaybackQueueRequest').defaultPlaybackQueueRequest;
          queue.setArtworkWidth(600); queue.setArtworkHeight(600);
          setup.setPlaybackQueueRequest(queue); setup.setRequestPlaybackQueue(true);
          const controller = cls('MRNowPlayingController').alloc.initWithConfiguration(setup), listener = $.DeckhandPlayingListener.alloc.init;
          controller.setDelegate(listener);
          controller.beginLoadingUpdates;
          for (let i = 0; i < 100 && !done; i++) $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.02));
          return found ? JSON.stringify(found) : '';
        }
        """#
}
