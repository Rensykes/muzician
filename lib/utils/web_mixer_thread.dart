/// Whether the web audio mixer runs off the page's main thread.
///
/// flutter_soloud loads its multi-threaded AudioWorklet build only on a
/// cross-origin isolated page (COOP/COEP headers, as Firebase Hosting sends
/// them) with `SharedArrayBuffer`; otherwise it falls back to a
/// ScriptProcessorNode on the main thread, which also runs Flutter.
library;

// Conditional import: web_mixer_thread_stub.dart on native,
// web_mixer_thread_web.dart on web.
import 'web_mixer_thread_stub.dart'
    if (dart.library.js_interop) 'web_mixer_thread_web.dart'
    as impl;

/// True on a web page where the mixer renders in an AudioWorklet.
bool get webMixerRunsOffMainThread => impl.webMixerRunsOffMainThread;
