/// `setUser` / `clearUser` and the `X-External-Id` header they control (T-047).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  (TrackCoreClient, FakeAdapter) client([
    List<Object> replies = const [],
    TrackCoreCacheOptions cacheOptions = const TrackCoreCacheOptions(),
  ]) {
    final adapter = FakeAdapter([...replies]);
    final c = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      baseUrl: Uri.parse('https://api.trackcore.app'),
      httpAdapter: adapter,
      retryPolicy: TrackCoreRetryPolicy.none(),
      cacheOptions: cacheOptions,
    );
    addTearDown(c.close);
    return (c, adapter);
  }

  /// The header, read off the request the adapter was actually handed.
  String? headerOf(TrackCoreRawRequest request) =>
      request.headers['x-external-id'];

  /// The one file in `lib/` allowed to know about an external_id refusal.
  const home = 'lib/src/auth/external_id.dart';

  /// `lib/**.dart`, each as its lines with whole-line comments blanked.
  ///
  /// Line-level stripping, as in the other source-rules tests in this
  /// package (`decimal_test.dart`, `nutrition_document_test.dart`): a rule
  /// described in a doc comment must not read as a breach of it.
  List<(String, List<String>)> libSources() {
    final sources = <(String, List<String>)>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      sources.add((
        entity.path.replaceAll(r'\', '/'),
        <String>[
          for (final line in entity.readAsLinesSync())
            if (line.trimLeft().startsWith('//')) '' else line,
        ],
      ));
    }
    sources.sort((a, b) => a.$1.compareTo(b.$1));
    return sources;
  }

  group('the header', () {
    test('is absent until setUser, then carries the exact id', () async {
      final (c, adapter) = client([
        FakeReply.fixture(200, Fixtures.searchApple),
        FakeReply.fixture(200, Fixtures.searchApple),
      ]);

      expect(c.externalId, isNull);
      await c.foods.search('apple');
      expect(adapter.sent.single.headers.containsKey('x-external-id'), isFalse,
          reason: 'an anonymous call must send no header at all. A blank one '
              'would not be refused — the gateway cannot tell blank from '
              'absent and reads both as "provision nobody" — but omitting it '
              'says so unambiguously at the wire, and keeps saying it if the '
              'blank case is ever tightened');

      c.setUser('firebase_uid_8Kq2');
      expect(c.externalId, 'firebase_uid_8Kq2');
      await c.foods.search('apple');
      expect(headerOf(adapter.sent[1]), 'firebase_uid_8Kq2');
    });

    test('goes away again on clearUser, and switches on a second setUser',
        () async {
      final (c, adapter) = client([
        FakeReply.fixture(200, Fixtures.searchApple),
        FakeReply.fixture(200, Fixtures.searchApple),
        FakeReply.fixture(200, Fixtures.searchApple),
      ]);

      c.setUser('user_a');
      await c.foods.search('apple');
      c.setUser('user_b');
      await c.foods.search('apple');
      c.clearUser();
      await c.foods.search('apple');

      expect(headerOf(adapter.sent[0]), 'user_a');
      expect(headerOf(adapter.sent[1]), 'user_b');
      expect(adapter.sent[2].headers.containsKey('x-external-id'), isFalse);
      expect(c.externalId, isNull);
    });

    test('rides every path: the cacheable read, the 304, the probe and a POST',
        () async {
      const etag = 'W/"1d0ff0a209171ea4827de46a0acd2d67"';
      final (c, adapter) = client(
        [
          FakeReply.fixture(200, Fixtures.foodDetail, headers: {'etag': etag}),
          FakeReply.notModified(etag: etag),
          FakeReply.fixture(200, Fixtures.healthz),
          FakeReply.json(200, '{"status":"ok","is_product_label":false,'
              '"food":null}'),
        ],
        // ttl: zero makes the second read revalidate rather than hit, so the
        // If-None-Match request is one of the four under test.
        const TrackCoreCacheOptions(ttl: Duration.zero),
      );
      c.setUser('user_everywhere');

      await c.foods.get(Fixtures.appleFoodId);
      await c.foods.get(Fixtures.appleFoodId);
      await c.health();
      await c.label.extract(Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]));

      expect(adapter.sent, hasLength(4));
      for (final request in adapter.sent) {
        expect(headerOf(request), 'user_everywhere',
            reason: '${request.method} ${request.uri.path} lost the header');
      }
      expect(adapter.sent[1].headers['if-none-match'], etag,
          reason: 'the second read must be the revalidating one');
      // The POST path builds its headers separately from the GET path; this is
      // the assertion that proves both were changed.
      expect(adapter.sent.last.method, 'POST');
      expect(adapter.sent.last.headers['content-type'],
          startsWith('multipart/form-data'));
    });

    test('is emitted under exactly the public header name, lower-cased',
        () async {
      // Two rules that pull in opposite directions, bound together here so
      // neither can drift (SDK-C9, BUG-029):
      //
      //  * `TrackCoreExternalId.headerName` is the canonical cross-SDK
      //    spelling and must stay character-identical to the JavaScript and
      //    React Native `EXTERNAL_ID_HEADER`;
      //  * `TrackCoreRawRequest.headers` keys are lower-case by this SDK's
      //    own contract, which the default adapters rely on.
      //
      // So the emitted key must be the public name and nothing else — same
      // name ignoring case, lower-case in fact. Retyping the wire key instead
      // of deriving it would pass the first assertion and fail the second
      // only by luck.
      expect(TrackCoreExternalId.headerName, 'X-External-Id');

      final (c, adapter) = client([FakeReply.fixture(200, Fixtures.healthz)]);
      c.setUser('user_header_name');
      await c.health();

      final keys = adapter.sent.single.headers.keys.toList();
      final emitted = keys
          .where((key) =>
              key.toLowerCase() == TrackCoreExternalId.headerName.toLowerCase())
          .toList();
      expect(emitted, hasLength(1),
          reason: 'exactly one header carries the end user; got $keys');
      expect(emitted.single, equalsIgnoringCase(TrackCoreExternalId.headerName),
          reason: 'the wire key must be the public constant, not a second '
              'string that happens to look like it');
      expect(emitted.single, TrackCoreExternalId.headerName.toLowerCase(),
          reason: 'TrackCoreRawRequest.headers keys are lower-case by '
              'contract, so the canonical spelling is folded at this boundary '
              'and nowhere else');
      expect(adapter.sent.single.headers[emitted.single], 'user_header_name');
    });
  });

  group('validation', () {
    /// Asserts that [externalId] is refused locally, and returns the refusal.
    ///
    /// Local means local: the adapter must have been handed nothing at all,
    /// and the user that was set before the call must still be set after it.
    TrackCoreValidationException refused(
      TrackCoreClient c,
      FakeAdapter adapter,
      String externalId,
    ) {
      final before = c.externalId;
      TrackCoreValidationException? caught;
      try {
        c.setUser(externalId);
      } on TrackCoreValidationException catch (error) {
        caught = error;
      }
      expect(caught, isNotNull, reason: 'setUser should have thrown');
      expect(adapter.sent, isEmpty, reason: 'no request may be made');
      expect(c.externalId, before,
          reason: 'a refused id must leave the previous one in place');
      return caught!;
    }

    test('refuses a padded id rather than trimming it', () {
      final (c, adapter) = client();
      for (final padded in <String>[' alice', 'alice ', '\talice', 'alice\n']) {
        final error = refused(c, adapter, padded);
        expect(error.code, TrackCoreErrorCode.invalidRequest,
            reason: 'the row the gateway would have answered with');
        expect(error.reason, TrackCoreExternalId.reasonUntrimmed);
        expect(error.field, 'external_id');
        expect(error.requestId, isNull);
      }
      // Whitespace-only is a padding failure too, not an emptiness one: that
      // is the order the gateway checks in.
      expect(refused(c, adapter, '   ').reason,
          TrackCoreExternalId.reasonUntrimmed);
    });

    test('refuses an empty id, and says to use clearUser instead', () {
      final (c, adapter) = client();
      final error = refused(c, adapter, '');
      expect(error.reason, TrackCoreExternalId.reasonEmpty);
      expect(error.code, TrackCoreErrorCode.invalidRequest);
      expect(error.message, contains('clearUser'),
          reason: 'the message should point at the method that does this');
    });

    test('refuses a non-ASCII id, naming the reason', () {
      final (c, adapter) = client();
      for (final value in <String>['user_café', 'пользователь', 'user_🍎']) {
        final error = refused(c, adapter, value);
        expect(error.reason, TrackCoreExternalId.reasonNotAscii);
        expect(error.code, TrackCoreErrorCode.invalidRequest);
      }
      // A control character is outside 0x20–0x7E as well, and a newline in a
      // header value is header injection.
      expect(refused(c, adapter, 'user\u0001').reason,
          TrackCoreExternalId.reasonNotAscii);
      expect(refused(c, adapter, 'user\u007f').reason,
          TrackCoreExternalId.reasonNotAscii);
    });

    test('takes 255 runes and refuses 256', () async {
      final (c, adapter) = client([FakeReply.fixture(200, Fixtures.healthz)]);

      final longest = 'u' * TrackCoreExternalId.maxLength;
      c.setUser(longest);
      expect(c.externalId, longest);
      await c.health();
      expect(headerOf(adapter.sent.single), longest);

      final tooLong = 'u' * (TrackCoreExternalId.maxLength + 1);
      expect(
        () => c.setUser(tooLong),
        throwsA(isA<TrackCoreValidationException>().having(
            (e) => e.reason, 'reason', TrackCoreExternalId.reasonTooLong)),
      );
      expect(c.externalId, longest, reason: 'the valid id must survive');
    });

    test('measures length in runes, not UTF-16 code units', () {
      final (c, adapter) = client();

      // 255 astral characters: 255 runes, but 510 UTF-16 code units. A length
      // check written as `.length` would call this too long. It is not — it
      // is refused one rule later, for not being ASCII, and the message is
      // how we can tell which rule fired.
      final astral = '𝄞' * TrackCoreExternalId.maxLength;
      expect(astral.length, 510);
      expect(astral.runes.length, TrackCoreExternalId.maxLength);

      expect(refused(c, adapter, astral).reason,
          TrackCoreExternalId.reasonNotAscii,
          reason: 'the rune count passed; only the ASCII rule may reject it. '
              'A `.length` check would have called this 510 and too long');

      // 256 astral characters is over the limit on runes as well, and the
      // length rule is checked first.
      expect(refused(c, adapter, '𝄞' * 256).reason,
          TrackCoreExternalId.reasonTooLong);
    });

    test('the reason slugs are the exact strings the other SDKs use', () {
      // Shared verbatim with the JavaScript and React Native SDKs (SDK-C9),
      // where they are `ConfigurationError.reason`. Asserting the literals is
      // the whole point: renaming a constant must not quietly change a string
      // three SDKs branch on.
      expect(TrackCoreExternalId.reasonUntrimmed, 'external_id_untrimmed');
      expect(TrackCoreExternalId.reasonEmpty, 'external_id_empty');
      expect(TrackCoreExternalId.reasonTooLong, 'external_id_too_long');
      expect(TrackCoreExternalId.reasonNotAscii, 'external_id_not_ascii');
      // JavaScript has a fifth, `external_id_not_a_string`, for an untyped
      // caller passing a number. `setUser(String)` makes that unreachable in
      // Dart, so four is parity and not a gap.
    });

    test('TrackCoreExternalId.checked is the same decision, reusable', () {
      // A customer validating an id before a sign-in form is submitted gets
      // the identical answer, without constructing a client.
      expect(TrackCoreExternalId.checked('user_123'), 'user_123');
      expect(() => TrackCoreExternalId.checked(' user_123'),
          throwsA(isA<TrackCoreValidationException>()));
    });
  });

  group('source rules', () {
    // `TrackCoreValidationException.reason` exists for the external_id
    // refusals and for nothing else until somebody deliberately widens it:
    // its own doc comment promises `null` "wherever `code` alone already says
    // everything", and the other ten validations in this package keep that
    // promise. Nothing enforced it, so a copy-pasted validation block could
    // put an `external_id_*` slug on a foods query and the suite would stay
    // green (BUG-027). These two rules are the enforcement.

    test('the four reason slugs appear nowhere in lib/ but $home', () {
      final slugs = <String>[
        TrackCoreExternalId.reasonUntrimmed,
        TrackCoreExternalId.reasonEmpty,
        TrackCoreExternalId.reasonTooLong,
        TrackCoreExternalId.reasonNotAscii,
      ];
      final offenders = <String>[];
      for (final (path, lines) in libSources()) {
        if (path == home) continue;
        for (var i = 0; i < lines.length; i++) {
          if (slugs.any(lines[i].contains)) {
            offenders.add('$path:${i + 1}: ${lines[i].trim()}');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: 'An external_id slug outside $home means some other '
            'validation is reporting an external_id refusal. A customer '
            'branching on `reason` across SDKs would get a slug that means '
            'nothing for that call, and the JavaScript SDK would never '
            'produce it for the same one (SDK-C9).',
      );
    });

    test('no TrackCoreValidationException outside $home passes a reason', () {
      // Stronger than the slug rule above: this one also catches a *new* slug
      // invented for an unrelated parameter. Scanned structurally — from each
      // construction to the line that closes its argument list — so that the
      // unrelated `reason:` arguments elsewhere in lib/ are not swept up.
      final offenders = <String>[];
      final closes = RegExp(r'\);\s*$');
      final passesReason = RegExp(r'\breason\s*:');
      for (final (path, lines) in libSources()) {
        if (path == home) continue;
        for (var i = 0; i < lines.length; i++) {
          if (!lines[i].contains('TrackCoreValidationException(')) continue;
          for (var j = i; j < lines.length; j++) {
            if (passesReason.hasMatch(lines[j])) {
              offenders.add('$path:${j + 1}: ${lines[j].trim()}');
            }
            if (closes.hasMatch(lines[j].trimRight())) break;
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: 'T-047 acceptance criterion 7: `reason` is null on every '
            'validation in this SDK except the four external_id refusals. '
            'Widening it is a deliberate act — do it in the field\'s doc '
            'comment and across the other SDKs, not by copy-paste.',
      );
    });

    test('the unrelated ReconciliationReason is not swept up', () {
      // `EnergyReconciliation.reason` is a ReconciliationReason and has
      // nothing to do with a refusal slug, so `lib/src/models/food.dart`
      // carries a `reason:` argument that both rules above must leave alone.
      // A guard that cried wolf on it would be deleted within the week, so
      // its continued presence is part of what is under test: the two rules
      // pass with this decoy in the tree, not because the tree is clean of
      // `reason:` entirely.
      final food = File('lib/src/models/food.dart').readAsStringSync();
      expect(food, contains('reason: ReconciliationReason.'),
          reason: 'the decoy moved; check the two rules above still have '
              'something to be careful of before trusting them');
      expect(food, isNot(contains('TrackCoreValidationException')),
          reason: 'and that it is still not a validation refusal');
    });
  });

  group('against the shared contract fixture', () {
    // `sdks/identity-contract.json` is the one place the header name, the
    // length limit, the code-point bounds and the four reason slugs are
    // written down for all three SDKs. Until it existed, slug parity rested
    // on three teams independently typing the same literals and nothing
    // cross-checking them: renaming a slug in the JavaScript SDK and its own
    // suite left both green while this one drifted (BUG-029).
    //
    // The literal assertions in `validation` above stay exactly as they were.
    // This is a second, independent binding — they pin the constants to the
    // strings, these pin them to the shared file — and not a replacement.
    final fixture = File('../identity-contract.json');
    final hasFixture = fixture.existsSync();
    final contract = hasFixture
        ? jsonDecode(fixture.readAsStringSync()) as Map<String, Object?>
        : const <String, Object?>{};
    final reasons = hasFixture
        ? contract['reasons']! as Map<String, Object?>
        : const <String, Object?>{};

    group(
      'sdks/identity-contract.json',
      skip: hasFixture
          ? null
          : 'sdks/identity-contract.json is not in this checkout',
      () {
        test('the header name and the three bounds are the contract ones', () {
          expect(TrackCoreExternalId.headerName, contract['headerName'],
              reason: 'the canonical cross-SDK spelling');
          expect(TrackCoreExternalId.maxLength, contract['maxCodePoints']);
          expect(TrackCoreExternalId.minRune, contract['minCodePoint']);
          expect(TrackCoreExternalId.maxRune, contract['maxCodePointValue']);
        });

        test('the four slug constants are the contract ones', () {
          expect(reasons, hasLength(4),
              reason: 'the contract grew or lost a shared slug; this SDK has '
                  'four and the fifth is marked JavaScript-only');
          expect(TrackCoreExternalId.reasonUntrimmed, reasons['untrimmed']);
          expect(TrackCoreExternalId.reasonEmpty, reasons['empty']);
          expect(TrackCoreExternalId.reasonTooLong, reasons['tooLong']);
          expect(TrackCoreExternalId.reasonNotAscii, reasons['notAscii']);
        });

        test('the refusals actually thrown carry the contract slugs', () {
          // The constants could agree with the contract while `checked` threw
          // a different one, so read the slug off the exception rather than
          // off the constant. This is what a customer branches on.
          String? reasonOf(String externalId) {
            try {
              TrackCoreExternalId.checked(externalId);
            } on TrackCoreValidationException catch (error) {
              return error.reason;
            }
            return null;
          }

          expect(reasonOf(' alice'), reasons['untrimmed']);
          expect(reasonOf(''), reasons['empty']);
          expect(reasonOf('u' * (TrackCoreExternalId.maxLength + 1)),
              reasons['tooLong']);
          expect(reasonOf('user_café'), reasons['notAscii']);
        });

        test('the JavaScript-only fifth slug is unreachable here', () {
          // `external_id_not_a_string` guards an untyped caller passing a
          // number. `setUser(String)` rules that out at compile time, so Dart
          // has four and not five on purpose — the contract records the
          // asymmetry as correct, and this asserts the slug has not quietly
          // been adopted anyway.
          final jsOnly = (contract['javascriptOnlyReasons']!
              as Map<String, Object?>)['notAString']! as String;
          expect(reasons.values, isNot(contains(jsOnly)));
          expect(
            <String>[
              TrackCoreExternalId.reasonUntrimmed,
              TrackCoreExternalId.reasonEmpty,
              TrackCoreExternalId.reasonTooLong,
              TrackCoreExternalId.reasonNotAscii,
            ],
            isNot(contains(jsOnly)),
          );
          // It is *named* in a doc comment in $home — "JavaScript has a
          // fifth … its absence is parity, not an omission" — and that is
          // exactly right. What must not happen is it becoming a value this
          // SDK throws, so the search is of code with the comments stripped.
          final inCode = <String>[];
          for (final (path, lines) in libSources()) {
            for (var i = 0; i < lines.length; i++) {
              if (lines[i].contains(jsOnly)) {
                inCode.add('$path:${i + 1}: ${lines[i].trim()}');
              }
            }
          }
          expect(inCode, isEmpty,
              reason: 'the fifth slug may be documented in lib/, never '
                  'thrown from it: setUser(String) makes it unreachable');
        });

        test('the emitted header key is the contract name, lower-cased',
            () async {
          final (c, adapter) = client([
            FakeReply.fixture(200, Fixtures.healthz),
          ]);
          c.setUser('user_contract');
          await c.health();

          final name = contract['headerName']! as String;
          expect(adapter.sent.single.headers[name.toLowerCase()],
              'user_contract');
          expect(adapter.sent.single.headers.keys, isNot(contains(name)),
              reason: 'TrackCoreRawRequest.headers keys are lower-case by '
                  'contract; the canonical spelling is the public constant, '
                  'not the wire key');
        });
      },
    );
  });
}
