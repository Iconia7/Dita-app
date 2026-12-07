import '../../core/utils/either.dart';
import '../../core/errors/exceptions.dart';
import '../../core/errors/failures.dart';
import '../../core/network/network_info.dart';
import '../../utils/app_logger.dart';
import '../datasources/local/timetable_local_datasource.dart';
import '../datasources/remote/timetable_remote_datasource.dart';
import '../models/portal_sync_result.dart';
import '../models/timetable_model.dart';

final RegExp _nonAlnumRe = RegExp(r'[^A-Z0-9]');
final RegExp _codeWithSuffixRe = RegExp(r'^([A-Z]{2,4}\d{3,4})([A-Z]+)$');

/// Normalize a unit/course code by stripping spaces, hyphens, and punctuation.
String normalizeExamCode(String raw) => raw.toUpperCase().replaceAll(_nonAlnumRe, '');

/// Matches a cached exam against a requested unit code (mirrors backend logic):
/// - Direct prefix match (`NUR320` -> `NUR320R`, `ACS401` -> `ACS401A`)
/// - Exact ancestor match when query carries section/track letters (`NUR229RA` -> `NUR229R` / `NUR229`)
/// - Nursing track variant (`NUR320A` -> `NUR320R`, `NUP225A` -> `NUP225U`)
/// - Never widens sibling sections (`ACS413A` will NOT match `ACS413B`).
bool matchesExamCode(TimetableModel exam, String rawQuery) {
  final check = normalizeExamCode(rawQuery);
  if (check.isEmpty) return false;

  final cleanCode = exam.code != null ? normalizeExamCode(exam.code!) : '';
  if (cleanCode.isNotEmpty) {
    if (cleanCode.startsWith(check)) return true;

    final suffixMatch = _codeWithSuffixRe.firstMatch(check);
    if (suffixMatch != null) {
      final base = suffixMatch.group(1)!;
      if (cleanCode.length >= base.length && check.startsWith(cleanCode)) {
        return true;
      }
      if (base.startsWith('NUR') && cleanCode == '${base}R') return true;
      if (base.startsWith('NUP') && cleanCode == '${base}U') return true;
    }
  }

  final cleanTitle = normalizeExamCode(exam.title);
  return cleanTitle.contains(check);
}

/// Repository for Timetable features
class TimetableRepository {
  final TimetableRemoteDataSource remoteDataSource;
  final TimetableLocalDataSource localDataSource;
  final NetworkInfo networkInfo;

  TimetableRepository({
    required this.remoteDataSource,
    required this.localDataSource,
    required this.networkInfo,
  });

  /// Get timetable (all entries)
  Future<Either<Failure, List<TimetableModel>>> getTimetable() async {
    // ALWAYS check local cache first (portal-synced data lives here)
    try {
      final localItems = await localDataSource.getLastTimetable();
      if (localItems.isNotEmpty) {
        AppLogger.success('Loaded ${localItems.length} items from cache');
        return Either.right(localItems);
      }
    } catch (e) {
      AppLogger.debug('No cached timetable found');
    }

    // If cache is empty AND we have internet, try backend
    if (await networkInfo.isConnected) {
      try {
        final remoteItems = await remoteDataSource.getTimetable();
        await localDataSource.cacheTimetable(remoteItems);
        return Either.right(remoteItems);
      } catch (e) {
        AppLogger.error('Remote fetch failed', error: e);
        return Either.left(ServerFailure('Failed to fetch timetable from server'));
      }
    } else {
      return Either.left(NetworkFailure('No internet and no cached timetable'));
    }
  }

  /// Save timetable items manually (e.g. from portal sync)
  Future<Either<Failure, void>> saveTimetable(List<TimetableModel> items) async {
    try {
      await localDataSource.saveTimetable(items);
      return const Either.right(null);
    } catch (e) {
      return Either.left(CacheFailure('Failed to save timetable locally'));
    }
  }

  /// Replace cached timetable with freshly synced portal classes
  Future<Either<Failure, void>> replaceTimetable(List<TimetableModel> items) async {
    try {
      await localDataSource.cacheTimetable(items);
      return const Either.right(null);
    } catch (e) {
      return Either.left(CacheFailure('Failed to save timetable locally'));
    }
  }

  /// Replace cached exams with freshly synced portal exams
  Future<Either<Failure, void>> cacheExams(List<TimetableModel> items) async {
    try {
      await localDataSource.cacheExams(items);
      return const Either.right(null);
    } catch (e) {
      return Either.left(CacheFailure('Failed to save exams locally'));
    }
  }

  /// Sync classes and matched exams from the student portal via the backend
  Future<Either<Failure, PortalSyncResult>> syncPortal({
    required String admissionNumber,
    required String password,
  }) async {
    if (!await networkInfo.isConnected) {
      return const Either.left(
        NetworkFailure("You're offline. Check your internet connection and try again."),
      );
    }

    try {
      final result = await remoteDataSource.syncPortal(
        admissionNumber: admissionNumber,
        password: password,
      );
      return Either.right(result);
    } on TimeoutException catch (e) {
      return Either.left(TimeoutFailure(e.message));
    } on NetworkException catch (e) {
      return Either.left(NetworkFailure(e.message));
    } on ApiException catch (e) {
      return Either.left(ServerFailure(e.message, e.statusCode));
    } on ServerException catch (e) {
      return Either.left(ServerFailure(e.message, e.statusCode));
    } on DataParsingException catch (e) {
      return Either.left(ServerFailure(e.message));
    } catch (e) {
      AppLogger.error('Unexpected portal sync error', error: e);
      return const Either.left(UnknownFailure('Sync failed. Please try again.'));
    }
  }

  /// Clear all timetable data from local cache
  Future<Either<Failure, void>> clearTimetable() async {
    try {
      await localDataSource.clearCache();
      return const Either.right(null);
    } catch (e) {
      return Either.left(CacheFailure('Failed to clear timetable'));
    }
  }

  /// Get exams filtered by course codes (Offline-First)
  Future<Either<Failure, List<TimetableModel>>> getExamsByCodes(List<String> codes) async {
    // 1. Always check local cache first
    List<TimetableModel> cachedExams = [];
    try {
      cachedExams = await localDataSource.getCachedExams();
    } catch (e) {
      AppLogger.debug('No cached exams found');
    }

    // 2. If online, fetch fresh data and merge into cache
    if (await networkInfo.isConnected) {
      try {
        final remoteItems = await remoteDataSource.getExamsByCodes(codes);

        // Merge: drop stale prior-semester exams (>45 days past), keep recent ones, and update/add fresh matches
        final staleCutoff = DateTime.now().subtract(const Duration(days: 45));
        final Map<String, TimetableModel> mergedMap = {
          for (var e in cachedExams)
            if (e.examDate == null || !e.examDate!.toLocal().isBefore(staleCutoff))
              (e.code ?? e.id.toString()): e,
        };
        for (var e in remoteItems) {
          mergedMap[e.code ?? e.id.toString()] = e;
        }
        final merged = mergedMap.values.toList();
        await localDataSource.cacheExams(merged);

        // Backend already applied most-specific-first matching for requested codes
        return Either.right(codes.isNotEmpty ? remoteItems : merged);
      } catch (e) {
        AppLogger.error('Remote exam fetch failed, falling back to cache', error: e);
        // Fall through to return cache below
      }
    }

    // 3. Offline (or remote failed) — return whatever we have in cache
    if (cachedExams.isNotEmpty) {
      if (codes.isNotEmpty) {
        final filtered = cachedExams
            .where((e) => codes.any((c) => matchesExamCode(e, c)))
            .toList();
        // Return filtered if we matched something, otherwise return full cache
        return Either.right(filtered.isNotEmpty ? filtered : cachedExams);
      }
      return Either.right(cachedExams);
    }

    return Either.left(NetworkFailure('No internet connection and no cached exams'));
  }
}
