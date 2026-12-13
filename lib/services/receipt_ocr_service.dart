import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:i_use_app/models/spending_models.dart';
import 'package:image_picker/image_picker.dart';

class OcrExtractResult {
  final String? itemName;
  final double? price;
  final CurrencyType currency;
  final String? errorMessage;

  OcrExtractResult({
    this.itemName,
    this.price,
    this.currency = CurrencyType.krw,
    this.errorMessage,
  });
}

class ReceiptOcrService {
  final ImagePicker _picker = ImagePicker();

  Future<OcrExtractResult?> pickAndRecognize(ImageSource source) async {
    if (kIsWeb) {
      return OcrExtractResult(
        errorMessage: '사진 자동 인식은 모바일(안드로이드/iOS)에서 지원됩니다.',
      );
    }

    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 1080,
        imageQuality: 85,
      );
      if (file == null) return null;

      final inputImage = InputImage.fromFilePath(file.path);
      final textRecognizer = TextRecognizer(
        script: TextRecognitionScript.korean,
      );

      try {
        final recognizedText = await textRecognizer.processImage(inputImage);
        final lines = <String>[];
        for (final block in recognizedText.blocks) {
          for (final line in block.lines) {
            final t = line.text.trim();
            if (t.isNotEmpty) lines.add(t);
          }
        }

        if (lines.isEmpty) {
          return OcrExtractResult(
            errorMessage: '사진에서 글자를 찾지 못했습니다. 직접 입력해 주세요.',
          );
        }

        final priceInfo = _extractPriceAndCurrency(lines);
        final extractedName = _extractItemName(lines);

        return OcrExtractResult(
          itemName: extractedName,
          price: priceInfo?.price,
          currency: priceInfo?.currency ?? CurrencyType.krw,
        );
      } finally {
        await textRecognizer.close();
      }
    } catch (_) {
      return OcrExtractResult(errorMessage: '사진 인식 중 오류가 발생했습니다. 직접 입력해 주세요.');
    }
  }

  ({double price, CurrencyType currency})? _extractPriceAndCurrency(
    List<String> lines,
  ) {
    // 1. 달러 ($49.99, USD 120)
    final usdRegex = RegExp(
      r'(?:\$|USD)\s*([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    );
    final usdList = _collectMatches(lines, usdRegex, min: 0.5, max: 100000);
    if (usdList.isNotEmpty) {
      return (price: usdList.last, currency: CurrencyType.usd);
    }

    // 2. 엔화 (¥5,000, 3,500円, 3500엔, JPY 4000)
    final jpyPrefix = RegExp(
      r'(?:[¥￥]|JPY)\s*([0-9]{1,3}(?:,[0-9]{3})*|[0-9]{2,8})',
      caseSensitive: false,
    );
    final jpySuffix = RegExp(
      r'([0-9]{1,3}(?:,[0-9]{3})*|[0-9]{2,8})\s*(?:円|엔)',
    );
    final jpyList = [
      ..._collectMatches(lines, jpyPrefix, min: 50, max: 10000000),
      ..._collectMatches(lines, jpySuffix, min: 50, max: 10000000),
    ]..sort();
    if (jpyList.isNotEmpty) {
      return (price: jpyList.last, currency: CurrencyType.jpy);
    }

    // 3. 유로 (€39.90, EUR 80)
    final eurRegex = RegExp(
      r'(?:€|EUR)\s*([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    );
    final eurList = _collectMatches(lines, eurRegex, min: 0.5, max: 100000);
    if (eurList.isNotEmpty) {
      return (price: eurList.last, currency: CurrencyType.eur);
    }

    // 4. 원화 (145,000원, ₩89,000)
    final wonSuffix = RegExp(r'([0-9]{1,3}(?:,[0-9]{3})+|[0-9]{3,8})\s*원');
    final wonPrefix = RegExp(r'₩\s*([0-9]{1,3}(?:,[0-9]{3})+|[0-9]{3,8})');
    final krwList = [
      ..._collectMatches(lines, wonSuffix, min: 100, max: 100000000),
      ..._collectMatches(lines, wonPrefix, min: 100, max: 100000000),
    ]..sort();
    if (krwList.isNotEmpty) {
      return (price: krwList.last, currency: CurrencyType.krw);
    }

    // 5. 기호 없는 콤마 숫자 (예: 49,900 -> 원화 기본)
    final commaNum = RegExp(r'([0-9]{1,3}(?:,[0-9]{3})+)');
    final fallbackList = _collectMatches(
      lines,
      commaNum,
      min: 1000,
      max: 100000000,
    );
    if (fallbackList.isNotEmpty) {
      return (price: fallbackList.last, currency: CurrencyType.krw);
    }

    return null;
  }

  List<double> _collectMatches(
    List<String> lines,
    RegExp regex, {
    required double min,
    required double max,
  }) {
    final results = <double>[];
    for (final line in lines) {
      for (final match in regex.allMatches(line)) {
        final numStr = match.group(1)!.replaceAll(',', '');
        final val = double.tryParse(numStr);
        if (val != null && val >= min && val <= max) {
          results.add(val);
        }
      }
    }
    results.sort();
    return results;
  }

  String? _extractItemName(List<String> lines) {
    final noiseRegex = RegExp(r'^[0-9,.\s₩\$¥￥€원円엔%:~/-]+$');
    for (final line in lines) {
      if (line.length < 2) continue;
      if (noiseRegex.hasMatch(line)) continue;
      if (line.contains('무료배송') ||
          line.contains('배송비') ||
          line.contains('할인') ||
          line.contains('장바구니') ||
          line.contains('구매하기')) {
        continue;
      }
      return line.length > 28 ? line.substring(0, 28) : line;
    }
    return null;
  }
}
