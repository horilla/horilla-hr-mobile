/// Several places to punch from: how the server describes them, how the app
/// measures against them, and what it tells the employee.
///
/// The server is still the authority; this is what lets the app say "you are
/// inside Branch A" or "you are 3 km from the nearest place" before a tap
/// instead of after a refused round trip.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/features/home/data/home_api.dart';
import 'package:horilla_mobile/features/home/data/home_models.dart';
import 'package:horilla_mobile/features/punch/data/geofence.dart';
import 'package:horilla_mobile/features/punch/data/location_service.dart';
import 'package:horilla_mobile/features/punch/data/punch_controller.dart';

class _Here implements LocationService {
  _Here(this._latitude, this._longitude);

  final double _latitude;
  final double _longitude;

  @override
  Future<Coordinates> current() async =>
      Coordinates(latitude: _latitude, longitude: _longitude);
}

const _hq = GeofenceSite(
  name: 'Head Office',
  latitude: 12.9716,
  longitude: 77.5946,
  radiusInMeters: 100,
);
const _branch = GeofenceSite(
  name: 'Branch',
  latitude: 28.6139,
  longitude: 77.2090,
  radiusInMeters: 100,
);

/// What the server says now, when the punch screen asks again.
class _FakeHome implements HomeApi {
  _FakeHome(this.json);

  final Map<String, dynamic>? json;

  @override
  Future<HomeData> fetch() async {
    if (json == null) throw StateError('the server cannot be reached');
    return HomeData.fromJson({'geofence': json});
  }
}

Future<PunchPreparation> prepare(
  LocationService location,
  GeofenceState geofence, {
  bool clockingIn = true,
  Map<String, dynamic>? serverSays,
}) async {
  final container = ProviderContainer(
    overrides: [
      locationServiceProvider.overrideWithValue(location),
      homeApiProvider.overrideWithValue(_FakeHome(serverSays)),
    ],
  );
  addTearDown(container.dispose);
  return container
      .read(punchControllerProvider)
      .prepare(isClockingIn: clockingIn, geofence: geofence);
}

void main() {
  group('reading what the server sends', () {
    test('a list of places and a treatment that checks them', () {
      final state = GeofenceState.fromJson({
        'enabled': true,
        'latitude': 12.9716,
        'longitude': 77.5946,
        'radius_in_meters': 100,
        'geofences': [
          {
            'name': 'Head Office',
            'latitude': 12.9716,
            'longitude': 77.5946,
            'radius_in_meters': 100,
          },
          {
            'name': 'Branch',
            'latitude': '28.6139',
            'longitude': 77.2090,
            'radius_in_meters': 100,
          },
        ],
        'location_required': true,
      });
      expect(state.enabled, isTrue);
      expect(state.places.map((s) => s.name), ['Head Office', 'Branch']);
      expect(state.places.last.latitude, 28.6139, reason: 'a string reads too');
    });

    test('a treatment that does not check the location turns it off', () {
      final state = GeofenceState.fromJson({
        'enabled': false,
        'geofences': [
          {
            'name': 'Head Office',
            'latitude': 12.9716,
            'longitude': 77.5946,
            'radius_in_meters': 100,
          },
        ],
        'location_required': false,
      });
      expect(state.enabled, isFalse);
      expect(state.places, hasLength(1), reason: 'the places are still known');
    });

    test('places where the old keys say there is no fence still count', () {
      // An employee reached only by extra locations: the original keys say
      // "enabled: false" so an old app never blocks, but this one knows better.
      final state = GeofenceState.fromJson({
        'enabled': false,
        'geofences': [
          {
            'name': 'Branch',
            'latitude': 28.6139,
            'longitude': 77.2090,
            'radius_in_meters': 100,
          },
        ],
        'location_required': true,
      });
      expect(state.enabled, isTrue);
      expect(state.places.single.name, 'Branch');
    });

    test('an entry that cannot be used as a place is left out', () {
      final state = GeofenceState.fromJson({
        'geofences': [
          {'name': 'No radius', 'latitude': 1.0, 'longitude': 2.0},
          {
            'name': 'Fine',
            'latitude': 1.0,
            'longitude': 2.0,
            'radius_in_meters': 50,
          },
          'nonsense',
        ],
        'location_required': true,
      });
      expect(state.places.map((s) => s.name), ['Fine']);
    });

    test('an empty list means nothing to check, whatever the treatment', () {
      final state = GeofenceState.fromJson({
        'geofences': <Object>[],
        'location_required': true,
      });
      expect(state.enabled, isFalse);
    });

    test('a server that sends only the original keys reads as one place', () {
      final state = GeofenceState.fromJson({
        'enabled': true,
        'latitude': 12.9716,
        'longitude': 77.5946,
        'radius_in_meters': 150,
      });
      expect(state.enabled, isTrue);
      expect(state.places.single.radiusInMeters, 150);
      expect(state.places.single.name, 'Workplace');
    });

    test('nothing at all is no fence', () {
      expect(GeofenceState.fromJson(null).enabled, isFalse);
      expect(GeofenceState.fromJson({'enabled': false}).enabled, isFalse);
    });

    test('the address the server sees is kept, whatever the fence says', () {
      expect(
        GeofenceState.fromJson({
          'enabled': false,
          'client_ip': ' 203.0.113.9 ',
        }).clientIp,
        '203.0.113.9',
      );
      expect(
        GeofenceState.fromJson({
          'geofences': const [],
          'client_ip': '2001:db8::1',
        }).clientIp,
        '2001:db8::1',
      );
      expect(
        GeofenceState.fromJson({
          'enabled': true,
          'latitude': 1.0,
          'longitude': 2.0,
          'radius_in_meters': 50,
          'client_ip': '198.51.100.2',
        }).clientIp,
        '198.51.100.2',
      );
    });

    test('whether the address is on an allowed network is kept when sent', () {
      expect(
        GeofenceState.fromJson({
          'enabled': false,
          'client_ip': '203.0.113.9',
          'on_network': true,
        }).onNetwork,
        isTrue,
      );
      expect(
        GeofenceState.fromJson({
          'client_ip': '1.2.3.4',
          'on_network': false,
        }).onNetwork,
        isFalse,
      );
      expect(GeofenceState.fromJson({'enabled': false}).onNetwork, isNull);
    });

    test('a server that does not send one leaves it empty', () {
      expect(GeofenceState.fromJson({'enabled': false}).clientIp, isNull);
      expect(GeofenceState.fromJson({'client_ip': ''}).clientIp, isNull);
      expect(GeofenceState.fromJson(null).clientIp, isNull);
    });
  });

  group('measuring against several places', () {
    test('inside any one place is inside', () {
      final at = evaluateSites(
        sites: [_hq, _branch],
        latitude: 28.6139,
        longitude: 77.2090,
      )!;
      expect(at.isInside, isTrue);
      expect(at.siteName, 'Branch');
    });

    test('inside none reports the nearest', () {
      // About 1.1 km north of the head office, far from the branch.
      final at = evaluateSites(
        sites: [_hq, _branch],
        latitude: 12.9816,
        longitude: 77.5946,
      )!;
      expect(at.isInside, isFalse);
      expect(at.siteName, 'Head Office');
      expect(at.metresOutside, closeTo(1011, 5));
    });

    test('inside two overlapping places reports the deeper one', () {
      const near = GeofenceSite(
        name: 'Annex',
        latitude: 12.9716,
        longitude: 77.5947,
        radiusInMeters: 50,
      );
      final at = evaluateSites(
        sites: [_hq, near],
        latitude: 12.9716,
        longitude: 77.5946,
      )!;
      expect(at.siteName, 'Head Office', reason: 'at its very centre');
    });

    test('nothing to measure against is null', () {
      expect(evaluateSites(sites: [], latitude: 1, longitude: 1), isNull);
    });

    test('a place with no radius is not a place', () {
      const flat = GeofenceSite(
        name: 'Flat',
        latitude: 1,
        longitude: 1,
        radiusInMeters: 0,
      );
      expect(evaluateSites(sites: [flat], latitude: 1, longitude: 1), isNull);
    });
  });

  group('what the employee is told', () {
    final several = GeofenceState(enabled: true, sites: [_hq, _branch]);

    test(
      'inside one of several: the place is named, the button is live',
      () async {
        final result = await prepare(_Here(28.6139, 77.2090), several);
        expect(result.canSubmit, isTrue);
        expect(result.fence!.description, startsWith('Inside Branch'));
      },
    );

    test(
      'inside none: the button is off and the nearest place is named',
      () async {
        final result = await prepare(_Here(12.9816, 77.5946), several);
        expect(result.canSubmit, isFalse);
        expect(result.blockedReason, contains('nearest place'));
        expect(result.blockedReason, contains('Head Office'));
        expect(result.blockedReason, contains('clock in'));
      },
    );

    test('clocking out says so', () async {
      final result = await prepare(
        _Here(12.9816, 77.5946),
        several,
        clockingIn: false,
      );
      expect(result.blockedReason, contains('clock out'));
    });

    test('one place reads as it always did', () async {
      const one = GeofenceState(
        enabled: true,
        latitude: 12.9716,
        longitude: 77.5946,
        radiusInMeters: 150,
      );
      final result = await prepare(_Here(12.9916, 77.5946), one);
      expect(result.blockedReason, startsWith('You are '));
      expect(result.blockedReason, contains('outside your workplace'));
      expect(result.fence!.description, endsWith('outside the fence'));
    });

    test(
      'a treatment that does not check the location asks for none',
      () async {
        const off = GeofenceState(enabled: false, sites: [_hq]);
        final result = await prepare(_Here(0, 0), off);
        expect(result.canSubmit, isTrue);
        expect(result.coordinates, isNull, reason: 'no location is asked for');
      },
    );
  });

  group('a place that restricts only checking in', () {
    const openOut = GeofenceSite(
      name: 'Open Out',
      latitude: 28.6139,
      longitude: 77.2090,
      radiusInMeters: 100,
      unrestrictedOut: true,
    );

    test('the server says so and the app reads it', () {
      final state = GeofenceState.fromJson({
        'geofences': [
          {
            'name': 'Open Out',
            'latitude': 28.6139,
            'longitude': 77.2090,
            'radius_in_meters': 100,
            'unrestricted_out': true,
          },
          {
            'name': 'Strict',
            'latitude': 12.9716,
            'longitude': 77.5946,
            'radius_in_meters': 100,
          },
        ],
        'location_required': true,
      });
      expect(state.places.map((s) => s.unrestrictedOut), [true, false]);
    });

    test('for a check out only the places that restrict it are measured', () {
      const state = GeofenceState(enabled: true, sites: [openOut, _hq]);
      expect(state.placesFor(clockingIn: true), hasLength(2));
      expect(state.placesFor(clockingIn: false).single.name, 'Head Office');
    });

    test('no place restricts the check out: nothing is required', () {
      const state = GeofenceState(enabled: true, sites: [openOut]);
      expect(state.requiredFor(clockingIn: true), isTrue);
      expect(state.requiredFor(clockingIn: false), isFalse);
    });

    test('checking in from outside is blocked, checking out is not', () async {
      const state = GeofenceState(enabled: true, sites: [openOut]);
      final away = _Here(19.0760, 72.8777);

      final checkIn = await prepare(away, state, clockingIn: true);
      expect(checkIn.canSubmit, isFalse);

      final checkOut = await prepare(away, state, clockingIn: false);
      expect(checkOut.canSubmit, isTrue);
      expect(checkOut.coordinates, isNull, reason: 'no location is asked for');
    });

    test(
      'checking out is measured against the places that restrict it',
      () async {
        const state = GeofenceState(enabled: true, sites: [openOut, _hq]);
        final atOpenOut = _Here(28.6139, 77.2090);
        final result = await prepare(atOpenOut, state, clockingIn: false);
        expect(result.canSubmit, isFalse, reason: 'Open Out does not count');
        expect(result.blockedReason, contains('outside your workplace'));
      },
    );
  });

  group('the fence is read again when the punch screen opens', () {
    final stale = GeofenceState(enabled: true, sites: [_hq]);

    test(
      'a fence switched off since Home loaded asks for no location',
      () async {
        final result = await prepare(
          _Here(19.0760, 72.8777),
          stale,
          serverSays: {
            'enabled': false,
            'geofences': <Object>[],
            'location_required': false,
          },
        );
        expect(result.canSubmit, isTrue);
        expect(result.coordinates, isNull);
        expect(result.geofence!.enabled, isFalse);
      },
    );

    test('a place added since Home loaded counts at once', () async {
      final result = await prepare(
        _Here(28.6139, 77.2090),
        stale,
        serverSays: {
          'geofences': [
            {
              'name': 'Head Office',
              'latitude': 12.9716,
              'longitude': 77.5946,
              'radius_in_meters': 100,
            },
            {
              'name': 'Branch',
              'latitude': 28.6139,
              'longitude': 77.2090,
              'radius_in_meters': 100,
            },
          ],
          'location_required': true,
        },
      );
      expect(result.canSubmit, isTrue);
      expect(result.fence!.siteName, 'Branch');
    });

    test('when the server cannot be asked, what Home knew is used', () async {
      final result = await prepare(_Here(19.0760, 72.8777), stale);
      expect(result.canSubmit, isFalse);
      expect(result.geofence, same(stale));
    });
  });
}
