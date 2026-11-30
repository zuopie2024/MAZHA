import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/widgets/rating_badges.dart';

void main() {
  group('rankedRatings', () {
    test('orders by preference: 豆瓣 → IMDb → Trakt → TMDB', () {
      final List<RatingValue> ranked = rankedRatings(<RatingValue>[
        const RatingValue(source: RatingSource.tmdb, score: '8.4'),
        const RatingValue(source: RatingSource.trakt, score: '82%'),
        const RatingValue(source: RatingSource.imdb, score: '8.8'),
        const RatingValue(source: RatingSource.douban, score: '9.3', votes: 500),
      ]);
      expect(
        ranked.map((RatingValue v) => v.source).toList(),
        <RatingSource>[
          RatingSource.douban,
          RatingSource.imdb,
          RatingSource.trakt,
          RatingSource.tmdb,
        ],
      );
    });

    test('drops sources without a score', () {
      final List<RatingValue> ranked = rankedRatings(<RatingValue>[
        const RatingValue(source: RatingSource.imdb, score: ''),
        const RatingValue(source: RatingSource.tmdb, score: '7.1'),
      ]);
      expect(ranked.length, 1);
      expect(ranked.single.source, RatingSource.tmdb);
    });

    test('douban under 10 votes is not trustworthy', () {
      final List<RatingValue> ranked = rankedRatings(<RatingValue>[
        const RatingValue(source: RatingSource.douban, score: '9.1', votes: 9),
      ]);
      expect(ranked, isEmpty);
    });

    test('never converts between scales', () {
      final RatingValue imdb = const RatingValue(source: RatingSource.imdb, score: '8.8');
      final RatingValue percent = const RatingValue(source: RatingSource.rtCritics, score: '87%');
      expect(imdb.score, '8.8');
      expect(percent.score, '87%');
    });

    test('RatingValue.tmdb always keeps one decimal', () {
      expect(const RatingValue(source: RatingSource.tmdb, score: '8').score, '8');
      expect(RatingValue.tmdb(8).score, '8.0');
      expect(RatingValue.tmdb(8.44).score, '8.4');
    });
  });

  group('RatingBadgeRow', () {
    Widget host(Widget child, double width) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, child: child),
      ),
    );

    testWidgets('renders the primary rating on a narrow card', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          const RatingBadgeRow(
            values: <RatingValue>[
              RatingValue(source: RatingSource.douban, score: '9.3', votes: 500),
              RatingValue(source: RatingSource.imdb, score: '8.8'),
              RatingValue(source: RatingSource.tmdb, score: '8.4'),
            ],
            fontSize: 10,
          ),
          60,
        ),
      );
      expect(find.text('豆瓣'), findsOneWidget);
      expect(find.text('9.3'), findsOneWidget);
      expect(find.text('IMDb'), findsNothing);
    });

    testWidgets('shows every rating when there is room', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          const RatingBadgeRow(
            values: <RatingValue>[
              RatingValue(source: RatingSource.douban, score: '9.3', votes: 500),
              RatingValue(source: RatingSource.imdb, score: '8.8'),
              RatingValue(source: RatingSource.tmdb, score: '8.4'),
            ],
            fontSize: 12,
          ),
          600,
        ),
      );
      expect(find.text('豆瓣'), findsOneWidget);
      expect(find.text('IMDb'), findsOneWidget);
      expect(find.text('TMDB'), findsOneWidget);
    });

    testWidgets('is empty when nothing is renderable', (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          const RatingBadgeRow(values: <RatingValue>[], fontSize: 12),
          300,
        ),
      );
      expect(find.byType(RatingBadge), findsNothing);
    });

    testWidgets('keeps a single line (no wrap) and never clips the first score',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        host(
          const RatingBadgeRow(
            values: <RatingValue>[
              RatingValue(source: RatingSource.imdb, score: '8.8'),
              RatingValue(source: RatingSource.letterboxd, score: '4.2'),
            ],
            fontSize: 12,
          ),
          90,
        ),
      );
      final Size size = tester.getSize(find.byType(RatingBadgeRow));
      expect(size.height, lessThan(30));
      expect(find.text('8.8'), findsOneWidget);
    });
  });
}
