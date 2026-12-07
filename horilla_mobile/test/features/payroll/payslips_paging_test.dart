/// The payslip list loads a page at a time and starts again when searched.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/features/payroll/data/payroll_api.dart';

import 'fake_payroll_server.dart';

ProviderContainer containerFor(FakePayrollServer server) {
  final container = ProviderContainer(
    overrides: [payrollApiProvider.overrideWithValue(server.api)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('paging', () {
    test('the first page brings twenty and says there is more', () async {
      final server = FakePayrollServer();
      final container = containerFor(server);

      final list = await container.read(payslipsProvider.future);

      expect(list.items, hasLength(20));
      expect(list.hasMore, isTrue);
      expect(list.total, 45);
      expect(server.requests, [(page: 1, search: '')]);
    });

    test('loading more adds the next page until none is left', () async {
      final server = FakePayrollServer();
      final container = containerFor(server);
      await container.read(payslipsProvider.future);
      final controller = container.read(payslipsProvider.notifier);

      await controller.loadMore();
      expect(container.read(payslipsProvider).value!.items, hasLength(40));

      await controller.loadMore();
      final last = container.read(payslipsProvider).value!;
      expect(last.items, hasLength(45));
      expect(last.hasMore, isFalse);

      await controller.loadMore();
      expect(
        server.requests.map((r) => r.page),
        [1, 2, 3],
        reason: 'nothing is asked for once the end is reached',
      );
    });

    test('the list stays newest first as pages are added', () async {
      final server = FakePayrollServer();
      final container = containerFor(server);
      await container.read(payslipsProvider.future);
      await container.read(payslipsProvider.notifier).loadMore();

      final ends = container
          .read(payslipsProvider)
          .value!
          .items
          .map((p) => p.endDate)
          .toList();
      expect(ends, [...ends]..sort((a, b) => b.compareTo(a)));
    });

    test('a row the server repeats is not shown twice', () async {
      final server = FakePayrollServer(overlap: 3);
      final container = containerFor(server);
      await container.read(payslipsProvider.future);
      await container.read(payslipsProvider.notifier).loadMore();

      final ids = container
          .read(payslipsProvider)
          .value!
          .items
          .map((p) => p.id)
          .toList();
      expect(ids.toSet(), hasLength(ids.length));
      expect(ids, hasLength(40));
    });

    test('asking twice at once fetches the page once', () async {
      final server = FakePayrollServer(holdPage: 2);
      final container = containerFor(server);
      await container.read(payslipsProvider.future);
      final controller = container.read(payslipsProvider.notifier);

      final first = controller.loadMore();
      final second = controller.loadMore();
      await pumpEventQueue();
      server.release();
      await Future.wait([first, second]);

      expect(server.requests.where((r) => r.page == 2), hasLength(1));
      expect(container.read(payslipsProvider).value!.items, hasLength(40));
    });
  });

  group('search', () {
    test('starts again from the first page, with the term sent', () async {
      final server = FakePayrollServer();
      final container = containerFor(server);
      await container.read(payslipsProvider.future);
      await container.read(payslipsProvider.notifier).loadMore();

      container.read(payslipSearchProvider.notifier).update('Raman');
      final list = await container.read(payslipsProvider.future);

      expect(server.requests.last, (page: 1, search: 'raman'));
      expect(list.total, 15);
      expect(list.items, hasLength(15));
      expect(list.items.every((p) => p.employeeName == 'Priya Raman'), isTrue);
    });

    test('finds a payslip by badge ID too', () async {
      final server = FakePayrollServer();
      final container = containerFor(server);

      container.read(payslipSearchProvider.notifier).update('PEP003');
      final list = await container.read(payslipsProvider.future);

      expect(list.items.every((p) => p.badgeId == 'PEP003'), isTrue);
    });

    test('a search with no hit gives an empty list, not an error', () async {
      final server = FakePayrollServer();
      final container = containerFor(server);

      container.read(payslipSearchProvider.notifier).update('nobody');
      final list = await container.read(payslipsProvider.future);

      expect(list.items, isEmpty);
      expect(list.hasMore, isFalse);
    });

    test('a page that arrives after the search changed is dropped', () async {
      final server = FakePayrollServer(holdPage: 2);
      final container = containerFor(server);
      await container.read(payslipsProvider.future);

      final pending = container.read(payslipsProvider.notifier).loadMore();
      await pumpEventQueue();
      container.read(payslipSearchProvider.notifier).update('Raman');
      await container.read(payslipsProvider.future);
      server.release();
      await pending;

      final shown = container.read(payslipsProvider).value!;
      expect(shown.items, hasLength(15));
      expect(shown.items.every((p) => p.employeeName == 'Priya Raman'), isTrue);
    });
  });

  group('a page that fails', () {
    test('keeps what is shown and can be tried again', () async {
      final server = FakePayrollServer(failPage: 2);
      final container = containerFor(server);
      await container.read(payslipsProvider.future);
      final controller = container.read(payslipsProvider.notifier);

      await controller.loadMore();
      final failed = container.read(payslipsProvider).value!;
      expect(failed.items, hasLength(20), reason: 'what was loaded stays');
      expect(failed.loadMoreFailed, isTrue);
      expect(failed.loadingMore, isFalse);

      await controller.loadMore();
      final retried = container.read(payslipsProvider).value!;
      expect(retried.items, hasLength(40));
      expect(retried.loadMoreFailed, isFalse);
    });
  });
}
