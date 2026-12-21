import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:html/dom.dart' show Document;
import 'package:html/parser.dart' show parse;
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';

class BoundAuthRequiredException implements Exception {
  final String message;
  BoundAuthRequiredException([
    this.message =
        'Bound requires sign-in to access seasons prior to 2026-27. Please sign in to your Bound account and try again.',
  ]);

  @override
  String toString() => message;
}

/// Manages authentication and session cookies for Bound (gobound.com).
/// Seasons prior to 2026-27 return HTTP 401 unless an authenticated session
/// cookie is included.
class BoundAuthService {
  static final BoundAuthService instance = BoundAuthService._internal();

  factory BoundAuthService() => instance;

  BoundAuthService._internal();

  static const _storageKeyCookies = 'bound_www_cookies_v2';
  static const _storageKeyEmail = 'bound_user_email_v2';
  static const _verificationUrl =
      'https://www.gobound.com/ia/ihsaa/boysbasketball/2025-26/stalbert/v/roster';

  static const String userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  /// Cookies keyed by host (e.g. 'www.gobound.com', 'login.gobound.com')
  final Map<String, Map<String, String>> _cookiesByHost = {};

  String? _signedInEmail;
  bool _isVerifiedAuthenticated = false;
  bool _hasWebViewSession = false;
  WebViewController? _webViewController;
  bool _initialized = false;

  String? get signedInEmail => _signedInEmail;

  /// Only true when a login, WebView session, or manual cookie has been verified.
  /// Never returns true merely from an anonymous `bound_session` cookie on a 401 response.
  bool get isAuthenticated => _isVerifiedAuthenticated || _hasWebViewSession;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      // Clean up v1 keys that could have stored unverified state
      await _secureStorage.delete(key: 'bound_www_cookies');
      await _secureStorage.delete(key: 'bound_user_email');

      final savedCookieStr = await _secureStorage.read(key: _storageKeyCookies);
      final savedEmail = await _secureStorage.read(key: _storageKeyEmail);
      if (savedCookieStr != null &&
          savedCookieStr.isNotEmpty &&
          savedEmail != null &&
          savedEmail.isNotEmpty) {
        _setCookieHeaderForHost('www.gobound.com', savedCookieStr);
        _signedInEmail = savedEmail;
        _isVerifiedAuthenticated = true;
      }
    } catch (e) {
      debugPrint('BoundAuthService.init error: $e');
    }
  }

  /// Standard headers for Bound requests, including session cookies if present.
  Map<String, String> getHeadersForUri(Uri uri) {
    final headers = <String, String>{
      'User-Agent': userAgent,
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8',
    };
    final cookieHeader = _getCookieHeaderForHost(uri.host);
    if (cookieHeader.isNotEmpty) {
      headers['Cookie'] = cookieHeader;
    }
    return headers;
  }

  /// Perform an HTTP GET with Bound session cookies (or authenticated WebView fallback) and 401 detection.
  Future<http.Response> get(Uri uri, {http.Client? client}) async {
    await init();
    final httpClient = client ?? http.Client();
    final response = await httpClient.get(
      uri,
      headers: getHeadersForUri(uri),
    );

    if (response.statusCode == 200 && !_isPastSeasonSignInPage(response.body)) {
      _storeCookiesFromResponse(uri.host, response.headers);
      return response;
    }

    // If direct HTTP returned 401 and we have an authenticated WebView session,
    // fetch the page through the WebView which holds the native HttpOnly cookies.
    if ((response.statusCode == 401 || _isPastSeasonSignInPage(response.body)) &&
        _hasWebViewSession &&
        _webViewController != null &&
        !kIsWeb) {
      final webViewHtml = await _fetchViaWebView(uri);
      if (webViewHtml != null && !_isPastSeasonSignInPage(webViewHtml)) {
        return http.Response(
          webViewHtml,
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      }
    }

    if (response.statusCode == 401 || _isPastSeasonSignInPage(response.body)) {
      // Session is not valid or has expired — clear auth state so UI is accurate
      await logout();
      throw BoundAuthRequiredException();
    }

    return response;
  }

  bool _isPastSeasonSignInPage(String body) {
    return body.contains('Sign in to see past seasons');
  }

  /// Register an authenticated WebViewController after interactive browser login.
  void registerAuthenticatedWebView(
    WebViewController controller, {
    String? label,
  }) {
    _webViewController = controller;
    _hasWebViewSession = true;
    _isVerifiedAuthenticated = true;
    _signedInEmail = label ?? 'Browser Session';
  }

  Future<String?> _fetchViaWebView(Uri uri) async {
    final controller = _webViewController;
    if (controller == null) return null;

    try {
      final completer = Completer<void>();

      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (url) {
            if (!completer.isCompleted) {
              completer.complete();
            }
          },
          onWebResourceError: (err) {
            if (err.isForMainFrame == true && !completer.isCompleted) {
              completer.complete();
            }
          },
        ),
      );

      await controller.loadRequest(uri);
      await completer.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () {},
      );

      final rawHtml = await controller.runJavaScriptReturningResult(
        'document.documentElement.outerHTML',
      );
      return decodeJsStringResult(rawHtml);
    } catch (e) {
      debugPrint('BoundAuthService._fetchViaWebView error: $e');
      return null;
    }
  }

  static String decodeJsStringResult(Object rawResult) {
    final str = rawResult.toString();
    if (str.startsWith('"') && str.endsWith('"')) {
      try {
        final decoded = jsonDecode(str);
        if (decoded is String) return decoded;
      } catch (_) {}
    }
    return str;
  }

  /// Set a raw Cookie header string manually (e.g. copied from browser DevTools)
  /// and verify it against a past-season Bound page.
  Future<void> setManualCookie(
    String rawCookie, {
    String? label,
    http.Client? client,
  }) async {
    await init();
    final trimmed = rawCookie.trim();
    if (trimmed.isEmpty) {
      throw Exception('Cookie cannot be empty.');
    }

    _cookiesByHost.clear();
    final normalized =
        trimmed.contains('=') ? trimmed : 'bound_session=$trimmed';
    _setCookieHeaderForHost('www.gobound.com', normalized);

    final httpClient = client ?? http.Client();
    final verifyResp = await httpClient.get(
      Uri.parse(_verificationUrl),
      headers: getHeadersForUri(Uri.parse(_verificationUrl)),
    );

    if (verifyResp.statusCode == 401 ||
        _isPastSeasonSignInPage(verifyResp.body)) {
      _cookiesByHost.clear();
      _isVerifiedAuthenticated = false;
      _signedInEmail = null;
      throw Exception(
        'The provided cookie was rejected by Bound (401). Please make sure you copied the full Cookie header while signed in on www.gobound.com.',
      );
    }

    _signedInEmail = label ?? 'Session Cookie';
    _isVerifiedAuthenticated = true;
    await _persistSession();
  }

  /// Clear stored Bound session cookies.
  Future<void> logout() async {
    _cookiesByHost.clear();
    _signedInEmail = null;
    _isVerifiedAuthenticated = false;
    _hasWebViewSession = false;
    _webViewController = null;
    try {
      if (!kIsWeb) {
        await WebViewCookieManager().clearCookies();
      }
    } catch (_) {}
    try {
      await _secureStorage.delete(key: _storageKeyCookies);
      await _secureStorage.delete(key: _storageKeyEmail);
    } catch (e) {
      debugPrint('BoundAuthService.logout error: $e');
    }
  }

  /// Authenticate with Bound using email and password via Bound's OIDC flow.
  Future<void> login({
    required String email,
    required String password,
    String? targetUrl,
    http.Client? client,
  }) async {
    await init();
    if (kIsWeb) {
      throw Exception(
        'Direct Bound login is blocked by browser CORS on Web. Please use a 2026-27 URL or run the import from the mobile/desktop app.',
      );
    }

    final httpClient = client ?? http.Client();
    _cookiesByHost.clear();
    _isVerifiedAuthenticated = false;
    _signedInEmail = null;

    // Always use a past-season URL with ?forcelogin=yes so OIDC redirects back
    // to a protected page that we can verify immediately.
    final forceLoginUri = Uri.parse('$_verificationUrl?forcelogin=yes');

    // Step 1: Request protected page with ?forcelogin=yes to initiate OIDC
    var currentUri = forceLoginUri;
    http.StreamedResponse streamed = await _sendManualRequest(
      httpClient,
      'GET',
      currentUri,
    );
    var response = await http.Response.fromStream(streamed);

    // Follow 302 redirects up to login.gobound.com/account/login
    int hops = 0;
    while (_isRedirect(response.statusCode) && hops < 10) {
      final location = response.headers['location'];
      if (location == null) break;
      currentUri = currentUri.resolve(location);
      streamed = await _sendManualRequest(httpClient, 'GET', currentUri);
      response = await http.Response.fromStream(streamed);
      hops++;
    }

    // Step 2: Submit email to /account/LoginEnterEmail on login.gobound.com
    final step1Doc = parse(response.body);
    final enterEmailForm =
        step1Doc.querySelector('form[action*="LoginEnterEmail"]');
    if (enterEmailForm == null) {
      throw Exception('Could not load Bound sign-in page.');
    }

    final enterEmailAction = enterEmailForm.attributes['action'] ?? '';
    final enterEmailToken = enterEmailForm
            .querySelector('input[name="__RequestVerificationToken"]')
            ?.attributes['value'] ??
        '';
    final enterEmailUri = currentUri.resolve(enterEmailAction);

    streamed = await _sendManualRequest(
      httpClient,
      'POST',
      enterEmailUri,
      bodyFields: {
        'UserName': 'EmailIsUserName',
        'Email': email.trim(),
        if (enterEmailToken.isNotEmpty)
          '__RequestVerificationToken': enterEmailToken,
      },
    );
    response = await http.Response.fromStream(streamed);

    currentUri = enterEmailUri;
    hops = 0;
    while (_isRedirect(response.statusCode) && hops < 10) {
      final location = response.headers['location'];
      if (location == null) break;
      currentUri = currentUri.resolve(location);
      streamed = await _sendManualRequest(httpClient, 'GET', currentUri);
      response = await http.Response.fromStream(streamed);
      hops++;
    }

    // Check if LoginEnterEmail failed (e.g. account not found or Google-only account)
    final step2Doc = parse(response.body);
    final passwordForm = step2Doc.querySelector('form[action*="/Account/Login"]');
    if (passwordForm == null) {
      final errMsg = _extractBoundFormError(step2Doc);
      if (errMsg != null) {
        throw Exception(errMsg);
      }
      throw Exception(
        'This Bound account does not use password sign-in (or was not found). Try "Sign In with Browser (Google / Apple)" instead.',
      );
    }

    final loginActionAttr =
        passwordForm.attributes['action'] ?? '/Account/Login?accounttype=select';
    final loginToken = passwordForm
            .querySelector('input[name="__RequestVerificationToken"]')
            ?.attributes['value'] ??
        '';
    final postLoginUri = currentUri.resolve(loginActionAttr);

    // Step 3: Submit email + password to /Account/Login
    streamed = await _sendManualRequest(
      httpClient,
      'POST',
      postLoginUri,
      bodyFields: {
        'UserName': 'EmailIsUserName',
        'Email': email.trim(),
        'Password': password,
        if (loginToken.isNotEmpty) '__RequestVerificationToken': loginToken,
      },
    );
    response = await http.Response.fromStream(streamed);

    // Follow redirects (e.g., to /connect/authorize/callback)
    currentUri = postLoginUri;
    hops = 0;
    while (_isRedirect(response.statusCode) && hops < 10) {
      final location = response.headers['location'];
      if (location == null) break;
      currentUri = currentUri.resolve(location);
      streamed = await _sendManualRequest(httpClient, 'GET', currentUri);
      response = await http.Response.fromStream(streamed);
      hops++;
    }

    // Step 4: Check if we received the OIDC form_post callback to www.gobound.com/signin-oidc
    var callbackDoc = parse(response.body);
    var oidcForm = callbackDoc.querySelector('form[action*="signin-oidc"]');

    // If Bound shows an intermediate form (such as account selection) before signin-oidc,
    // submit it if it's a non-password POST form.
    if (oidcForm == null) {
      final errMsg = _extractBoundFormError(callbackDoc);
      if (errMsg != null) {
        throw Exception(errMsg);
      }
      if (currentUri.path.toLowerCase().contains('loginwithpassword')) {
        throw Exception('Invalid Bound email or password.');
      }

      // Check if there is an auto-submit or account selection form that leads to callback
      final intermediateForm = callbackDoc.querySelector('form[method="post"]');
      final action = intermediateForm?.attributes['action'] ?? '';
      if (intermediateForm != null &&
          action.isNotEmpty &&
          !action.toLowerCase().contains('forgotpassword') &&
          !action.toLowerCase().contains('register') &&
          !action.toLowerCase().contains('passkey')) {
        final nextUri = currentUri.resolve(action);
        final fields = <String, String>{};
        for (final input in intermediateForm.querySelectorAll('input')) {
          final name = input.attributes['name'];
          final value = input.attributes['value'] ?? '';
          if (name != null && name.isNotEmpty) {
            fields[name] = value;
          }
        }
        streamed = await _sendManualRequest(
          httpClient,
          'POST',
          nextUri,
          bodyFields: fields,
        );
        response = await http.Response.fromStream(streamed);
        currentUri = nextUri;
        hops = 0;
        while (_isRedirect(response.statusCode) && hops < 10) {
          final location = response.headers['location'];
          if (location == null) break;
          currentUri = currentUri.resolve(location);
          streamed = await _sendManualRequest(httpClient, 'GET', currentUri);
          response = await http.Response.fromStream(streamed);
          hops++;
        }
        callbackDoc = parse(response.body);
        oidcForm = callbackDoc.querySelector('form[action*="signin-oidc"]');
      }
    }

    if (oidcForm == null) {
      throw Exception(
        'Bound sign-in required an extra verification step (${currentUri.path}). Please use "Sign In with Browser" to complete sign-in.',
      );
    }

    final oidcAction = oidcForm.attributes['action']!;
    final oidcUri = currentUri.resolve(oidcAction);
    final oidcFields = <String, String>{};

    for (final input in oidcForm.querySelectorAll('input[type="hidden"]')) {
      final name = input.attributes['name'];
      final value = input.attributes['value'] ?? '';
      if (name != null && name.isNotEmpty) {
        oidcFields[name] = value;
      }
    }

    streamed = await _sendManualRequest(
      httpClient,
      'POST',
      oidcUri,
      bodyFields: oidcFields,
    );
    response = await http.Response.fromStream(streamed);

    currentUri = oidcUri;
    hops = 0;
    while (_isRedirect(response.statusCode) && hops < 10) {
      final location = response.headers['location'];
      if (location == null) break;
      currentUri = currentUri.resolve(location);
      streamed = await _sendManualRequest(httpClient, 'GET', currentUri);
      response = await http.Response.fromStream(streamed);
      hops++;
    }

    // Step 5: Verify that www.gobound.com actually accepts the session on a past-season page
    final verifyResp = await httpClient.get(
      Uri.parse(_verificationUrl),
      headers: getHeadersForUri(Uri.parse(_verificationUrl)),
    );
    _storeCookiesFromResponse('www.gobound.com', verifyResp.headers);

    if (verifyResp.statusCode == 401 ||
        _isPastSeasonSignInPage(verifyResp.body)) {
      _cookiesByHost.clear();
      throw Exception(
        'Bound session verification failed (HTTP ${verifyResp.statusCode}). Please try "Sign In with Browser".',
      );
    }

    _signedInEmail = email.trim();
    _isVerifiedAuthenticated = true;
    await _persistSession();
  }

  String? _extractBoundFormError(Document doc) {
    for (final selector in [
      '.field-error:not(.d-none)',
      '.validation-summary-errors',
      '.field-validation-error',
    ]) {
      for (final el in doc.querySelectorAll(selector)) {
        final text = el.text.trim();
        if (text.isNotEmpty) {
          return text;
        }
      }
    }
    return null;
  }

  bool _isRedirect(int statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

  Future<http.StreamedResponse> _sendManualRequest(
    http.Client client,
    String method,
    Uri uri, {
    Map<String, String>? bodyFields,
  }) async {
    final request = http.Request(method, uri)..followRedirects = false;
    request.headers.addAll(getHeadersForUri(uri));
    if (bodyFields != null) {
      request.bodyFields = bodyFields;
    }
    final response = await client.send(request);
    _storeCookiesFromResponse(uri.host, response.headers);
    return response;
  }

  void _storeCookiesFromResponse(String host, Map<String, String> headers) {
    final setCookieHeader = headers['set-cookie'];
    if (setCookieHeader == null || setCookieHeader.isEmpty) return;

    final hostCookies = _cookiesByHost.putIfAbsent(host, () => {});
    // Split multiple Set-Cookie headers without splitting inside Expires=Sun, 08 Nov...
    final cookieStrings = setCookieHeader.split(
      RegExp(r',(?=\s*[A-Za-z0-9_\-\.]+\s*=)'),
    );

    for (final raw in cookieStrings) {
      final firstPart = raw.split(';').first.trim();
      final eqIdx = firstPart.indexOf('=');
      if (eqIdx <= 0) continue;
      final name = firstPart.substring(0, eqIdx).trim();
      final value = firstPart.substring(eqIdx + 1).trim();
      if (value.isEmpty) {
        hostCookies.remove(name);
      } else {
        hostCookies[name] = value;
      }
    }
  }

  void _setCookieHeaderForHost(String host, String cookieHeader) {
    final hostCookies = _cookiesByHost.putIfAbsent(host, () => {});
    for (final part in cookieHeader.split(';')) {
      final trimmed = part.trim();
      final eqIdx = trimmed.indexOf('=');
      if (eqIdx <= 0) continue;
      final name = trimmed.substring(0, eqIdx).trim();
      final value = trimmed.substring(eqIdx + 1).trim();
      if (value.isNotEmpty) {
        hostCookies[name] = value;
      }
    }
  }

  String _getCookieHeaderForHost(String host) {
    final hostCookies = _cookiesByHost[host];
    if (hostCookies == null || hostCookies.isEmpty) return '';
    return hostCookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Future<void> _persistSession() async {
    try {
      final cookieStr = _getCookieHeaderForHost('www.gobound.com');
      if (cookieStr.isNotEmpty) {
        await _secureStorage.write(key: _storageKeyCookies, value: cookieStr);
      }
      if (_signedInEmail != null) {
        await _secureStorage.write(
          key: _storageKeyEmail,
          value: _signedInEmail,
        );
      }
    } catch (e) {
      debugPrint('BoundAuthService._persistSession error: $e');
    }
  }
}
