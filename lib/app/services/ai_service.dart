import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import '../data/models/message_model.dart';

class AiService extends GetxService {
  /// Summarize unread/recent chat messages into a clean 1-sentence or 1-paragraph AI summary
  Future<String> summarizeMessages(List<MessageModel> messages) async {
    final geminiKey = dotenv.env['GEMINI_API_KEY'] ?? '';

    // Filter out non-text/system messages
    final textMessages = messages
        .where((m) => m.type == 'text' && m.content != null && m.content!.trim().isNotEmpty)
        .toList();

    if (textMessages.isEmpty) {
      return "No unread text messages to summarize.";
    }

    // Format chat dialogue
    final chatFormatted = textMessages.map((m) {
      final name = m.sender?.displayName ?? m.sender?.username ?? 'User';
      return "$name: ${m.content}";
    }).join("\n");

    final prompt = "Summarize the following unread chat conversation in 1 concise, clear paragraph for a messaging app catch-up badge:\n\n$chatFormatted";

    if (geminiKey.isNotEmpty) {
      final models = [
        'gemini-3.5-flash-lite',
        'gemini-2.5-flash-lite',
        'gemini-1.5-flash-latest',
      ];

      for (final model in models) {
        try {
          final url = 'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$geminiKey';
          debugPrint("DEBUG AiService calling Google Gemini API [$model]");

          final response = await http.post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'contents': [
                {
                  'parts': [
                    {'text': prompt}
                  ]
                }
              ]
            }),
          ).timeout(const Duration(seconds: 8));

          if (response.statusCode == 200) {
            final decoded = jsonDecode(response.body);
            final candidates = decoded['candidates'] as List?;
            if (candidates != null && candidates.isNotEmpty) {
              final parts = candidates[0]['content']['parts'] as List?;
              if (parts != null && parts.isNotEmpty) {
                final summary = (parts[0]['text'] as String? ?? '').trim();
                if (summary.isNotEmpty) {
                  return summary;
                }
              }
            }
          } else {
            debugPrint("DEBUG Gemini error [$model]: ${response.statusCode} -> ${response.body}");
          }
        } catch (e) {
          debugPrint("DEBUG Gemini API exception [$model]: $e");
        }
      }
    }

    // Fallback natural language summarizer engine
    return _generateSmartAiSummary(textMessages);
  }

  /// Smart Natural Language Summarization Engine
  String _generateSmartAiSummary(List<MessageModel> textMessages) {
    final senders = textMessages
        .map((m) => m.sender?.displayName ?? m.sender?.username ?? 'User')
        .toSet()
        .join(" & ");

    final count = textMessages.length;
    final contents = textMessages.map((m) => m.content!.trim()).toList();

    if (count == 1) {
      return "Catch-up overview: $senders sent a message saying \"${contents.first}\".";
    }

    final questions = contents
        .where((c) =>
            c.contains('?') ||
            c.toLowerCase().contains('kya') ||
            c.toLowerCase().contains('kab') ||
            c.toLowerCase().contains('where') ||
            c.toLowerCase().contains('when') ||
            c.toLowerCase().contains('how'))
        .toList();

    final statements = contents
        .where((c) =>
            c.length > 2 &&
            !c.toLowerCase().startsWith('hi') &&
            !c.toLowerCase().startsWith('hello') &&
            !c.toLowerCase().startsWith('hey') &&
            !c.toLowerCase().startsWith('aoa'))
        .toList();

    final keyPoints = statements.isNotEmpty ? statements.take(3).join(". ") : contents.join(". ");

    if (questions.isNotEmpty) {
      final qText = questions.first;
      return "Catch-up ($count unread messages from $senders): Inquired about \"$qText\". Key updates: $keyPoints.";
    }

    return "Catch-up ($count unread messages from $senders): Key updates: $keyPoints.";
  }
}
