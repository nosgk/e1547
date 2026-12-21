import 'package:e1547/account/account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() {
  group('allowsCookieCaptureNavigation', () {
    test('allows main frame only on same host over HTTPS', () {
      expect(
        allowsCookieCaptureNavigation(
          'https://e621.net',
          const NavigationRequest(
            url: 'https://e621.net/posts',
            isMainFrame: true,
          ),
        ),
        isTrue,
      );
      expect(
        allowsCookieCaptureNavigation(
          'https://e621.net',
          const NavigationRequest(
            url: 'http://e621.net/posts',
            isMainFrame: true,
          ),
        ),
        isFalse,
      );
      expect(
        allowsCookieCaptureNavigation(
          'https://e621.net',
          const NavigationRequest(
            url: 'https://evil.example/steal',
            isMainFrame: true,
          ),
        ),
        isFalse,
      );
    });

    test('allows HTTPS Cloudflare subframes and rejects arbitrary hosts', () {
      expect(
        allowsCookieCaptureNavigation(
          'https://e621.net',
          const NavigationRequest(
            url: 'https://challenges.cloudflare.com/cdn-cgi/challenge',
            isMainFrame: false,
          ),
        ),
        isTrue,
      );
      expect(
        allowsCookieCaptureNavigation(
          'https://e621.net',
          const NavigationRequest(
            url: 'https://tracker.example/pixel',
            isMainFrame: false,
          ),
        ),
        isFalse,
      );
    });
  });
}
