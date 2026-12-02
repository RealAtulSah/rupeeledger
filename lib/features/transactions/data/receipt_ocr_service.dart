import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:rupeeledger/features/transactions/domain/receipt_ocr_parser.dart';

/// On-device receipt OCR service powered by Google ML Kit Text Recognition.
class ReceiptOcrService {
  const ReceiptOcrService();

  /// Runs local Latin-script OCR on [imagePath] and parses Indian receipt fields.
  Future<ReceiptOcrResult> recognizeImageFile(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final recognizedText = await recognizer.processImage(inputImage);
      return ReceiptOcrParser.parse(recognizedText.text);
    } finally {
      await recognizer.close();
    }
  }
}

final receiptOcrServiceProvider = Provider<ReceiptOcrService>((ref) {
  return const ReceiptOcrService();
});
