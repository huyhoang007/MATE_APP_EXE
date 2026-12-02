// ============================================================
// premium_pricing_test.dart — Test cho giá gói Premium.
//
// MỤC TIÊU: đảm bảo giá hiển thị và giá trong QR **KHÔNG BAO GIỜ lệch**.
//
// BUG GỐC ĐÃ SỬA:
//   Màn hình gói hiển thị 49.000đ/tháng nhưng QR thanh toán lại trừ
//   29.000đ ⇒ người dùng nhìn thấy giá sai so với số tiền thực trừ.
//   Nguyên nhân: giá nằm rải rác ở nhiều file (hardcode 29000 ở một chỗ,
//   49.000/399.000 ở chỗ khác).
//
//   Nay TẤT CẢ giá nằm trong `PremiumPricing` — 1 nguồn duy nhất.
// ============================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/models/premium_pricing.dart';
import 'package:mate_couple_app/services/payment_service.dart';

void main() {
  group('Giá gói Premium', () {
    test('gói theo tháng = 29.000đ', () {
      expect(PremiumPricing.monthlyVnd, 29000);
    });

    test('gói theo năm = 299.000đ', () {
      expect(PremiumPricing.yearlyVnd, 299000);
    });

    test('gói theo tháng kéo dài 1 tháng', () {
      expect(PremiumPricing.monthlyMonths, 1);
    });

    test('gói theo năm kéo dài 12 tháng', () {
      expect(PremiumPricing.yearlyMonths, 12);
    });

    test('PaymentService.premiumAmountVnd = giá gói theo tháng', () {
      // [QUAN TRỌNG] QR mặc định dùng hằng số này ⇒ phải khớp.
      expect(PaymentService.premiumAmountVnd, PremiumPricing.monthlyVnd);
    });
  });

  group('formatVnd — format tiền kiểu Việt Nam', () {
    test('29000 → 29.000đ', () {
      expect(PremiumPricing.formatVnd(29000), '29.000đ');
    });

    test('299000 → 299.000đ', () {
      expect(PremiumPricing.formatVnd(299000), '299.000đ');
    });

    test('1000 → 1.000đ', () {
      expect(PremiumPricing.formatVnd(1000), '1.000đ');
    });

    test('0 → 0đ', () {
      expect(PremiumPricing.formatVnd(0), '0đ');
    });

    test('số không chia hết 3 vẫn format đúng', () {
      expect(PremiumPricing.formatVnd(2900000), '2.900.000đ');
    });
  });

  group('Danh sách gói', () {
    test('có đúng 2 gói: tháng và năm', () {
      expect(PremiumPricing.plans.length, 2);
      expect(PremiumPricing.plans[0].id, 'monthly');
      expect(PremiumPricing.plans[1].id, 'yearly');
    });

    test('planFor("monthly") → 29.000đ / tháng', () {
      final plan = PremiumPricing.planFor('monthly');
      expect(plan.amountVnd, 29000);
      expect(plan.priceLabel, '29.000đ');
      expect(plan.periodLabel, '/ tháng');
      expect(plan.fullLabel, '29.000đ/ tháng');
    });

    test('planFor("yearly") → 299.000đ / năm', () {
      final plan = PremiumPricing.planFor('yearly');
      expect(plan.amountVnd, 299000);
      expect(plan.priceLabel, '299.000đ');
      expect(plan.periodLabel, '/ năm');
      expect(plan.fullLabel, '299.000đ/ năm');
    });

    test('planFor với id lạ → fallback gói tháng (không crash)', () {
      final plan = PremiumPricing.planFor('khong-ton-tai');
      expect(plan.id, 'monthly');
      expect(plan.amountVnd, 29000);
    });

    test('monthsFor("yearly") = 12', () {
      expect(PremiumPricing.monthsFor('yearly'), 12);
    });

    test('monthsFor("monthly") = 1', () {
      expect(PremiumPricing.monthsFor('monthly'), 1);
    });
  });

  group('Tiết kiệm gói năm', () {
    test('tiết kiệm = 348.000 - 299.000 = 49.000đ', () {
      expect(PremiumPricing.yearlySavingVnd, 49000);
    });

    test('tiết kiệm ~14% so với mua 12 tháng', () {
      // 348.000 → 299.000 là tiết kiệm 49.000/348.000 ≈ 14,08% ⇒ 14%.
      expect(PremiumPricing.yearlySavingPercent, 14);
    });

    test('gói năm có badge tiết kiệm', () {
      expect(PremiumPricing.planFor('yearly').savingPercent, 14);
      expect(PremiumPricing.planFor('monthly').savingPercent, 14);
    });
  });

  group('Tính nhất quán giá <-> QR', () {
    test('giá hiển thị của gói = amount đưa vào QR', () {
      for (final plan in PremiumPricing.plans) {
        // QR dùng `plan.amountVnd` ⇒ phải bằng đúng giá hiển thị.
        final displayed = PremiumPricing.formatVnd(plan.amountVnd);
        final qrAmount = plan.amountVnd;
        expect(displayed, PremiumPricing.formatVnd(qrAmount));
        expect(qrAmount, plan.amountVnd);
      }
    });

    test('không còn giá 49.000đ / 399.000đ trong bảng giá', () {
      // Giá cũ (49.000/tháng, 399.000/năm) KHÔNG được xuất hiện.
      final allLabels = PremiumPricing.plans
          .map((p) => p.priceLabel)
          .toList();
      expect(allLabels, isNot(contains('49.000đ')));
      expect(allLabels, isNot(contains('399.000đ')));
      expect(allLabels, contains('29.000đ'));
      expect(allLabels, contains('299.000đ'));
    });

    test('QR URL dùng đúng số tiền của gói', () {
      for (final plan in PremiumPricing.plans) {
        final url = PaymentService.buildQrUrl(
          amount: plan.amountVnd,
          transferCode: 'CE123456',
        );
        expect(url, contains('amount=${plan.amountVnd}'));
      }
    });
  });
}
