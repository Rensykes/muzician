/// Web implementation – the same test flutter_soloud applies to pick its
/// multi-threaded build.
library;

import 'dart:js_interop';

@JS('crossOriginIsolated')
external bool? get _crossOriginIsolated;

@JS('SharedArrayBuffer')
external JSAny? get _sharedArrayBuffer;

bool get webMixerRunsOffMainThread =>
    (_crossOriginIsolated ?? false) && _sharedArrayBuffer != null;
