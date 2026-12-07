import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../data/models/timetable_model.dart';

class HomeWidgetUI extends StatelessWidget {
  final List<TimetableModel> upcomingClasses;
  final List<TimetableModel> todayExams;
  final bool isExamSeason;
  final String dateStr;
  final DateTime? now;

  const HomeWidgetUI({
    super.key,
    required this.upcomingClasses,
    this.todayExams = const [],
    this.isExamSeason = false,
    required this.dateStr,
    this.now,
  });

  // DITA Brand Colors
  static const Color ditaBlue = Color(0xFF003366);
  static const Color ditaGold = Color(0xFFFFD700);

  @override
  Widget build(BuildContext context) {
    final currentNow = (now ?? DateTime.now()).toLocal();
    final currentClass = _getCurrentClass(currentNow);
    final nextClass = _getNextClass(currentNow);
    final totalClasses = _getTotalClassesToday();
    final completedClasses = _getCompletedClasses(currentNow);
    
    return Container(
      width: 400,
      height: 400,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF002244), // Darker DITA Blue
            ditaBlue,
            Color(0xFF004477), // Lighter DITA Blue
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.4),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(),
          const SizedBox(height: 20),
          Expanded(
            child: (isExamSeason && todayExams.isNotEmpty)
                ? _buildExamState(todayExams.first, currentNow)
                : currentClass != null
                    ? _buildInSessionState(currentClass, currentNow)
                    : nextClass != null
                        ? _buildUpcomingState(nextClass, currentNow, totalClasses, completedClasses)
                        : _buildAllClearState(totalClasses),
          ),
          if (totalClasses > 0 && !isExamSeason) ...[
            const SizedBox(height: 16),
            _buildProgressBar(completedClasses, totalClasses),
          ],
          const SizedBox(height: 12),
          _buildFooter(
            currentClass != null && !isExamSeason,
            nextClass != null && !isExamSeason,
            currentNow,
            isExamSeason: isExamSeason,
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'DITA SCHEDULE',
              style: GoogleFonts.outfit(
                color: ditaGold,
                fontSize: 13,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: 35,
              height: 3,
              decoration: BoxDecoration(
                color: ditaGold,
                borderRadius: BorderRadius.circular(2),
                boxShadow: [
                  BoxShadow(
                    color: ditaGold.withOpacity(0.4),
                    blurRadius: 8,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.15),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(0.2)),
          ),
          child: Text(
            dateStr,
            style: GoogleFonts.inter(
              color: Colors.white.withOpacity(0.9),
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInSessionState(TimetableModel currentClass, DateTime now) {
    final timeLeft = _getTimeRemaining(currentClass, now);
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: const Color(0xFF00FF88),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF00FF88).withOpacity(0.6),
                    blurRadius: 12,
                    spreadRadius: 3,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'IN SESSION',
              style: GoogleFonts.inter(
                color: const Color(0xFF00FF88),
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          currentClass.title,
          style: GoogleFonts.outfit(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.5,
            height: 1.1,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.1),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ditaGold.withOpacity(0.3)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(Icons.location_on_rounded, color: ditaGold, size: 18),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            currentClass.venue ?? 'TBA',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: Colors.white.withOpacity(0.9),
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: ditaGold.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      timeLeft,
                      style: GoogleFonts.inter(
                        color: ditaGold,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildExamState(TimetableModel exam, DateTime now) {
    final localExam = exam.examDate?.toLocal();
    final isToday = localExam != null &&
        localExam.year == now.year &&
        localExam.month == now.month &&
        localExam.day == now.day;
    final isInSession = exam.isExamInSessionAt(now);
    final isPast = exam.isExamPastAt(now);

    final String status;
    final Color statusColor;
    if (isInSession) {
      status = 'IN PROGRESS';
      statusColor = const Color(0xFF00FF88);
    } else if (isPast) {
      status = 'COMPLETED';
      statusColor = Colors.grey;
    } else if (isToday) {
      status = "TODAY'S EXAM";
      statusColor = ditaGold;
    } else {
      status = 'UPCOMING EXAM';
      statusColor = ditaGold;
    }

    final timeLabel = exam.formattedExamTimeRange.isNotEmpty
        ? exam.formattedExamTimeRange
        : exam.startTime;
    final examDayLabel = (!isToday && localExam != null)
        ? DateFormat('EEE, d MMM').format(localExam).toUpperCase()
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                    boxShadow: !isPast
                        ? [
                            BoxShadow(
                              color: statusColor.withOpacity(0.6),
                              blurRadius: 12,
                              spreadRadius: 3,
                            ),
                          ]
                        : [],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  status,
                  style: GoogleFonts.inter(
                    color: statusColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
            if (examDayLabel != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: ditaGold.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: ditaGold.withOpacity(0.45)),
                ),
                child: Text(
                  examDayLabel,
                  style: GoogleFonts.inter(
                    color: ditaGold,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          exam.code ?? 'EXAM',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.outfit(
            color: ditaGold,
            fontSize: 19,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          exam.title,
          style: GoogleFonts.outfit(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            height: 1.15,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.1),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ditaGold.withOpacity(0.5)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.access_time_rounded, color: ditaGold, size: 17),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      timeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.location_on_rounded, color: ditaGold, size: 17),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      exam.venue ?? 'TBA',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        color: Colors.white.withOpacity(0.9),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUpcomingState(TimetableModel nextClass, DateTime now, int total, int completed) {
    final countdown = _getCountdown(nextClass, now);
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: ditaGold.withOpacity(0.15),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: ditaGold.withOpacity(0.3)),
          ),
          child: Text(
            'NEXT UP',
            style: GoogleFonts.inter(
              color: ditaGold,
              fontSize: 9,
              fontWeight: FontWeight.w900,
              letterSpacing: 1,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          nextClass.title,
          style: GoogleFonts.outfit(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            height: 1.2,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                ditaGold.withOpacity(0.15),
                ditaGold.withOpacity(0.05),
              ],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ditaGold.withOpacity(0.2)),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.access_time_rounded, color: ditaGold, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        nextClass.startTime,
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: ditaGold,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      countdown,
                      style: GoogleFonts.inter(
                        color: ditaBlue,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.location_on_rounded, color: Colors.white60, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      nextClass.venue ?? 'TBA',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        color: Colors.white.withOpacity(0.8),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAllClearState(int totalClasses) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.check_circle_rounded,
          color: ditaGold,
          size: 48,
        ),
        const SizedBox(height: 16),
        Text(
          totalClasses > 0 ? 'All Done!' : 'No Classes',
          style: GoogleFonts.outfit(
            color: Colors.white,
            fontSize: 32,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          totalClasses > 0
              ? 'You\'ve completed all $totalClasses ${totalClasses == 1 ? 'class' : 'classes'} for today. Great work!'
              : 'No classes scheduled for today. Enjoy your free time!',
          style: GoogleFonts.inter(
            color: Colors.white.withOpacity(0.7),
            fontSize: 13,
            height: 1.5,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );
  }

  Widget _buildProgressBar(int completed, int total) {
    final progress = total > 0 ? completed / total : 0.0;
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Today\'s Progress',
              style: GoogleFonts.inter(
                color: Colors.white.withOpacity(0.6),
                fontSize: 9,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            Text(
              '$completed of $total',
              style: GoogleFonts.inter(
                color: ditaGold,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          height: 6,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.1),
            borderRadius: BorderRadius.circular(3),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: progress,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [ditaGold, ditaGold.withOpacity(0.7)],
                ),
                borderRadius: BorderRadius.circular(3),
                boxShadow: [
                  BoxShadow(
                    color: ditaGold.withOpacity(0.4),
                    blurRadius: 6,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFooter(bool inSession, bool hasNext, DateTime now, {bool isExamSeason = false}) {
    final contextMessage = _getContextualMessage(now, inSession, hasNext);
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: inSession ? const Color(0xFF00FF88) : ditaGold,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: (inSession ? const Color(0xFF00FF88) : ditaGold).withOpacity(0.5),
                    blurRadius: 6,
                    spreadRadius: 2,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              isExamSeason 
                  ? 'EXAM SEASON ACTIVE' 
                  : inSession 
                      ? 'ACTIVE SESSION' 
                      : hasNext 
                          ? 'SCHEDULE SYNCED' 
                          : 'RESTING MODE',
              style: GoogleFonts.inter(
                color: Colors.white.withOpacity(0.3),
                fontSize: 8,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
        if (contextMessage.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            contextMessage,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              color: Colors.white.withOpacity(0.5),
              fontSize: 10,
              fontWeight: FontWeight.w500,
              height: 1.3,
            ),
          ),
        ],
      ],
    );
  }

  // Helper Methods
  TimetableModel? _getCurrentClass(DateTime now) {
    for (var classItem in upcomingClasses) {
      final times = _parseClassTimes(classItem, now);
      if (times != null && !now.isBefore(times['start']!) && now.isBefore(times['end']!)) {
        return classItem;
      }
    }
    return null;
  }

  TimetableModel? _getNextClass(DateTime now) {
    for (var classItem in upcomingClasses) {
      final times = _parseClassTimes(classItem, now);
      if (times != null && now.isBefore(times['start']!)) {
        return classItem;
      }
    }
    return null;
  }

  Map<String, DateTime>? _parseClassTimes(TimetableModel classItem, DateTime now) {
    try {
      final startParts = classItem.startTime.split(':');
      final endParts = classItem.endTime.split(':');
      
      final startTime = DateTime(
        now.year, now.month, now.day,
        int.parse(startParts[0]),
        int.parse(startParts[1]),
      );
      
      final endTime = DateTime(
        now.year, now.month, now.day,
        int.parse(endParts[0]),
        int.parse(endParts[1]),
      );
      
      return {'start': startTime, 'end': endTime};
    } catch (e) {
      return null;
    }
  }

  String _getTimeRemaining(TimetableModel classItem, DateTime now) {
    final times = _parseClassTimes(classItem, now);
    if (times == null) return '';
    
    final remaining = times['end']!.difference(now);
    final minutes = remaining.inMinutes;
    
    if (minutes < 60) {
      return '$minutes min left';
    } else {
      final hours = minutes ~/ 60;
      final mins = minutes % 60;
      return '${hours}h ${mins}m left';
    }
  }

  String _getCountdown(TimetableModel classItem, DateTime now) {
    final times = _parseClassTimes(classItem, now);
    if (times == null) return '';
    
    final until = times['start']!.difference(now);
    final minutes = until.inMinutes;
    
    if (minutes < 60) {
      return 'in $minutes min';
    } else {
      final hours = minutes ~/ 60;
      final mins = minutes % 60;
      return 'in ${hours}h ${mins}m';
    }
  }

  int _getTotalClassesToday() {
    return upcomingClasses.length;
  }

  int _getCompletedClasses(DateTime now) {
    int count = 0;
    for (var classItem in upcomingClasses) {
      final times = _parseClassTimes(classItem, now);
      if (times != null && now.isAfter(times['end']!)) {
        count++;
      }
    }
    return count;
  }

  String _getContextualMessage(DateTime now, bool inSession, bool hasNext) {
    if (isExamSeason) {
      if (todayExams.isNotEmpty) {
        final exam = todayExams.first;
        final localExam = exam.examDate?.toLocal();
        if (localExam != null) {
          final examDay = DateTime(localExam.year, localExam.month, localExam.day);
          final today = DateTime(now.year, now.month, now.day);
          final days = examDay.difference(today).inDays;

          if (days == 0) {
            if (exam.isExamPastAt(now)) {
              return 'Exams complete for today! Well done.';
            }
            return 'Exam day! Success in your ${exam.code ?? exam.title} exam.';
          } else if (days == 1) {
            return 'Study hard — next exam is tomorrow.';
          } else if (days > 1) {
            return 'Study hard — next exam in $days days.';
          }
        }
      }
      return 'Exam season active. Keep focusing!';
    }

    final hour = now.hour;
    final totalClasses = _getTotalClassesToday();
    final completed = _getCompletedClasses(now);
    
    // Morning (before noon)
    if (hour < 12) {
      if (hasNext && !inSession) {
        final nextClass = _getNextClass(now);
        if (nextClass != null) {
          return 'Good morning — first class at ${nextClass.startTime}';
        }
      }
      return 'Good morning ☀️';
    }
    
    // Afternoon/Midday (noon to 6pm)
    if (hour >= 12 && hour < 18) {
      if (totalClasses > 0 && completed > 0) {
        final progress = completed / totalClasses;
        if (progress >= 0.4 && progress < 0.7) {
          return 'Halfway through the day 💪';
        }
      }
      return 'Keep going 💪';
    }
    
    // Evening (after 6pm)
    if (hour >= 18) {
      if (totalClasses > 0 && !hasNext) {
        return 'All done. Recharge 🌙';
      }
      return 'Evening time 🌙';
    }
    
    return '';
  }
}
