import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

// ============================================================
// DailyChallengeService - Nhiệm vụ hằng ngày chống spam.
//
// Firestore path:
//   couples/{coupleId}/dailyChallenges/{YYYY-MM-DD}
//     completedAt: Timestamp
//     intimacyAdded: int   (mặc định 5)
//
// Logic:
//   - isDoneToday(): đọc doc có id = ngày hôm nay.
//   - completeToday(): dùng transaction để đảm bảo chỉ ghi 1 lần
//     dù 2 người cùng bấm, rồi cộng intimacyScore trên doc couples.
// ============================================================

class DailyChallengeService {
  DailyChallengeService._();

  static const int _intimacyReward = 5;
  static const Duration _timeout = Duration(seconds: 10);

  static String _todayId() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  /// Trả về true nếu nhiệm vụ ngày hôm nay đã hoàn thành.
  static Future<bool> isDoneToday(String coupleId) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('couples')
          .doc(coupleId)
          .collection('dailyChallenges')
          .doc(_todayId())
          .get()
          .timeout(_timeout);
      return doc.exists;
    } catch (e) {
      debugPrint('DailyChallengeService.isDoneToday error: $e');
      return false;
    }
  }

  /// Hoàn thành nhiệm vụ hôm nay. Trả về true nếu ghi thành công,
  /// false nếu đã làm rồi hoặc lỗi mạng.
  ///
  /// Dùng transaction để đảm bảo idempotent dù 2 người bấm cùng lúc.
  static Future<bool> completeToday(String coupleId) async {
    final db = FirebaseFirestore.instance;
    final challengeRef = db
        .collection('couples')
        .doc(coupleId)
        .collection('dailyChallenges')
        .doc(_todayId());
    final coupleRef = db.collection('couples').doc(coupleId);

    try {
      bool didComplete = false;
      await db.runTransaction((tx) async {
        final snap = await tx.get(challengeRef);
        if (snap.exists) {
          // Đã làm rồi — không ghi lại.
          return;
        }
        // Ghi challenge doc.
        tx.set(challengeRef, {
          'completedAt': FieldValue.serverTimestamp(),
          'intimacyAdded': _intimacyReward,
        });
        // Cộng điểm vào couple.
        tx.update(coupleRef, {
          'intimacyScore': FieldValue.increment(_intimacyReward),
          // streakDays chỉ tăng nếu ngày hôm qua cũng có doc —
          // logic đơn giản: tăng thẳng để bắt đầu, cải thiện sau.
          'streakDays': FieldValue.increment(1),
        });
        didComplete = true;
      }).timeout(_timeout);
      return didComplete;
    } catch (e) {
      debugPrint('DailyChallengeService.completeToday error: $e');
      return false;
    }
  }
}
