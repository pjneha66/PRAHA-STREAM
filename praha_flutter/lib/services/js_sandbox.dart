import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_js/quickjs/quickjs_runtime2.dart';
import 'package:http/http.dart' as http;

class JsSandboxException implements Exception {
  final String message;
  const JsSandboxException(this.message);
  @override
  String toString() => message;
}

/// The JavaScript sandbox: QuickJS through `flutter_js`, with one door out.
///
/// A plugin's whole outside world is `http(url, opts)`, answered by Dart's own
/// HTTP client (so https, redirects and headers just work) and handed back to
/// the script as a promise. LNReader novel plugins and Nuvio scrapers run here.
class JsSandbox {
  JsSandbox._(this._runtime, this._tmdbKey);

  final QuickJsRuntime2 _runtime;
  final String? _tmdbKey;
  final Queue<Map<String, dynamic>> _requests = Queue<Map<String, dynamic>>();
  final http.Client _client = http.Client();
  final List<String> logs = [];
  bool _closed = false;

  static String? _vendorSource;
  static String? _jszipSource;

  static const String _tmdbPlaceholder = '__PRAHA_TMDB__';

  static Future<String> _vendor() async {
    final cached = _vendorSource;
    if (cached != null) return cached;
    final source = await rootBundle.loadString('assets/js/vendor.js');
    _vendorSource = source;
    return source;
  }

  static Future<String> _jszip() async {
    final cached = _jszipSource;
    if (cached != null) return cached;
    final source = await rootBundle.loadString('assets/js/jszip.js');
    _jszipSource = source;
    return source;
  }

  static Future<JsSandbox> create({String? tmdbKey}) async {
    final runtime = QuickJsRuntime2(
      stackSize: 2 * 1024 * 1024,
      timeout: 45000,
      memoryLimit: 192 * 1024 * 1024,
    );
    final sandbox = JsSandbox._(runtime, tmdbKey);
    runtime.setupBridge('http-request', (dynamic message) {
      if (message is Map) {
        sandbox._requests.add(Map<String, dynamic>.from(message));
      }
    });
    final preamble = runtime.evaluate(_preamble);
    if (preamble.isError) {
      runtime.dispose();
      throw JsSandboxException('The JS runtime could not start: ${preamble.stringResult}');
    }
    final vendor = await _vendor();
    final vendorResult = runtime.evaluate(vendor);
    if (vendorResult.isError) {
      runtime.dispose();
      throw JsSandboxException('The JS runtime could not start: ${vendorResult.stringResult}');
    }
    final jszip = await _jszip();
    final jszipResult = runtime.evaluate(jszip);
    if (jszipResult.isError) {
      runtime.dispose();
      throw JsSandboxException('The JS runtime could not start: ${jszipResult.stringResult}');
    }
    runtime.evaluate(_shim);
    return sandbox;
  }

  /// Runs [code] as a CommonJS plugin and calls [entry] with [args].
  ///
  /// [globals] are set before the script runs; [storage] is the plugin's own
  /// small key-value store (read back from [lastStorage] afterwards).
  Future<Object?> call(
    String code,
    String entry,
    List<Object?> args, {
    Map<String, Object?> globals = const {},
    Map<String, Object?> storage = const {},
    Duration timeout = const Duration(seconds: 25),
  }) async {
    if (_closed) throw const JsSandboxException('The sandbox is closed.');
    if (entry.isNotEmpty && !RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(entry)) {
      throw JsSandboxException('Invalid entry point: $entry');
    }
    _requests.clear();
    logs.clear();
    _runtime.evaluate('''
      globalThis.__done = false;
      globalThis.__error = null;
      globalThis.__resultValue = null;
      globalThis.__storageIn = ${jsonEncode(storage)};
      __resetStorage(globalThis.__storageIn);
      globalThis.__logs = [];
    ''');
    final globalsBuffer = StringBuffer();
    globals.forEach((name, value) {
      if (!RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(name)) return;
      globalsBuffer.writeln('globalThis[$name] = ${jsonEncode(value)};');
    });
    if (globalsBuffer.isNotEmpty) _runtime.evaluate(globalsBuffer.toString());

    final wrapped = StringBuffer()
      ..writeln('(function(){')
      ..writeln('  var module = { exports: {} };')
      ..writeln('  var exports = module.exports;')
      ..writeln('  try {')
      ..writeln('    (function(module, exports, require, __filename, __dirname){')
      ..writeln(code)
      ..writeln('    })(module, exports, __require, "", "");')
      ..writeln('  } catch (e) { globalThis.__error = String(e && e.stack || e); globalThis.__done = true; return; }');
    if (entry.isNotEmpty) {
      // A plugin may export its functions on `module.exports` or declare them
      // as top-level functions; both are the contract.
      wrapped
        ..writeln('  if (typeof $entry === "function" && typeof module.exports["$entry"] !== "function") { module.exports["$entry"] = $entry; }')
        ..writeln('  var fn = module.exports["$entry"];')
        ..writeln('  if (typeof fn !== "function") { globalThis.__error = "This plugin has no $entry()."; globalThis.__done = true; return; }')
        ..writeln('  Promise.resolve().then(function(){ return fn.apply(module.exports, ${jsonEncode(args)}); })')
        ..writeln('    .then(function(v){ globalThis.__resultValue = v === undefined ? null : v; globalThis.__done = true; },')
        ..writeln('          function(e){ globalThis.__error = String(e && e.message || e); globalThis.__done = true; });');
    } else {
      wrapped.writeln('  globalThis.__resultValue = module.exports; globalThis.__done = true;');
    }
    wrapped.writeln('})();');

    final eval = _runtime.evaluate(wrapped.toString());
    if (eval.isError) {
      throw JsSandboxException(_trim(eval.stringResult));
    }

    return _drive(timeout);
  }

  /// Evaluates a script once outside any plugin wrapper — the engine bundle
  /// (`assets/js/engines.js`) installs `globalThis.__PRAHA_ENGINES`.
  Future<void> loadScript(String code) async {
    if (_closed) throw const JsSandboxException('The sandbox is closed.');
    final result = _runtime.evaluate(code);
    if (result.isError) {
      throw JsSandboxException(_trim('The engine bundle could not start: ${result.stringResult}'));
    }
  }

  /// Calls a function on `globalThis.__PRAHA_ENGINES` with JSON arguments.
  Future<Object?> invoke(
    String name,
    List<Object?> args, {
    Map<String, Object?> storage = const {},
    Duration timeout = const Duration(seconds: 45),
  }) async {
    if (_closed) throw const JsSandboxException('The sandbox is closed.');
    if (!RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(name)) {
      throw JsSandboxException('Invalid engine function: $name');
    }
    _requests.clear();
    logs.clear();
    _runtime.evaluate('''
      globalThis.__done = false;
      globalThis.__error = null;
      globalThis.__resultValue = null;
      globalThis.__storageIn = ${jsonEncode(storage)};
      __resetStorage(globalThis.__storageIn);
      globalThis.__logs = [];
      (function(){
        try {
          var fn = globalThis.__PRAHA_ENGINES && globalThis.__PRAHA_ENGINES[${jsonEncode(name)}];
          if (typeof fn !== "function") { globalThis.__error = "This engine has no $name()."; globalThis.__done = true; return; }
          Promise.resolve().then(function(){ return fn.apply(null, ${jsonEncode(args)}); })
            .then(function(v){ globalThis.__resultValue = v === undefined ? null : v; globalThis.__done = true; },
                  function(e){ globalThis.__error = String(e && e.message || e); globalThis.__done = true; });
        } catch (e) { globalThis.__error = String(e && e.stack || e); globalThis.__done = true; }
      })();
    ''');
    return _drive(timeout);
  }

  Future<Object?> _drive(Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      _runtime.executePendingJob();
      try {
        _runtime.evaluate('globalThis.__drainTimers && globalThis.__drainTimers()');
      } catch (_) {
        // No timers queued.
      }
      final statusRaw = _runtime.evaluate(
        'JSON.stringify({done: !!globalThis.__done, error: globalThis.__error || null, '
        'value: globalThis.__done ? globalThis.__resultValue : null, '
        'storage: globalThis.__storageOut(), logs: globalThis.__logs})',
      );
      if (!statusRaw.isError) {
        Object? decoded;
        try {
          decoded = jsonDecode(statusRaw.stringResult);
        } catch (_) {
          decoded = null;
        }
        if (decoded is Map) {
          if (decoded['done'] == true) {
            final logsRaw = decoded['logs'];
            if (logsRaw is List) {
              logs
                ..clear()
                ..addAll(logsRaw.map((entry) => '$entry'));
            }
            _lastStorage = decoded['storage'] is Map
                ? Map<String, Object?>.from(decoded['storage'] as Map)
                : const {};
            final error = decoded['error'];
            if (error != null && '$error'.isNotEmpty) {
              throw JsSandboxException(_trim('$error'));
            }
            return decoded['value'];
          }
        }
      }
      if (_requests.isNotEmpty) {
        final request = _requests.removeFirst();
        final response = await _perform(request);
        final literal = jsonEncode(jsonEncode(response));
        _runtime.evaluate('globalThis.__httpReply(${jsonEncode(request['id'])}, $literal)');
        continue;
      }
      if (DateTime.now().isAfter(deadline)) {
        throw const JsSandboxException('The plugin timed out.');
      }
      await Future.delayed(const Duration(milliseconds: 12));
    }
  }

  Map<String, Object?> _lastStorage = const {};

  /// The plugin's store as it stood after the last call.
  Map<String, Object?> get lastStorage => _lastStorage;

  String _trim(String value) {
    final clean = value.trim();
    return clean.length > 400 ? clean.substring(0, 400) : clean;
  }

  String _restoreTmdb(String value) {
    if (!value.contains(_tmdbPlaceholder)) return value;
    return value.split(_tmdbPlaceholder).join(_tmdbKey ?? '');
  }

  Future<Map<String, dynamic>> _perform(Map<String, dynamic> request) async {
    final rawUrl = '${request['url'] ?? ''}';
    final url = _restoreTmdb(rawUrl);
    final method = '${request['method'] ?? 'GET'}'.toUpperCase();
    final headers = <String, String>{};
    final rawHeaders = request['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((key, value) {
        if (key != null && value != null) headers['$key'] = _restoreTmdb('$value');
      });
    }
    final rawBody = request['body'];
    final body = rawBody == null ? null : _restoreTmdb(rawBody is String ? rawBody : jsonEncode(rawBody));
    final timeoutMs = (request['timeout'] as num?)?.toInt() ?? 15000;
    try {
      final uri = Uri.parse(url);
      if (uri.scheme != 'http' && uri.scheme != 'https') {
        return {'status': 0, 'url': url, 'headers': <String, String>{}, 'text': '', 'error': 'Invalid URL'};
      }
      final req = http.Request(method, uri)..followRedirects = true;
      headers.forEach((key, value) {
        try {
          req.headers[key] = value;
        } catch (_) {
          // A header the client refuses is skipped.
        }
      });
      if (body != null) req.bodyBytes = utf8.encode(body);
      final streamed = await _client.send(req).timeout(Duration(milliseconds: timeoutMs.clamp(1000, 40000)));
      final response = await http.Response.fromStream(streamed);
      final text = utf8.decode(response.bodyBytes, allowMalformed: true);
      final lowerHeaders = <String, String>{};
      response.headers.forEach((key, value) => lowerHeaders[key.toLowerCase()] = _restoreTmdb(value));
      final payload = <String, Object?>{
        'status': response.statusCode,
        'url': response.request?.url.toString() ?? url,
        'headers': lowerHeaders,
        'text': text,
      };
      if (_looksBinary(response, url)) payload['base64'] = base64Encode(response.bodyBytes);
      return payload as Map<String, dynamic>;
    } catch (error) {
      final text = error.toString();
      return {
        'status': 0,
        'url': url,
        'headers': <String, String>{},
        'text': '',
        'error': text.contains('TimeoutException') ? 'timed out' : text.replaceFirst('Exception: ', ''),
      };
    }
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _client.close();
    try {
      _runtime.dispose();
    } catch (_) {
      // A runtime torn down twice is harmless.
    }
  }

  /// True for a binary answer (an archive, an image): the body travels base64
  /// too so the JS side can keep every byte, whatever its text was decoded to.
  static bool _looksBinary(http.Response response, String url) {
    final type = (response.headers['content-type'] ?? '').toLowerCase();
    if (type.isNotEmpty) {
      if (type.startsWith('text/') ||
          type.contains('json') ||
          type.contains('javascript') ||
          type.contains('xml') ||
          type.contains('html') ||
          type.contains('urlencoded')) {
        return false;
      }
      return true;
    }
    final lower = url.toLowerCase();
    return lower.endsWith('.sky') || lower.endsWith('.zip') || lower.endsWith('.cbz') || lower.endsWith('.epub');
  }

  /// The bare minimum browser globals must exist before the vendor bundle
  /// (cheerio + CryptoJS) loads: UTF-8 helpers, atob/btoa and a Buffer shim
  /// (some bundled code checks for Buffer when it runs).
  static const String _preamble = r"""
(function(){
  var g = globalThis;
  function __utf8Bytes(str) {
    str = String(str);
    var out = [];
    for (var i = 0; i < str.length; i++) {
      var c = str.charCodeAt(i);
      if (c < 0x80) out.push(c);
      else if (c < 0x800) { out.push(0xc0 | (c >> 6), 0x80 | (c & 63)); }
      else if (c >= 0xd800 && c <= 0xdbff && i + 1 < str.length) {
        var c2 = str.charCodeAt(++i);
        var cp = 0x10000 + ((c - 0xd800) << 10) + (c2 - 0xdc00);
        out.push(0xf0 | (cp >> 18), 0x80 | ((cp >> 12) & 63), 0x80 | ((cp >> 6) & 63), 0x80 | (cp & 63));
      } else { out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63)); }
    }
    return new Uint8Array(out);
  }
  function __utf8Decode(bytes) {
    var out = '';
    for (var i = 0; i < bytes.length; i++) {
      var c = bytes[i];
      if (c < 0x80) out += String.fromCharCode(c);
      else if (c < 0xe0) { out += String.fromCharCode(((c & 31) << 6) | (bytes[++i] & 63)); }
      else if (c < 0xf0) {
        out += String.fromCharCode(((c & 15) << 12) | ((bytes[++i] & 63) << 6) | (bytes[++i] & 63));
      } else {
        var cp = ((c & 7) << 18) | ((bytes[++i] & 63) << 12) | ((bytes[++i] & 63) << 6) | (bytes[++i] & 63);
        cp -= 0x10000;
        out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 1023));
      }
    }
    return out;
  }
  g.__utf8Bytes = __utf8Bytes;
  g.__utf8Decode = __utf8Decode;
  if (typeof g.TextEncoder === 'undefined') {
    g.TextEncoder = function(){};
    g.TextEncoder.prototype.encode = function(s){ return __utf8Bytes(s); };
  }
  if (typeof g.TextDecoder === 'undefined') {
    g.TextDecoder = function(){};
    g.TextDecoder.prototype.decode = function(b){ return __utf8Decode(b || []); };
  }
  var __b64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
  if (typeof g.atob === 'undefined') {
    g.atob = function(input) {
      var str = String(input).replace(/[\t\n\f\r ]+/g, '').replace(/=+$/, '');
      var out = '';
      for (var bc = 0, bs, buffer, idx = 0; (buffer = str.charAt(idx++)); ) {
        buffer = __b64.indexOf(buffer);
        if (~buffer) { bs = bc % 4 ? bs * 64 + buffer : buffer; if (bc++ % 4) out += String.fromCharCode(255 & (bs >> ((-2 * bc) & 6))); }
      }
      return out;
    };
  }
  if (typeof g.btoa === 'undefined') {
    g.btoa = function(input) {
      var str = String(input), out = '';
      for (var i = 0; i < str.length; i += 3) {
        var a = str.charCodeAt(i), b = str.charCodeAt(i + 1), c = str.charCodeAt(i + 2);
        var triplet = (a << 16) | ((isNaN(b) ? 0 : b) << 8) | (isNaN(c) ? 0 : c);
        out += __b64.charAt((triplet >> 18) & 63) + __b64.charAt((triplet >> 12) & 63) +
               (isNaN(b) ? '=' : __b64.charAt((triplet >> 6) & 63)) + (isNaN(c) ? '=' : __b64.charAt(triplet & 63));
      }
      return out;
    };
  }
  function markBuffer(bytes) {
    bytes.__isBuffer = true;
    bytes.toString = function(enc) {
      if (enc === 'base64') return g.btoa(__utf8Decode(bytes));
      if (enc === 'hex') {
        var hex = '';
        for (var i = 0; i < bytes.length; i++) hex += (bytes[i] < 16 ? '0' : '') + bytes[i].toString(16);
        return hex;
      }
      return __utf8Decode(bytes);
    };
    return bytes;
  }
  function BufferShim(value, enc) {
    if (typeof value === 'number') return markBuffer(new Uint8Array(value));
    return BufferShim.from(value, enc);
  }
  BufferShim.isBuffer = function(value) { return !!(value && value.__isBuffer); };
  BufferShim.from = function(value, enc) {
    if (typeof value === 'string') return markBuffer(__utf8Bytes(value));
    if (value && typeof value.length === 'number') {
      var copy = new Uint8Array(value.length);
      for (var i = 0; i < value.length; i++) copy[i] = value[i] & 255;
      return markBuffer(copy);
    }
    return markBuffer(new Uint8Array(0));
  };
  BufferShim.alloc = function(size) { return markBuffer(new Uint8Array(size || 0)); };
  BufferShim.allocUnsafe = BufferShim.alloc;
  BufferShim.concat = function(list) {
    var total = 0, i;
    for (i = 0; i < list.length; i++) total += list[i].length;
    var out = new Uint8Array(total), offset = 0;
    for (i = 0; i < list.length; i++) { out.set(list[i], offset); offset += list[i].length; }
    return markBuffer(out);
  };
  BufferShim.byteLength = function(value) { return typeof value === 'string' ? __utf8Bytes(value).length : value.length; };
  g.Buffer = BufferShim;
  if (typeof g.process === 'undefined') {
    g.process = { env: {}, platform: 'browser', browser: true, version: '', nextTick: function(fn){ Promise.resolve().then(fn); } };
  }
})();
""";

  /// The browser-ish shims every plugin is written against. `http` is the only
  /// door out; cheerio and CryptoJS come from the bundled vendor script.
  static const String _shim = r'''
(function(){
  var g = globalThis;
  g.window = g; g.global = g; g.self = g;
  g.__logs = [];
  g.__PRAHA_ENV__ = { DEV: false, MODE: 'production' };
  g.navigator = { userAgent: 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0.0.0 Mobile Safari/537.36' };
  g.DOMException = function(message, name) { this.message = String(message == null ? '' : message); this.name = String(name || 'Error'); };
  g.AbortController = function() {
    var signal = { aborted: false, addEventListener: function(){}, removeEventListener: function(){} };
    this.signal = signal;
    this.abort = function(){ signal.aborted = true; };
  };
  g.confirm = function(){ return true; };

  // ── URL / URLSearchParams (the scrapers build and inspect URLs) ──
  function __encParam(v) {
    return encodeURIComponent(String(v)).replace(/%20/g, '+')
      .replace(/[!'()*]/g, function(c){ return '%' + c.charCodeAt(0).toString(16).toUpperCase(); });
  }
  function URLSearchParamsShim(init) {
    this._list = [];
    if (init) {
      if (typeof init === 'string') {
        var s = init.charAt(0) === '?' ? init.slice(1) : init;
        var dec = function(x){ try { return decodeURIComponent(String(x).replace(/\+/g, ' ')); } catch (e) { return String(x); } };
        if (s) s.split('&').forEach(function(pair) {
          if (!pair) return;
          var i = pair.indexOf('=');
          this._list.push([dec(i >= 0 ? pair.slice(0, i) : pair), dec(i >= 0 ? pair.slice(i + 1) : '')]);
        }, this);
      } else if (Array.isArray(init)) {
        init.forEach(function(p){ if (p && p.length >= 2) this._list.push([String(p[0]), String(p[1])]); }, this);
      } else if (typeof init === 'object') {
        Object.keys(init).forEach(function(k){ if (init[k] !== undefined && init[k] !== null) this._list.push([String(k), String(init[k])]); }, this);
      }
    }
  }
  URLSearchParamsShim.prototype = {
    append: function(k, v) { this._list.push([String(k), String(v)]); },
    set: function(k, v) { this.delete(k); this.append(k, v); },
    get: function(k) { for (var i = 0; i < this._list.length; i++) if (this._list[i][0] === String(k)) return this._list[i][1]; return null; },
    getAll: function(k) { return this._list.filter(function(p){ return p[0] === String(k); }).map(function(p){ return p[1]; }); },
    has: function(k) { return this._list.some(function(p){ return p[0] === String(k); }); },
    delete: function(k) { this._list = this._list.filter(function(p){ return p[0] !== String(k); }); },
    forEach: function(cb) { var self = this; this._list.forEach(function(p){ cb(p[1], p[0], self); }); },
    keys: function() { return this._list.map(function(p){ return p[0]; }); },
    values: function() { return this._list.map(function(p){ return p[1]; }); },
    entries: function() { return this._list.slice(); },
    toString: function() { return this._list.map(function(p){ return __encParam(p[0]) + '=' + __encParam(p[1]); }).join('&'); }
  };
  g.URLSearchParams = URLSearchParamsShim;

  function URLShim(input, base) {
    var raw = String(input == null ? '' : input);
    if (base !== undefined && base !== null && !/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(raw)) {
      var b = base instanceof URLShim ? base : new URLShim(String(base));
      if (raw.charAt(0) === '/' && raw.charAt(1) === '/') raw = b.protocol + raw;
      else if (raw.charAt(0) === '/') raw = b.origin + raw;
      else if (raw.charAt(0) === '?') raw = b.origin + b.pathname + raw;
      else if (raw.charAt(0) === '#') raw = b.origin + b.pathname + b.search + raw;
      else raw = b.origin + b.pathname.replace(/[^\/]*$/, '') + raw;
    }
    var m = /^([a-zA-Z][a-zA-Z0-9+.-]*:)(?:\/\/([^\/?#]*))?([^?#]*)(\?[^#]*)?(#[\s\S]*)?$/.exec(raw);
    if (!m) throw new TypeError('Invalid URL: ' + raw);
    var auth = m[2] || '';
    var at = auth.lastIndexOf('@');
    var userinfo = at >= 0 ? auth.slice(0, at) : '';
    var hostport = at >= 0 ? auth.slice(at + 1) : auth;
    var colon = hostport.lastIndexOf(':');
    var hasPort = colon > -1 && /^\d*$/.test(hostport.slice(colon + 1)) && hostport.indexOf(']') < colon;
    var ci = userinfo.indexOf(':');
    this.protocol = m[1].toLowerCase();
    this.username = ci >= 0 ? userinfo.slice(0, ci) : userinfo;
    this.password = ci >= 0 ? userinfo.slice(ci + 1) : '';
    this.hostname = hasPort ? hostport.slice(0, colon) : hostport;
    this.port = hasPort ? hostport.slice(colon + 1) : '';
    this.host = this.hostname + (this.port ? ':' + this.port : '');
    this.pathname = m[3] || (auth ? '/' : '');
    this.hash = m[5] || '';
    this._sp = new URLSearchParamsShim(m[4] || '');
    Object.defineProperty(this, 'search', {
      get: function(){ var s = this._sp.toString(); return s ? '?' + s : ''; },
      set: function(v){ this._sp = new URLSearchParamsShim(String(v || '')); }
    });
  }
  Object.defineProperty(URLShim.prototype, 'searchParams', { get: function(){ return this._sp; } });
  Object.defineProperty(URLShim.prototype, 'origin', { get: function(){ return this.protocol + '//' + this.host; } });
  Object.defineProperty(URLShim.prototype, 'href', {
    get: function(){ return this.toString(); },
    set: function(v) {
      var u = new URLShim(v);
      this.protocol = u.protocol; this.username = u.username; this.password = u.password;
      this.hostname = u.hostname; this.port = u.port; this.host = u.host;
      this.pathname = u.pathname; this.hash = u.hash; this._sp = u._sp;
    }
  });
  URLShim.prototype.toString = function() {
    var auth = this.username ? this.username + (this.password ? ':' + this.password : '') + '@' : '';
    var s = this._sp.toString();
    return this.protocol + '//' + auth + this.host + this.pathname + (s ? '?' + s : '') + (this.hash || '');
  };
  g.URL = URLShim;

  function fmt(v) {
    if (typeof v === 'string') return v;
    try { return JSON.stringify(v); } catch (e) { return String(v); }
  }
  g.console = {
    log: function(){ g.__logs.push(Array.prototype.map.call(arguments, fmt).join(' ')); },
    info: function(){ g.console.log.apply(null, arguments); },
    warn: function(){ g.console.log.apply(null, arguments); },
    error: function(){ g.console.log.apply(null, arguments); },
    debug: function(){ g.console.log.apply(null, arguments); }
  };

  var __timers = [];
  var __timerSeq = 0;
  g.setTimeout = function(fn, ms) {
    var id = ++__timerSeq;
    __timers.push({ id: id, fn: fn, at: Date.now() + Math.max(0, Number(ms) || 0), cancelled: false });
    return id;
  };
  g.clearTimeout = function(id) {
    __timers.forEach(function(timer) { if (timer.id === id) timer.cancelled = true; });
  };
  g.setInterval = function() { return 0; };
  g.clearInterval = function() {};
  g.setImmediate = function(fn) { return g.setTimeout(fn, 0); };
  g.clearImmediate = function(id) { g.clearTimeout(id); };

  function __utf8Bytes(str) {
    str = String(str);
    var out = [];
    for (var i = 0; i < str.length; i++) {
      var c = str.charCodeAt(i);
      if (c < 0x80) out.push(c);
      else if (c < 0x800) { out.push(0xc0 | (c >> 6), 0x80 | (c & 63)); }
      else if (c >= 0xd800 && c <= 0xdbff && i + 1 < str.length) {
        var c2 = str.charCodeAt(++i);
        var cp = 0x10000 + ((c - 0xd800) << 10) + (c2 - 0xdc00);
        out.push(0xf0 | (cp >> 18), 0x80 | ((cp >> 12) & 63), 0x80 | ((cp >> 6) & 63), 0x80 | (cp & 63));
      } else { out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63)); }
    }
    return new Uint8Array(out);
  }
  function __utf8Decode(bytes) {
    var out = '';
    for (var i = 0; i < bytes.length; i++) {
      var c = bytes[i];
      if (c < 0x80) out += String.fromCharCode(c);
      else if (c < 0xe0) { out += String.fromCharCode(((c & 31) << 6) | (bytes[++i] & 63)); }
      else if (c < 0xf0) {
        out += String.fromCharCode(((c & 15) << 12) | ((bytes[++i] & 63) << 6) | (bytes[++i] & 63));
      } else {
        var cp = ((c & 7) << 18) | ((bytes[++i] & 63) << 12) | ((bytes[++i] & 63) << 6) | (bytes[++i] & 63);
        cp -= 0x10000;
        out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 1023));
      }
    }
    return out;
  }
  if (typeof g.TextEncoder === 'undefined') {
    g.TextEncoder = function(){};
    g.TextEncoder.prototype.encode = function(s){ return __utf8Bytes(s); };
  }
  if (typeof g.TextDecoder === 'undefined') {
    g.TextDecoder = function(){};
    g.TextDecoder.prototype.decode = function(b){ return __utf8Decode(b || []); };
  }
  if (typeof g.atob === 'undefined') {
    var __b64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
    g.atob = function(input) {
      var str = String(input).replace(/[\t\n\f\r ]+/g, '').replace(/=+$/, '');
      var out = '';
      for (var bc = 0, bs, buffer, idx = 0; (buffer = str.charAt(idx++)); ) {
        buffer = __b64.indexOf(buffer);
        if (~buffer) { bs = bc % 4 ? bs * 64 + buffer : buffer; if (bc++ % 4) out += String.fromCharCode(255 & (bs >> ((-2 * bc) & 6))); }
      }
      return out;
    };
    g.btoa = function(input) {
      var str = String(input), out = '';
      for (var i = 0; i < str.length; i += 3) {
        var a = str.charCodeAt(i), b = str.charCodeAt(i + 1), c = str.charCodeAt(i + 2);
        var triplet = (a << 16) | ((isNaN(b) ? 0 : b) << 8) | (isNaN(c) ? 0 : c);
        out += __b64.charAt((triplet >> 18) & 63) + __b64.charAt((triplet >> 12) & 63) +
               (isNaN(b) ? '=' : __b64.charAt((triplet >> 6) & 63)) + (isNaN(c) ? '=' : __b64.charAt(triplet & 63));
      }
      return out;
    };
  }

  // ── the one door out ──
  g.__pendingHttp = {};
  g.__httpSeq = 0;
  g.http = function(url, options) {
    options = options || {};
    var id = ++g.__httpSeq;
    var payload = {
      id: id,
      url: String(url == null ? '' : url),
      method: String(options.method || 'GET').toUpperCase(),
      headers: (options.headers && typeof options.headers === 'object' && !Array.isArray(options.headers)) ? options.headers : {},
      body: options.body == null ? null : (typeof options.body === 'string' ? options.body : JSON.stringify(options.body)),
      timeout: Math.min(Math.max(Number(options.timeout) || 12000, 1000), 20000)
    };
    return new Promise(function(resolve) {
      g.__pendingHttp[id] = resolve;
      try {
        sendMessage('http-request', JSON.stringify(payload));
      } catch (e) {
        delete g.__pendingHttp[id];
        resolve({ status: 0, url: payload.url, headers: {}, text: '', error: String(e && e.message || e) });
      }
    });
  };
  g.__httpReply = function(id, json) {
    var resolve = g.__pendingHttp[id];
    if (!resolve) return;
    delete g.__pendingHttp[id];
    try { resolve(JSON.parse(json)); } catch (e) { resolve({ status: 0, url: '', headers: {}, text: '', error: 'bad reply' }); }
  };
  g.__responseOf = function(res, fallbackUrl) {
    var status = Number(res.status) || 0;
    var text = String(res.text == null ? '' : res.text);
    return {
      ok: status >= 200 && status < 300,
      status: status,
      url: String(res.url || fallbackUrl || ''),
      headers: res.headers || {},
      text: function(){ return Promise.resolve(text); },
      json: function(){ return Promise.resolve(JSON.parse(text)); },
      arrayBuffer: function(){ return Promise.resolve(__utf8Bytes(text).buffer); },
      bytes: function(){ return Promise.resolve(__utf8Bytes(text)); },
      blob: function(){ return Promise.resolve({ arrayBuffer: function(){ return Promise.resolve(__utf8Bytes(text).buffer); } }); }
    };
  };
  g.fetch = function(input, init) {
    init = init || {};
    var url = typeof input === 'string' ? input : (input && input.url ? input.url : String(input));
    return g.http(url, {
      method: init.method || 'GET',
      headers: init.headers || {},
      body: init.body == null ? null : init.body,
      timeout: 15000
    }).then(function(res) { return g.__responseOf(res, url); });
  };

  // ── LNReader's libraries ──
  g.__storageMap = {};
  g.__resetStorage = function(input) {
    g.__storageMap = {};
    if (input && typeof input === 'object') {
      Object.keys(input).forEach(function(k){ g.__storageMap[String(k)] = input[k]; });
    }
  };
  g.__storageOut = function() {
    var out = {};
    Object.keys(g.__storageMap).forEach(function(k){ out[k] = g.__storageMap[k]; });
    return out;
  };
  g.localStorage = {
    getItem: function(k) { var v = g.__storageMap[String(k)]; return v === undefined ? null : (typeof v === 'string' ? v : JSON.stringify(v)); },
    setItem: function(k, v) { g.__storageMap[String(k)] = String(v); },
    removeItem: function(k) { delete g.__storageMap[String(k)]; },
    clear: function() { g.__storageMap = {}; }
  };
  var __store = {
    set: function(key, value) {
      try { if (JSON.stringify(value === undefined ? null : value) === undefined) return; } catch (e) { return; }
      var keys = Object.keys(g.__storageMap);
      if (keys.length >= 256 && !(String(key) in g.__storageMap)) return;
      g.__storageMap[String(key)] = value;
    },
    get: function(key) { return g.__storageMap[String(key)]; },
    delete: function(key) { return delete g.__storageMap[String(key)]; },
    getAllKeys: function() { return Object.keys(g.__storageMap); },
    clearAll: function() { g.__storageMap = {}; }
  };
  async function __fetchApi(url, init) {
    init = init || {};
    var res = await g.http(url, { method: init.method || 'GET', headers: init.headers, body: init.body, timeout: init.timeout });
    return g.__responseOf(res, url);
  }
  async function __fetchText(url, init) {
    init = init || {};
    var res = await g.http(url, { method: init.method || 'GET', headers: init.headers, body: init.body, timeout: init.timeout });
    return String(res.text == null ? '' : res.text);
  }
  var __novelStatus = { Unknown: 'Unknown', Ongoing: 'Ongoing', Completed: 'Completed', Licensed: 'Licensed', PublishingFinished: 'Publishing Finished', Cancelled: 'Cancelled', OnHiatus: 'On Hiatus' };
  var __filterTypes = { TextInput: 'Text', Picker: 'Picker', CheckboxGroup: 'Checkbox', Switch: 'Switch', ExcludableCheckboxGroup: 'XCheckbox' };
  var __axios = function(config) { return g.fetch(config && config.url ? config.url : config, { method: (config && config.method) || 'GET', headers: (config && config.headers) || {}, body: config && config.data }); };
  __axios.get = function(url, config) { return __axios(Object.assign({ url: url, method: 'GET' }, config || {})); };
  __axios.post = function(url, data, config) { return __axios(Object.assign({ url: url, method: 'POST', data: data }, config || {})); };
  __axios.defaults = { headers: { common: {} } };
  __axios.create = function() { return __axios; };
  g.axios = __axios;

  g.__require = function(name) {
    if (name === 'cheerio' || name === 'cheerio-without-node-native' || name === 'react-native-cheerio') return g.cheerio;
    if (name === 'crypto-js') return g.CryptoJS;
    if (name === 'axios') return g.axios;
    switch (name) {
      case '@libs/fetch':
        return { fetchApi: __fetchApi, fetchText: __fetchText, fetchProto: function(){ throw new Error('fetchProto is not supported in this runtime.'); } };
      case '@libs/storage':
        return { storage: __store, localStorage: __store, sessionStorage: __store };
      case '@libs/novelStatus':
        return { NovelStatus: __novelStatus };
      case '@libs/filterInputs':
        return { FilterTypes: __filterTypes };
      case '@libs/isAbsoluteUrl':
      case '@/types/constants':
        return { isUrlAbsolute: function(u){ return /^https?:\/\//i.test(String(u == null ? '' : u)); }, defaultCover: '', NovelStatus: __novelStatus, FilterTypes: __filterTypes };
      case '@libs/defaultCover':
        return { defaultCover: '' };
      case '@libs/utils':
        return {
          sleep: function(ms){ return Promise.resolve(); },
          parseDate: function(v){ var d = new Date(String(v == null ? '' : v)); return isNaN(d.getTime()) ? new Date(0) : d; }
        };
      case '@libs/pluginError':
        return {
          PluginError: Error,
          createPluginError: function(m){ return new Error(String(m == null ? '' : m)); },
          httpError: function(s){ return new Error('HTTP ' + s); },
          checkResponse: function(r){ if (!r || !r.ok) throw new Error('HTTP ' + (r ? r.status : 0)); return r; },
          isChallengeHtml: function(){ return false; },
          assertNoChallenge: function(){}
        };
      case '@libs/proseMirrorToHtml':
        return { proseMirrorToHtml: function(doc){ return typeof doc === 'string' ? doc : ''; } };
      case '@libs/aes':
        return {
          decrypt: function(){ throw new Error('@libs/aes is not supported in this runtime.'); },
          encrypt: function(){ throw new Error('@libs/aes is not supported in this runtime.'); }
        };
      case 'urlencode':
        return { encode: encodeURIComponent, decode: decodeURIComponent };
      default:
        throw new Error("Cannot find module '" + name + "'");
    }
  };
  g.require = g.__require;
  g.unescapeHtml = function(s) {
    return String(s == null ? '' : s)
      .replace(/&#(\d+);/g, function(_, c){ return String.fromCharCode(Number(c)); })
      .replace(/&#x([0-9a-f]+);/gi, function(_, c){ return String.fromCharCode(parseInt(c, 16)); })
      .replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>')
      .replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&');
  };
  // Run timers whose delay has elapsed, so plugins and scrapers that await a
  // sleep or race a timeout keep their timing.
  g.__drainTimers = function() {
    var now = Date.now();
    var due = [];
    __timers = __timers.filter(function(timer) {
      if (timer.cancelled) return false;
      if (timer.at <= now) { due.push(timer.fn); return false; }
      return true;
    });
    due.forEach(function(fn) { try { fn(); } catch (e) {} });
    return due.length;
  };

  // ── sessionStorage (per session, never reset by an engine call) ──
  g.__sessionMap = g.__sessionMap || {};
  g.sessionStorage = {
    getItem: function(k) { var v = g.__sessionMap[String(k)]; return v === undefined ? null : v; },
    setItem: function(k, v) { g.__sessionMap[String(k)] = String(v); },
    removeItem: function(k) { delete g.__sessionMap[String(k)]; },
    clear: function() { g.__sessionMap = {}; }
  };

  // ── DOMParser over the bundled cheerio (rule scrapers read HTML with it) ──
  function __wrapNode(node, $) {
    if (!node) return null;
    return {
      textContent: String($(node).text() || ''),
      innerHTML: String($(node).html() || ''),
      getAttribute: function(name) {
        var value = $(node).attr(String(name));
        return value == null ? null : String(value);
      },
      querySelector: function(sel) {
        var found = $(node).find(sel);
        return found && found.length ? __wrapNode(found.get(0), $) : null;
      },
      querySelectorAll: function(sel) {
        var out = [];
        $(node).find(sel).each(function(i, child) { out.push(__wrapNode(child, $)); });
        return out;
      }
    };
  }
  g.DOMParser = function(){};
  g.DOMParser.prototype.parseFromString = function(html) {
    var $ = g.cheerio.load(String(html == null ? '' : html));
    return {
      querySelector: function(sel) {
        var found = $(sel);
        return found && found.length ? __wrapNode(found.get(0), $) : null;
      },
      querySelectorAll: function(sel) {
        var out = [];
        $(sel).each(function(i, child) { out.push(__wrapNode(child, $)); });
        return out;
      },
      textContent: String($.root().text() || ''),
      documentElement: __wrapNode($('html').get(0) || $.root().get(0), $)
    };
  };
})();
''';
}
