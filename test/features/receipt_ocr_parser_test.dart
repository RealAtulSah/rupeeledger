import 'package:flutter_test/flutter_test.dart';
import 'package:rupeeledger/features/transactions/domain/receipt_ocr_parser.dart';

void main() {
  group('ReceiptOcrParser.parse', () {
    test('parses Indian restaurant bill skipping TAX INVOICE, GSTIN, phone, Sub Total, and GST lines', () {
      const rawText = '''
TAX INVOICE
GSTIN: 29ABCDE1234F1Z5
Ph: 080-22220022
Mavalli Tiffin Rooms
Lalbagh Road, Bengaluru
Bill No: 4821
Date: 14/11/2026
Masala Dosa       180.00
Filter Coffee      70.00
Sub Total         250.00
CGST 2.5%           6.25
SGST 2.5%           6.25
Grand Total      ₹262.50
Thank you! Visit again
''';

      final result = ReceiptOcrParser.parse(rawText);
      expect(result.rawText, rawText);
      expect(result.merchant, 'Mavalli Tiffin Rooms');
      expect(result.amountPaise, 26250);
      expect(result.occurredAt, DateTime(2026, 11, 14));
      expect(result.suggestedCategoryId, 'cat_exp_food');
    });

    test('parses Indian cafe receipt with Rs. prefix and DD MMM YYYY date', () {
      const rawText = '''
BLUE TOKAI COFFEE ROASTERS
FSSAI: 11223344556677
Mob: +91 9876543210
05-Nov-2026 16:40
Pour Over Iced    Rs. 240.00
Croissant         Rs. 180.00
Sub-Total         Rs. 420.00
Total Payable     Rs. 441.00
''';

      final result = ReceiptOcrParser.parse(rawText);
      expect(result.merchant, 'BLUE TOKAI COFFEE ROASTERS');
      expect(result.amountPaise, 44100);
      expect(result.occurredAt, DateTime(2026, 11, 5));
      expect(result.suggestedCategoryId, 'cat_exp_food');
    });

    test('parses grocery/supermarket bill preferring Net Payable over Total Qty and Total Savings', () {
      const rawText = '''
DMART AVENUE SUPERMARTS
GSTIN 27AAACA1234B1Z9
Tel: 022-40001234
Inv Date: 2026-11-18
Aashirvaad Atta 5kg   245.00
Amul Gold Milk        66.00
Total Qty: 6
Total Savings: Rs. 85.00
Net Payable: ₹1,842.50
''';

      final result = ReceiptOcrParser.parse(rawText);
      expect(result.merchant, 'DMART AVENUE SUPERMARTS');
      expect(result.amountPaise, 184250);
      expect(result.occurredAt, DateTime(2026, 11, 18));
      expect(result.suggestedCategoryId, 'cat_exp_groceries');
    });

    test('parses petrol pump POS slip ignoring terminal IDs and picking Fuel total', () {
      const rawText = '''
INDIAN OIL PETROL PUMP
Terminal ID: 88210455
Date 21.11.2026
Product: Petrol
Rate: 102.86
Volume: 19.44 L
Amount Paid: Rs. 2,000.00
''';

      final result = ReceiptOcrParser.parse(rawText);
      expect(result.merchant, 'INDIAN OIL PETROL PUMP');
      expect(result.amountPaise, 200000);
      expect(result.occurredAt, DateTime(2026, 11, 21));
      expect(result.suggestedCategoryId, 'cat_exp_transport');
    });

    test('parses GST invoice with multi-line Grand Total and INR/Rs. formatting', () {
      const rawText = '''
RETAIL INVOICE
Croma Electronics
GST No: 07AAACR5055K1Z1
Phone: 18005727662
Dated: 02 Nov 2026
USB-C Hub 1,299.00
IGST 18%   233.82
Grand Total
INR 1,532.82
''';

      final result = ReceiptOcrParser.parse(rawText);
      expect(result.merchant, 'Croma Electronics');
      expect(result.amountPaise, 153282);
      expect(result.occurredAt, DateTime(2026, 11, 2));
      expect(result.suggestedCategoryId, 'cat_exp_shopping');
    });

    test('handles blank or non-receipt text gracefully without throwing', () {
      final emptyResult = ReceiptOcrParser.parse('   \n  ');
      expect(emptyResult.amountPaise, isNull);
      expect(emptyResult.merchant, isNull);
      expect(emptyResult.occurredAt, isNull);
      expect(emptyResult.suggestedCategoryId, isNull);
    });
  });
}
