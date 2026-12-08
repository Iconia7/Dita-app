import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dita_app/core/network/network_info.dart';
import 'package:dita_app/core/storage/local_storage.dart';
import 'package:dita_app/data/datasources/local/timetable_local_datasource.dart';
import 'package:dita_app/data/datasources/remote/timetable_remote_datasource.dart';
import 'package:dita_app/data/models/timetable_model.dart';
import 'package:dita_app/data/repositories/timetable_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeLocalDataSource extends TimetableLocalDataSource {
  List<TimetableModel> items;
  bool throwOnRead;

  _FakeLocalDataSource({this.items = const [], this.throwOnRead = false})
      : super(LocalStorage());

  @override
  Future<List<TimetableModel>> getLastTimetable() async {
    if (throwOnRead) throw Exception('disk read error');
    return items;
  }
}

class _ThrowingRemoteDataSource extends TimetableRemoteDataSource {
  int getTimetableCalls = 0;

  @override
  Future<List<TimetableModel>> getTimetable() async {
    getTimetableCalls++;
    throw Exception('should not hit exams/ for class timetable');
  }
}

class _StubNetworkInfo extends NetworkInfo {
  final bool connected;

  _StubNetworkInfo(this.connected) : super(Connectivity());

  @override
  Future<bool> get isConnected async => connected;
}

void main() {
  group('TimetableRepository.getTimetable', () {
    test('returns empty list without calling remote when unsynced and online', () async {
      final remote = _ThrowingRemoteDataSource();
      final repo = TimetableRepository(
        remoteDataSource: remote,
        localDataSource: _FakeLocalDataSource(),
        networkInfo: _StubNetworkInfo(true),
      );

      final result = await repo.getTimetable();

      expect(remote.getTimetableCalls, 0);
      result.fold(
        (failure) => fail('Expected empty Right, got failure: ${failure.message}'),
        (items) => expect(items, isEmpty),
      );
    });

    test('returns empty list without failure when unsynced and offline', () async {
      final remote = _ThrowingRemoteDataSource();
      final repo = TimetableRepository(
        remoteDataSource: remote,
        localDataSource: _FakeLocalDataSource(),
        networkInfo: _StubNetworkInfo(false),
      );

      final result = await repo.getTimetable();

      expect(remote.getTimetableCalls, 0);
      result.fold(
        (failure) => fail('Expected empty Right, got failure: ${failure.message}'),
        (items) => expect(items, isEmpty),
      );
    });

    test('returns empty list gracefully if local cache throws', () async {
      final repo = TimetableRepository(
        remoteDataSource: _ThrowingRemoteDataSource(),
        localDataSource: _FakeLocalDataSource(throwOnRead: true),
        networkInfo: _StubNetworkInfo(true),
      );

      final result = await repo.getTimetable();
      result.fold(
        (failure) => fail('Expected empty Right, got failure: ${failure.message}'),
        (items) => expect(items, isEmpty),
      );
    });

    test('returns cached classes when synced', () async {
      const sample = TimetableModel(
        id: 1,
        type: 'class',
        title: 'Class: ACS401A',
        code: 'ACS401A',
        dayOfWeek: 'Monday',
        startTime: '08:00',
        endTime: '10:00',
      );
      final remote = _ThrowingRemoteDataSource();
      final repo = TimetableRepository(
        remoteDataSource: remote,
        localDataSource: _FakeLocalDataSource(items: const [sample]),
        networkInfo: _StubNetworkInfo(true),
      );

      final result = await repo.getTimetable();

      expect(remote.getTimetableCalls, 0);
      result.fold(
        (failure) => fail('Expected cached Right, got failure: ${failure.message}'),
        (items) => expect(items, [sample]),
      );
    });
  });
}
