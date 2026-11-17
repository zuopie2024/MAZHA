import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aliyun_errors.dart';
import 'package:m3_catvod/catvod/aliyun_pan.dart';

void main() {
  group('code classification', () {
    test('token problems are session errors', () {
      expect(aliyunErrorKindOf('AccessTokenInvalid'), AliyunErrorKind.session);
      expect(aliyunErrorKindOf('AccessTokenExpired'), AliyunErrorKind.session);
      expect(aliyunErrorKindOf('invalid_grant'), AliyunErrorKind.session);
      expect(aliyunErrorKeyOf('AccessTokenInvalid'), 'pan.errSession');
    });

    test('share problems are told apart from file problems', () {
      expect(aliyunErrorKindOf('ShareLinkExpired'), AliyunErrorKind.shareExpired);
      expect(aliyunErrorKindOf('ShareLink.Forbidden'),
          AliyunErrorKind.shareExpired);
      expect(aliyunErrorKindOf('NotFound'), AliyunErrorKind.fileMissing);
      expect(aliyunErrorKindOf('ForbiddenFile'), AliyunErrorKind.noPermission);
      expect(aliyunErrorKeyOf('NotFound'), 'pan.errFileMissing');
      expect(aliyunErrorKeyOf('ForbiddenFile'), 'pan.errNoPermission');
    });

    test('quota and throttling have their own messages', () {
      expect(aliyunErrorKindOf('SpaceExceeded'), AliyunErrorKind.noSpace);
      expect(aliyunErrorKindOf('QuotaExhausted'), AliyunErrorKind.noSpace);
      expect(aliyunErrorKindOf('TooManyRequests'), AliyunErrorKind.busy);
      expect(aliyunErrorKeyOf('SpaceExceeded'), 'pan.errNoSpace');
      expect(aliyunErrorKeyOf('Throttling'), 'pan.errBusy');
    });

    test('unknown codes fall through instead of being mislabelled', () {
      expect(aliyunErrorKindOf('SomeBrandNewCode'), isNull);
      expect(aliyunErrorKeyOf('SomeBrandNewCode'), isNull);
      expect(aliyunErrorKindOf(''), isNull);
      expect(aliyunErrorKindOf('   '), isNull);
    });
  });

  group('aliyunPanErrorOf', () {
    test('expired token maps to session, not to a file error', () {
      final ({String? key, String code})? mapped = aliyunPanErrorOf(
        const AliyunPanException('AccessTokenExpired', 'expired'),
      );
      expect(mapped, isNotNull);
      expect(mapped!.key, 'pan.errSession');
      expect(mapped.code, 'AccessTokenExpired');
    });

    test('throttling is busy, not a login problem', () {
      final ({String? key, String code})? mapped = aliyunPanErrorOf(
        const AliyunPanException('TooManyRequests', 'slow down'),
      );
      expect(mapped!.key, 'pan.errBusy');
      expect(
        const AliyunPanException('TooManyRequests', 'slow down').needsLogin,
        isFalse,
      );
    });

    test('categorised code maps to its own message', () {
      final ({String? key, String code})? mapped = aliyunPanErrorOf(
        const AliyunPanException('SpaceExceeded', 'full'),
      );
      expect(mapped!.key, 'pan.errNoSpace');
    });

    test('unknown code keeps the raw code and no key', () {
      final ({String? key, String code})? mapped =
          aliyunPanErrorOf(const AliyunPanException('Weird', 'x'));
      expect(mapped!.key, isNull);
      expect(mapped.code, 'Weird');
    });

    test('non-Aliyun exceptions are ignored here', () {
      expect(aliyunPanErrorOf(StateError('boom')), isNull);
    });
  });
}
