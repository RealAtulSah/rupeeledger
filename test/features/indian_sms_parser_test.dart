import 'package:flutter_test/flutter_test.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/features/sms_inbox/domain/indian_sms_parser.dart';

void main() {
  group('IndianSmsParser — Bank, Card, and UPI extraction', () {
    test('1. HDFC Bank UPI debit extracts amount, last4, ref, merchant', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-HDFCBK',
        body:
            'Amt Sent Rs.485.50 From HDFC Bank A/C *1234 To SWIGGY On 28-11 Ref 433219876543. Avl Bal Rs.52,400.00',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 48550);
      expect(res.accountLastFour, '1234');
      expect(res.upiRef, '433219876543');
      expect(res.bankHint, 'HDFC');
    });

    test('2. HDFC Bank salary credit', () {
      final res = IndianSmsParser.parse(
        sender: 'VM-HDFCBK',
        body:
            'INR 85,000.00 credited to HDFC Bank A/c XX9876 on 01-11-26 by Salary NEFT from ACME TECHNOLOGIES.',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.income);
      expect(res.amountPaise, 8500000);
      expect(res.accountLastFour, '9876');
      expect(res.bankHint, 'HDFC');
    });

    test('3. HDFC Credit Card spend', () {
      final res = IndianSmsParser.parse(
        sender: 'VK-HDFCBK',
        body:
            'Spent Rs.2,499.00 On HDFC Bank Credit Card ending 4321 at AMAZON PAY INDIA on 2026-11-28. Avl Limit Rs.1,20,000',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 249900);
      expect(res.accountLastFour, '4321');
      expect(res.paymentMethod, 'card');
      expect(res.merchant, 'AMAZON PAY INDIA');
      expect(res.bankHint, 'HDFC');
    });

    test('4. SBI A/c debit via UPI', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-SBIINB',
        body:
            'Dear Customer, Your A/C X5544 is debited by Rs. 1,250.00 on 28Nov26 transfer to ZOMATO Ref No 412345678901 -SBI',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 125000);
      expect(res.accountLastFour, '5544');
      expect(res.upiRef, '412345678901');
      expect(res.bankHint, 'SBI');
    });

    test('5. SBI SB A/c credit', () {
      final res = IndianSmsParser.parse(
        sender: 'BZ-SBIUPI',
        body:
            'Your SB A/c ending 6789 has been credited with Rs. 15,000.00 from RAHUL SHARMA via UPI Ref 412300112233.',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.income);
      expect(res.amountPaise, 1500000);
      expect(res.accountLastFour, '6789');
      expect(res.paymentMethod, 'upi');
      expect(res.bankHint, 'SBI');
    });

    test('6. ICICI Bank debit with UPI info path', () {
      final res = IndianSmsParser.parse(
        sender: 'JM-ICICIB',
        body:
            'ICICI Bank Acct XX3344 debited for Rs 899.25 on 28-Nov-26; UPI/P2M/411223344556/BIGBASKET.',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 89925);
      expect(res.accountLastFour, '3344');
      expect(res.paymentMethod, 'upi');
      expect(res.merchant, 'BIGBASKET');
      expect(res.bankHint, 'ICICI');
    });

    test('7. ICICI Credit Card debit', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-ICICIB',
        body:
            'INR 4,599.00 spent on ICICI Bank Credit Card XX9012 at CROMA RETAIL on 28-11-26. Avl Limit: INR 85,401.00',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 459900);
      expect(res.accountLastFour, '9012');
      expect(res.paymentMethod, 'card');
      expect(res.merchant, 'CROMA RETAIL');
      expect(res.bankHint, 'ICICI');
    });

    test('8. Axis Bank UPI debit', () {
      final res = IndianSmsParser.parse(
        sender: 'VM-AXISBK',
        body:
            'INR 1,500.00 debited from A/c no. XX7788 on 28-11-26. Info: UPI/412345678909/BLINKIT. Avl Bal INR 40,200.00',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 150000);
      expect(res.accountLastFour, '7788');
      expect(res.paymentMethod, 'upi');
      expect(res.merchant, 'BLINKIT');
      expect(res.bankHint, 'Axis');
    });

    test('9. Axis Bank credit', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-AXISBK',
        body:
            'INR 3,200.00 credited to your Axis Bank A/c no. XX7788 on 28-11-26 from NEHA VERMA.',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.income);
      expect(res.amountPaise, 320000);
      expect(res.accountLastFour, '7788');
      expect(res.bankHint, 'Axis');
    });

    test('10. Kotak Mahindra Bank UPI debit', () {
      final res = IndianSmsParser.parse(
        sender: 'JD-KOTAKB',
        body:
            'Sent Rs.450.00 from Kotak Bank AC X2468 to chaiwala@ybl on 28-11-26. UPI Ref 412345678902.',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 45000);
      expect(res.accountLastFour, '2468');
      expect(res.merchant, 'chaiwala@ybl');
      expect(res.upiRef, '412345678902');
      expect(res.paymentMethod, 'upi');
      expect(res.bankHint, 'Kotak');
    });

    test('11. Kotak Bank credit from VPA', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-KOTAKB',
        body:
            'Received Rs.2,500.00 in Kotak Bank AC X2468 from rohan@okaxis via UPI Ref 412399887766.',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.income);
      expect(res.amountPaise, 250000);
      expect(res.accountLastFour, '2468');
      expect(res.merchant, 'rohan@okaxis');
      expect(res.bankHint, 'Kotak');
    });

    test('12. IDFC FIRST Bank debit', () {
      final res = IndianSmsParser.parse(
        sender: 'AX-IDFCFB',
        body:
            'Your IDFC FIRST Bank A/c XX4321 is debited by INR 649.00 towards NETFLIX on 28-Nov-26.',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 64900);
      expect(res.accountLastFour, '4321');
      expect(res.merchant, 'NETFLIX');
      expect(res.bankHint, 'IDFC');
    });

    test('13. IDFC FIRST Bank credit', () {
      final res = IndianSmsParser.parse(
        sender: 'AX-IDFCFB',
        body:
            'Your IDFC FIRST Bank A/c XX4321 is credited with INR 12,000.00 on 28-Nov-26. Avl Bal INR 65,000.00',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.income);
      expect(res.amountPaise, 1200000);
      expect(res.accountLastFour, '4321');
      expect(res.bankHint, 'IDFC');
    });

    test('14. Google Pay (GPay) debit', () {
      final res = IndianSmsParser.parse(
        sender: 'GPAY',
        body:
            'Paid Rs.350.00 to Chai Point via Google Pay. UPI Ref No: 412398765432',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 35000);
      expect(res.paymentMethod, 'upi');
      expect(res.merchant, 'Chai Point');
      expect(res.upiRef, '412398765432');
      expect(res.bankHint, 'GPay');
    });

    test('15. PhonePe debit', () {
      final res = IndianSmsParser.parse(
        sender: 'PHONPE',
        body: 'Paid INR 1,200 to Zepto via PhonePe. UPI Ref 412311223344',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 120000);
      expect(res.paymentMethod, 'upi');
      expect(res.merchant, 'Zepto');
      expect(res.bankHint, 'PhonePe');
    });

    test('16. Paytm UPI debit', () {
      final res = IndianSmsParser.parse(
        sender: 'VM-PAYTM',
        body: 'Rs. 299.00 paid to Uber India via Paytm UPI. Ref: 412355667788',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 29900);
      expect(res.paymentMethod, 'upi');
      expect(res.merchant, 'Uber India');
      expect(res.upiRef, '412355667788');
      expect(res.bankHint, 'Paytm');
    });

    test('17. BHIM UPI debit', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-BHIM',
        body:
            'Rs 750.00 debited from A/c **1122 via BHIM UPI to kirana@upi Ref No 412300998877',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 75000);
      expect(res.accountLastFour, '1122');
      expect(res.merchant, 'kirana@upi');
      expect(res.paymentMethod, 'upi');
      expect(res.bankHint, 'BHIM');
    });

    test('18. Credit Card refund / reversal classifies as income', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-HDFCBK',
        body:
            'Refund of Rs. 1,499.00 credited to your HDFC Bank Credit Card XX4321 from FLIPKART.',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.income);
      expect(res.amountPaise, 149900);
      expect(res.accountLastFour, '4321');
      expect(res.paymentMethod, 'card');
      expect(res.merchant, 'FLIPKART');
    });

    test('19. Cashback credit classifies as income', () {
      final res = IndianSmsParser.parse(
        sender: 'VM-ICICIB',
        body:
            'Cashback credited: Rs. 150.00 received in your A/c XX8899 from AMAZON PAY.',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.income);
      expect(res.amountPaise, 15000);
      expect(res.accountLastFour, '8899');
    });

    test('20. Dual debit+credit phrasing ("debited ... credited to VPA") classifies as expense', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-SBIINB',
        body:
            'A/c XX1234 debited for Rs.500.00 on 28Nov26; credited to VPA merchant@ybl Ref 412399001122.',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 50000);
      expect(res.merchant, 'merchant@ybl');
    });

    test('21. Strips Avl Bal tail so transaction amount is extracted accurately', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-HDFCBK',
        body:
            'Avl Bal Rs.1,25,000.00? No: Rs. 450.00 debited from A/c XX1234 at Cafe Coffee Day. Avl Bal Rs. 1,25,000.00',
      );
      // Standard ordering: txn amount before Avl Bal
      final std = IndianSmsParser.parse(
        sender: 'AD-HDFCBK',
        body:
            'Rs. 450.00 debited from A/c XX1234 at Cafe Coffee Day. Avl Bal Rs. 1,25,000.00',
      );
      expect(res, isNotNull);
      expect(std, isNotNull);
      expect(std!.amountPaise, 45000);
      expect(std.merchant, 'Cafe Coffee Day');
    });

    test('22. Supports post-amount currency suffix like "500.75 INR"', () {
      final res = IndianSmsParser.parse(
        sender: 'VM-AXISBK',
        body: '500.75 INR debited from A/c XX1234 at BigBasket on 28-11-26.',
      );
      expect(res, isNotNull);
      expect(res!.type, TransactionTypes.expense);
      expect(res.amountPaise, 50075);
      expect(res.merchant, 'BigBasket');
    });
  });

  group('IndianSmsParser — Rejections & Security Filtering', () {
    test('23. Rejects OTP SMS even when transaction amount is mentioned', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-HDFCBK',
        body:
            '123456 is your OTP for Rs. 5,000.00 transaction on HDFC Card XX4321. Do not share with anyone.',
      );
      expect(res, isNull);
    });

    test('24. Rejects MPIN / verification code SMS', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-SBIINB',
        body:
            'Your verification code is 998877 for Rs. 1,000.00 transfer. Never share your MPIN.',
      );
      expect(res, isNull);
    });

    test('25. Rejects promotional loan offer SMS', () {
      final res = IndianSmsParser.parse(
        sender: 'VK-HDFCLO',
        body:
            'Congratulations! Pre-approved personal loan of Rs. 5,00,000 credited in 10 mins. Apply now bit.ly/loan',
      );
      expect(res, isNull);
    });

    test('26. Rejects promotional discount / cashback offer SMS', () {
      final res = IndianSmsParser.parse(
        sender: 'AX-PAYTMO',
        body:
            'Exclusive offer! Get flat 20% off cashback offer up to Rs. 500! Use code SAVE20 on recharge.',
      );
      expect(res, isNull);
    });

    test('27. Rejects declined card transaction SMS', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-ICICIB',
        body:
            'Txn of Rs. 2,400.00 on your ICICI Card XX1111 was declined due to insufficient funds.',
      );
      expect(res, isNull);
    });

    test('28. Rejects failed / cancelled UPI transaction SMS', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-SBIUPI',
        body:
            'Your UPI transaction of Rs. 800.00 debited to shop@ybl failed and could not be processed.',
      );
      expect(res, isNull);
    });

    test('29. Rejects upcoming auto-debit mandate reminder SMS', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-HDFCBK',
        body:
            'Rs. 1,999.00 will be debited from A/c XX1234 on 05-Dec-26 for Netflix AutoPay mandate.',
      );
      expect(res, isNull);
    });

    test('30. Rejects UPI collect request SMS', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-GPAY',
        body: 'rahul@okaxis has requested Rs. 500.00 via UPI collect request.',
      );
      expect(res, isNull);
    });

    test('31. Rejects balance-only notification SMS', () {
      final res = IndianSmsParser.parse(
        sender: 'AD-SBIINB',
        body: 'Available balance in your SBI A/c XX1234 is Rs. 45,678.90.',
      );
      expect(res, isNull);
    });
  });

  group('IndianSmsParser — smsHash stability', () {
    test('32. smsHash is deterministic and normalizes whitespace/sender case', () {
      final ts = DateTime(2026, 11, 28, 10, 30);
      final h1 = IndianSmsParser.computeSmsHash(
        sender: 'ad-hdfcbk',
        body: 'Rs. 500.00   debited from A/c XX1234',
        receivedAt: ts,
      );
      final h2 = IndianSmsParser.computeSmsHash(
        sender: ' AD-HDFCBK ',
        body: 'Rs. 500.00 debited from A/c XX1234',
        receivedAt: ts,
      );
      final h3 = IndianSmsParser.computeSmsHash(
        sender: 'AD-HDFCBK',
        body: 'Rs. 501.00 debited from A/c XX1234',
        receivedAt: ts,
      );
      final h4 = IndianSmsParser.computeSmsHash(
        sender: 'AD-HDFCBK',
        body: 'Rs. 500.00 debited from A/c XX1234',
        receivedAt: ts.add(const Duration(seconds: 1)),
      );

      expect(h1, equals(h2));
      expect(h1, hasLength(64));
      expect(h1, isNot(equals(h3)));
      expect(h1, isNot(equals(h4)));
    });
  });
}
